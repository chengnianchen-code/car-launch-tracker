import 'dart:convert';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/ui/app_scope.dart';
import 'package:car_launch_tracker/ui/soft_page_route.dart';
import 'package:car_launch_tracker/ui/widgets/calendar.dart';

const _family = 'CJKShot';
const _fontCandidates = [
  '/System/Library/Fonts/Hiragino Sans GB.ttc',
  '/System/Library/Fonts/STHeiti Medium.ttc',
  '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
  '/System/Library/Fonts/Supplemental/Songti.ttc',
];

Future<void> _loadFonts() async {
  ByteData? data;
  for (final path in _fontCandidates) {
    final file = File(path);
    if (file.existsSync()) {
      data = ByteData.sublistView(file.readAsBytesSync());
      break;
    }
  }
  if (data == null) fail('找不到可用的系统中文字体');
  await (FontLoader(_family)..addFont(Future.value(data))).load();
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    final file = File(
      '${dir.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (file.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(
            Future.value(ByteData.sublistView(file.readAsBytesSync())),
          ))
          .load();
      break;
    }
    dir = dir.parent;
  }
}

Car _car(String id, String name, String image) => Car(
  id: id,
  brand: '测试',
  model: name,
  name: name,
  stage: 'pending',
  imageUrl: image,
  params: const {},
  timeline: [
    TimelineEvent(
      type: 'preheat',
      date: DateTime(2026, 11, 12),
      confirmed: true,
      source: 'test',
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('日历三车先收拢再展开关键帧', (tester) async {
    final captureScreenshots = Platform.environment['RUN_SCREENSHOTS'] == '1';
    await tester.runAsync(() async {
      await _loadFonts();
      tester.view.physicalSize = const Size(
        1081.5,
        2401.875,
      ); // 412 x 915 @2.625
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final out = Directory('test/screenshots/v6_calendar_gather');
      if (captureScreenshots) {
        if (out.existsSync()) out.deleteSync(recursive: true);
        out.createSync(recursive: true);
      }
      final map = (jsonDecode(
        File('test/fixtures/images/map.json').readAsStringSync(),
      ) as Map).cast<String, String>();
      final urls = map.keys.take(3).toList();
      final cars = [
        _car('g1', '测试甲', urls[0]),
        _car('g2', '测试乙', urls[1]),
        _car('g3', '测试丙', urls[2]),
      ];
      final settings = SettingsStore();
      final repo = CarRepository(
        settings: settings,
        client: MockClient((_) async => throw const SocketException('offline')),
        cacheDirProvider: () async => Directory.systemTemp,
      );
      final navigator = GlobalKey<NavigatorState>();
      FocalPageRoute<void>? pushedRoute;
      const root = Key('gather-capture');
      await tester.pumpWidget(
        AppScope(
          repository: repo,
          settings: settings,
          imageProviderFactory: (url) {
            final name = map[url];
            final file = name == null
                ? null
                : File('test/fixtures/images/$name');
            return file != null && file.existsSync()
                ? FileImage(file)
                : const AssetImage('assets/snapshot/cars.json');
          },
          wifiStatusCheck: () async => true,
          child: MaterialApp(
            navigatorKey: navigator,
            theme: ThemeData(fontFamily: _family, brightness: Brightness.dark),
            builder: (context, child) =>
                RepaintBoundary(key: root, child: child!),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: LaunchCalendarCard(
                  eventDates: const {'2026-11-12'},
                  initialMonth: DateTime(2026, 11),
                  selectedDate: DateTime(2026, 11, 12),
                  today: DateTime(2026, 11, 1),
                  dayCars: cars,
                  onSelectDate: (_) {},
                  onTapCar: (_) {},
                  onTapCarAt: (car, rect) async {
                    pushedRoute = FocalPageRoute<void>(
                        focalRect: rect,
                        builder: (_) => const Scaffold(
                          backgroundColor: Color(0xff111318),
                          body: Center(child: Text('详情')),
                        ),
                      );
                    await navigator.currentState!.push(pushedRoute!);
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      final imageContext = tester.element(find.byType(LaunchCalendarCard));
      for (final url in urls) {
        final name = map[url]!;
        await precacheImage(
          FileImage(File('test/fixtures/images/$name')),
          imageContext,
        );
      }
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('测试乙')),
      );
      await gesture.up();
      await tester.pump();
      const moments = [0, 60, 120, 200, 260, 350, 450, 620, 900];
      var previous = 0;
      for (final ms in moments) {
        await tester.pump(Duration(milliseconds: ms - previous));
        previous = ms;
        for (final car in cars) {
          final opacity = tester.widget<Opacity>(
            find.byKey(
              ValueKey('calendar-thumb-opacity-${car.id}'),
              skipOffstage: false,
            ),
          );
          expect(opacity.opacity, 0, reason: '收拢后至返回前原位缩略图保持隐藏');
        }
        if (captureScreenshots) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(root),
          );
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File('${out.path}/${ms.toString().padLeft(3, '0')}ms.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        }
        if (ms == 200) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(pushedRoute, isNotNull);
          expect(pushedRoute!.animation!.value, greaterThan(0),
              reason: '收拢结束后一帧内路由已开始展开');
        }
      }
    });
  });
}
