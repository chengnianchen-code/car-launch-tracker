import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/models/categories.dart';
import 'package:car_launch_tracker/ui/app_scope.dart';
import 'package:car_launch_tracker/ui/detail_screen.dart';
import 'package:car_launch_tracker/ui/motion/container_route.dart';
import 'package:car_launch_tracker/ui/motion/focal_rect.dart';
import 'package:car_launch_tracker/ui/widgets/calendar.dart';
import 'package:car_launch_tracker/ui/widgets/car_list_card.dart';
import 'package:car_launch_tracker/ui/widgets/miit_car_card.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/testing.dart';
import 'package:flutter/services.dart';

const _font = 'CJKShot';
const _root = Key('motion-frame-root');
const _fontPaths = [
  '/System/Library/Fonts/Hiragino Sans GB.ttc',
  '/System/Library/Fonts/STHeiti Medium.ttc',
  '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
  '/System/Library/Fonts/Supplemental/Songti.ttc',
];

Future<void> _loadFonts() async {
  ByteData? bytes;
  for (final path in _fontPaths) {
    final file = File(path);
    if (file.existsSync()) {
      bytes = ByteData.sublistView(file.readAsBytesSync());
      break;
    }
  }
  if (bytes == null) fail('找不到截图测试中文字体');
  for (final family in [_font, 'Roboto']) {
    await (FontLoader(family)..addFont(Future.value(bytes))).load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('车型卡片与日历入口的整容器转场逐帧验收', (tester) async {
    await tester.runAsync(() async {
      final screenshots = Platform.environment['RUN_SCREENSHOTS'] == '1';
      if (screenshots) await _loadFonts();
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsStore();
      final repo = CarRepository(
        settings: settings,
        client: MockClient((_) async => throw const SocketException('offline')),
        cacheDirProvider: () async => Directory.systemTemp,
      );
      final snapshot = await rootBundle.loadString('assets/snapshot/cars.json');
      final data = CarsData.fromJson(
        jsonDecode(snapshot) as Map<String, dynamic>,
      );
      final fixture = (jsonDecode(
        File('test/fixtures/images/map.json').readAsStringSync(),
      ) as Map).cast<String, String>();
      ImageProvider imageFor(String url) {
        final name = fixture[url];
        final f = name == null ? null : File('test/fixtures/images/$name');
        return f != null && f.existsSync()
            ? FileImage(f)
            : const AssetImage('assets/snapshot/placeholder.png');
      }

      Widget app(Widget home) => AppScope(
        repository: repo,
        settings: settings,
        imageProviderFactory: imageFor,
        child: RepaintBoundary(
          key: _root,
          child: MaterialApp(
            theme: ThemeData.dark().copyWith(
              textTheme: ThemeData.dark().textTheme.apply(fontFamily: _font),
            ),
            home: home,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: false),
              child: child!,
            ),
          ),
        ),
      );

      final cars = data.cars
          .where(
            (c) =>
                c.verificationStatus == null ||
                c.verificationStatus == 'verified',
          )
          .toList();
      final listCars = cars
          .where((c) => c.stage == 'listed' && categoryOf(c)?.id != 'miit')
          .take(8)
          .toList();
      final miit = cars.where((c) => c.miit != null).take(8).toList();
      expect(listCars.length, greaterThanOrEqualTo(2));
      expect(miit, isNotEmpty);

      Future<void> capture(String scene, String phase, int ms) async {
        expect(find.byType(Hero), findsNothing, reason: '$scene $phase $ms');
        if (!screenshots) return;
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(_root),
        );
        final image = await boundary.toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        final dir = Directory('test/screenshots/v8_frames/$scene')
          ..createSync(recursive: true);
        File('${dir.path}/${phase}_${ms.toString().padLeft(3, '0')}ms.png')
            .writeAsBytesSync(png!.buffer.asUint8List());
      }

      var warmed = false;
      Future<void> warm() async {
        // 先把测试图片全部解码进缓存，否则截到的是「图片还没加载」的空帧
        if (warmed) return;
        warmed = true;
        final ctx = tester.element(find.byKey(_root));
        for (final url in fixture.keys) {
          await precacheImage(imageFor(url), ctx);
        }
        final miitDir = Directory('assets/miit');
        if (miitDir.existsSync()) {
          for (final f in miitDir.listSync().whereType<File>()) {
            if (!f.path.endsWith('.jpg')) continue;
            await precacheImage(
              AssetImage('assets/miit/${f.uri.pathSegments.last}'),
              ctx,
            );
          }
        }
      }

      /// 点 [tapTarget] → 每 40ms 截一帧到展开结束 → 停 → 返回 → 每 40ms 截一帧。
      /// 断言：首帧容器 = [origin]（整张卡片）；卡片内容与目标页任何一帧不同时可见；展开单调变大；返回单调变小；返回末帧 = 原位置；没有 Hero。
      Future<void> drive(String scene, Finder tapTarget, Rect origin) async {
        ContainerRoute.debugRect.value = null;
        await warm();
        await tester.pump();
        await capture(scene, 'open', 0);
        await tester.tap(tapTarget);
        await tester.pump(); // 处理点击，发起导航
        await tester.pump(); // 路由插入，t=0
        final first = ContainerRoute.debugRect.value;
        expect(first, isNotNull, reason: '$scene 没有容器转场');
        expect(
          _rectError(first!, origin),
          lessThanOrEqualTo(1),
          reason: '$scene 起点 $first vs $origin',
        );
        var prev = first;
        await capture(scene, 'open', 1);
        for (var ms = 40; ms <= 640; ms += 40) {
          await tester.pump(const Duration(milliseconds: 40));
          final r = ContainerRoute.debugRect.value!;
          final (pv, pg) = ContainerRoute.debugOpacity;
          expect(pv * pg, 0, reason: '$scene $ms 卡片内容($pv)和目标页($pg)同时可见＝重影');
          expect(
            r.width + .01,
            greaterThanOrEqualTo(prev.width),
            reason: '$scene open $ms $prev -> $r',
          );
          expect(
            r.height + .01,
            greaterThanOrEqualTo(prev.height),
            reason: '$scene open $ms $prev -> $r',
          );
          prev = r;
          await capture(scene, 'open', ms);
        }
        await tester.pump(const Duration(milliseconds: 300));
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pump();
        prev = ContainerRoute.debugRect.value!;
        for (var ms = 40; ms <= 640; ms += 40) {
          await tester.pump(const Duration(milliseconds: 40));
          final r = ContainerRoute.debugRect.value!;
          final (pv, pg) = ContainerRoute.debugOpacity;
          expect(pv * pg, 0, reason: '$scene $ms 卡片内容($pv)和目标页($pg)同时可见＝重影');
          expect(
            r.width - .01,
            lessThanOrEqualTo(prev.width),
            reason: '$scene back $ms $prev -> $r',
          );
          expect(
            r.height - .01,
            lessThanOrEqualTo(prev.height),
            reason: '$scene back $ms $prev -> $r',
          );
          prev = r;
          await capture(scene, 'back', ms);
        }
        expect(
          _rectError(prev, origin),
          lessThanOrEqualTo(2),
          reason: '$scene 返回终点 $prev vs $origin',
        );
        await tester.pumpAndSettle();
        expect(find.byType(DetailScreen), findsNothing);
      }

      // 起点 = 整张卡片（MotionOrigin 包住卡片 Material）
      Rect originOf(Finder card) => tester.getRect(
        find.descendant(of: card, matching: find.byType(MotionOrigin)).first,
      );

      // 1) 列表车卡 → 详情：起点是第二张完整卡片
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              body: ListView(
                children: [
                  for (var i = 0; i < 2; i++)
                    CarListCard(
                      key: ValueKey('card-$i'),
                      car: listCars[i],
                      onTap: () => Navigator.of(context).push(
                        ContainerRoute<void>(
                          context: context,
                          builder: (_) => DetailScreen(
                            car: listCars[i],
                            miitBatches: data.miitBatches,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final second = find.byKey(const ValueKey('card-1'));
      await drive(
        'card_detail',
        find.descendant(of: second, matching: find.byType(MotionOrigin)),
        originOf(second),
      );
      expect(second, findsOneWidget);

      // 2) 日历日期格点按后在卡片内展开当天车辆项，不发生页面跳转。
      Future<void> calendarScene(String scene, int count) async {
        final dayCars = cars.take(count).toList();
        await tester.pumpWidget(
          app(
            Builder(
              builder: (context) => Scaffold(
                body: SingleChildScrollView(
                  child: LaunchCalendarCard(
                    key: ValueKey(scene),
                    eventDates: const {'2026-11-12', '2026-11-13'},
                    initialMonth: DateTime(2026, 11),
                    selectedDate: DateTime(2026, 11, 12),
                    today: DateTime(2026, 11, 1),
                    dayCars: dayCars,
                    onSelectDate: (_) {},
                    onTapCar: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final cell = find.byKey(const ValueKey('calendar-day-2026-11-12'));
        await warm();
        await tester.tap(cell);
        await tester.pump();
        await capture(scene, 'open', 0);
        for (var ms = 40; ms <= 640; ms += 40) {
          await tester.pump(const Duration(milliseconds: 40));
          await capture(scene, 'open', ms);
        }
        expect(find.byType(DayCarTile), findsNWidgets(count), reason: scene);
        expect(
          find.byType(MotionOrigin),
          findsNWidgets(count),
          reason: '$scene 图片和车型名同一整行展开',
        );
        final calendar = find.byType(LaunchCalendarCard);
        final expandedHeight = tester.getSize(calendar).height;
        await tester.tap(find.byKey(const ValueKey('calendar-day-2026-11-13')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final switchingHeight = tester.getSize(calendar).height;
        expect(
          switchingHeight,
          lessThan(expandedHeight),
          reason: '$scene 换日期时先收起旧列表',
        );
        await tester.pumpAndSettle();
        expect(
          tester.getSize(calendar).height,
          greaterThan(switchingHeight),
          reason: '$scene 旧列表收回后展开新日期',
        );
      }

      await calendarScene('calendar_3cars', 3);
      await calendarScene('calendar_4cars', 4);

      // 3) 工信部车卡 → 详情：起点是工信部照片
      final miitCar = miit.firstWhere(
        (c) => c.miit?.photoUrl != null,
        orElse: () => miit.first,
      );
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => Scaffold(
              body: ListView(
                children: [
                  MiitCarCard(
                    key: const ValueKey('miit-card'),
                    car: miitCar,
                    onTap: () => Navigator.of(context).push(
                      ContainerRoute<void>(
                        context: context,
                        builder: (_) => DetailScreen(
                          car: miitCar,
                          miitBatches: data.miitBatches,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final mc = find.byKey(const ValueKey('miit-card'));
      await drive(
        'miit_detail',
        find.descendant(of: mc, matching: find.byType(MotionOrigin)),
        originOf(mc),
      );
    });
  });
}

double _rectError(Rect a, Rect b) => [
  (a.left - b.left).abs(),
  (a.top - b.top).abs(),
  (a.width - b.width).abs(),
  (a.height - b.height).abs(),
].reduce((x, y) => x > y ? x : y);
