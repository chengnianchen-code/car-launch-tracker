// schema v5 App 截图回归：RUN_SCREENSHOTS=1 flutter test test/screenshot_test.dart
import 'fixtures/october_snapshot.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:car_launch_tracker/app_clock.dart';
import 'package:car_launch_tracker/main.dart';
import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/models/categories.dart';
import 'package:car_launch_tracker/models/stage.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/ui/category_screen.dart';
import 'package:car_launch_tracker/ui/detail_screen.dart';
import 'package:car_launch_tracker/ui/miit_batch_screen.dart';
import 'package:car_launch_tracker/ui/theme.dart';
import 'package:car_launch_tracker/ui/home_screen.dart';
import 'package:car_launch_tracker/ui/widgets/calendar.dart';
import 'package:car_launch_tracker/ui/widgets/car_list_card.dart';
import 'package:car_launch_tracker/ui/widgets/miit_car_card.dart';

const _fontFamily = 'CJKShot';
const _miitAsset = 'assets/miit/';
const _cjkFontCandidates = [
  '/System/Library/Fonts/Hiragino Sans GB.ttc',
  '/System/Library/Fonts/STHeiti Medium.ttc',
  '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
  '/System/Library/Fonts/Supplemental/Songti.ttc',
];

ImageProvider Function(String) _fixtureFactory(Map<String, String> map) {
  return (url) {
    final name = map[url];
    final file = name == null ? null : File('test/fixtures/images/$name');
    return file != null && file.existsSync()
        ? FileImage(file)
        : FileImage(File('/nonexistent/screenshot-fixture-${url.hashCode}'));
  };
}

Future<void> _loadFonts() async {
  ByteData? cjk;
  for (final path in _cjkFontCandidates) {
    final file = File(path);
    if (file.existsSync()) {
      cjk = ByteData.sublistView(file.readAsBytesSync());
      break;
    }
  }
  if (cjk == null) fail('找不到可用的系统中文字体');
  for (final family in [_fontFamily, 'Roboto']) {
    await (FontLoader(family)..addFont(Future.value(cjk))).load();
  }
  var dir = File(Platform.resolvedExecutable).parent;
  for (var i = 0; i < 8; i++) {
    final path =
        '${dir.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
    if (File(path).existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(
            Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
          ))
          .load();
      break;
    }
    dir = dir.parent;
  }
}

bool miitAsset(Image widget) {
  final provider = widget.image;
  final image = provider is ResizeImage ? provider.imageProvider : provider;
  return image is AssetImage && image.assetName.startsWith(_miitAsset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('双主题关键页面截图', (tester) async {
    if (Platform.environment['RUN_SCREENSHOTS'] != '1') return;
    await tester.runAsync(() async {
      await _loadFonts();
      tester.view.physicalSize = const Size(1080, 2320);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      AppClock.now = () => DateTime(2026, 11, 1, 12);
      addTearDown(() => AppClock.now = DateTime.now);
      final snapshot = octoberSnapshot();
      final parsed = CarsData.parse(snapshot);
      final fixtures = (jsonDecode(
        File('test/fixtures/images/map.json').readAsStringSync(),
      ) as Map).cast<String, String>();
      final dir = Directory.systemTemp.createTempSync('theme-shot');
      addTearDown(() => dir.deleteSync(recursive: true));
      SharedPreferences.setMockInitialValues({'theme_mode': 'light'});
      final settings = SettingsStore();
      var offline = false;
      final repo = CarRepository(
        settings: settings,
        cacheDirProvider: () async => dir,
        snapshotLoader: () async => snapshot,
        client: MockClient(
          (req) async => offline
              ? http.Response('', 503)
              : http.Response.bytes(
                  utf8.encode(req.url.path.endsWith('/cars.json') ? snapshot : '{"miit_pending":{}}'),
                  200,
                  headers: {'content-type': 'application/json; charset=utf-8'},
                ),
        ),
      );
      const root = Key('theme-shot');
      final output = Directory('test/screenshots/v12_theme')
        ..createSync(recursive: true);
      Future<void> show(Widget page) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: root,
            child: CarLaunchApp(
              key: UniqueKey(),
              settings: settings,
              repository: repo,
              home: page,
              fontFamily: _fontFamily,
              imageProviderFactory: _fixtureFactory(fixtures),
              networkStatusCheck: () async => true,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> shot(String name) async {
        await tester.pumpAndSettle();
        for (var i = 0; i < 6; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          await tester.pump(const Duration(milliseconds: 100));
        }
        final image = await tester
            .renderObject<RenderRepaintBoundary>(find.byKey(root))
            .toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('${output.path}/$name.png')
            .writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
        expect(tester.takeException(), isNull);
      }

      await show(const HomeScreen());
      await shot('home_light');
      await settings.setThemeMode('dark');
      await show(const HomeScreen());
      await shot('home_dark');
      offline = true;
      await settings.setThemeMode('light');
      await show(const HomeScreen());
      for (var i = 0; i < 100 && find.text('未连接').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
      expect(find.text('未连接'), findsOneWidget);
      await tester.tap(find.byKey(const Key('home-status-pill')));
      await shot('offline_sheet');
      await tester.tap(find.text('数据源设置'));
      await shot('settings_data_light');
      Scrollable.of(tester.element(find.text('外观'))).position.jumpTo(0);
      await shot('settings_appearance_light');
      await show(CategoryScreen(category: categoryById('pending')!));
      await shot('list_light');
      await show(
        DetailScreen(
          car: parsed.cars.firstWhere((car) => car.name == '银河 星耀6'),
        ),
      );
      await shot('detail_light');
      await tester.pumpWidget(const SizedBox());
    });
  });
  testWidgets('晨读首页使用本轮数据生成截图', (tester) async {
    if (Platform.environment['RUN_SCREENSHOTS'] != '1') return;
    await tester.runAsync(() async {
      await _loadFonts();
      tester.view.physicalSize = const Size(1081, 2402);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final snapshot = await rootBundle.loadString('assets/snapshot/cars.json');
      final data = CarsData.parse(snapshot);
      AppClock.now = () => DateTime.parse(data.generatedAt!).toLocal();
      addTearDown(() => AppClock.now = DateTime.now);
      SharedPreferences.setMockInitialValues({});
      final dir = Directory.systemTemp.createTempSync('morning-shot');
      addTearDown(() => dir.deleteSync(recursive: true));
      final settings = SettingsStore();
      final statusFile = File('../data/status.json');
      final repository = CarRepository(
        snapshotLoader: () async => snapshot,
        settings: settings,
        cacheDirProvider: () async => dir,
        client: MockClient(
          (req) async => http.Response.bytes(
            utf8.encode(
              req.url.path.endsWith('status.json')
                  ? (statusFile.existsSync()
                        ? statusFile.readAsStringSync()
                        : '{"miit_pending":{}}')
                  : snapshot,
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      );
      const root = Key('morning-shot');
      await tester.pumpWidget(
        RepaintBoundary(
          key: root,
          child: CarLaunchApp(
            repository: repository,
            settings: settings,
            fontFamily: _fontFamily,
            networkStatusCheck: () async => true,
            imageProviderFactory: (url) => FileImage(
              File('../logs/shot-images/${Uri.parse(url).pathSegments.last}'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 100 && find.text('未来 14 天').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
      expect(find.text('未来 14 天'), findsOneWidget);
      expect(find.byKey(const Key('home-status-pill')), findsOneWidget);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final image = await tester
          .renderObject<RenderRepaintBoundary>(find.byKey(root))
          .toImage(pixelRatio: 2.625);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('../logs/morning-home.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });

  testWidgets('生成 schema v5 五张截图并验证关键内容', (tester) async {
    if (Platform.environment['RUN_SCREENSHOTS'] != '1' &&
        !File('test/.run_screenshots').existsSync()) {
      return;
    }

    await tester.runAsync(() async {
      await _loadFonts();
      tester.view.physicalSize = const Size(1081, 2402);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(() {
        tester.view.reset();
        AppClock.now = DateTime.now;
      });
      AppClock.now = () => DateTime(2026, 10, 31);
      SharedPreferences.setMockInitialValues({});
      final snapshot = octoberSnapshot();
      final snapshotJson = jsonDecode(snapshot) as Map<String, dynamic>;
      final fixtureMap = (jsonDecode(
        File('test/fixtures/images/map.json').readAsStringSync(),
      ) as Map<String, dynamic>).cast<String, String>();
      final parsed = CarsData.fromJson(snapshotJson);
      expect(parsed.schemaVersion, 5);
      final dir = Directory.systemTemp.createTempSync('car_shot_v5_');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/cars.json').writeAsStringSync(snapshot);
      final settings = SettingsStore();
      final repository = CarRepository(
        snapshotLoader: () async => snapshot,
        settings: settings,
        // 所有请求失败，明确覆盖数据服务离线时的内置快照路径。
        client: MockClient((_) async => throw const SocketException('offline')),
        cacheDirProvider: () async => dir,
      );
      const root = Key('screenshot-root');
      Widget app(Widget home) => RepaintBoundary(
        key: root,
        child: CarLaunchApp(
          repository: repository,
          settings: settings,
          fontFamily: _fontFamily,
          imageProviderFactory: _fixtureFactory(fixtureMap),
          networkStatusCheck: () async => true,
          home: home,
        ),
      );

      final output = Directory('../logs/screenshots/v5')
        ..createSync(recursive: true);
      Future<void> capture(String name) async {
        await tester.pumpAndSettle();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(root),
        );
        final image = await boundary.toImage(pixelRatio: 2.625);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        expect(bytes, isNotNull);
        final file = File('${output.path}/$name')
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
        expect(file.lengthSync(), greaterThan(20000));
      }

      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      final preloadContext = tester.element(find.byType(MaterialApp));
      for (final name in fixtureMap.values.toSet()) {
        final file = File('test/fixtures/images/$name');
        if (file.existsSync()) {
          await precacheImage(FileImage(file), preloadContext);
        }
      }
      await tester.pumpWidget(const SizedBox());

      // 1. 首页日历；10 月没有待发布橙点时直接展示 11 月视图。
      final calendarCars = parsed.cars.where(
        (c) =>
            c.verificationStatus == null || c.verificationStatus == 'verified',
      );
      final orangeDates = calendarCars
          .map((c) => pendingDateFor(c, DateTime(2026, 10, 31)))
          .whereType<DateTime>()
          .map(formatDate)
          .whereType<String>()
          .toSet();
      await tester.pumpWidget(
        app(
          Scaffold(
            appBar: AppBar(title: const Text('新车宣发')),
            body: LaunchCalendarCard(
              eventDates: buildCalendarEventDates(calendarCars),
              pendingDates: orangeDates,
              initialMonth: DateTime(2026, 11),
              selectedDate: DateTime(2026, 10, 31),
              today: DateTime(2026, 10, 31),
              dayCars: const [],
              onSelectDate: (_) {},
              onTapCar: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      bool hasOrangePendingDot() => tester
          .widgetList<Container>(find.byKey(const Key('cal-event-dot')))
          .any(
            (w) =>
                (w.decoration as BoxDecoration?)?.color ==
                const Color(0xFFFF9F0A),
          );
      expect(hasOrangePendingDot(), isTrue, reason: '日历待发布日期应至少有一个橙色事件点');
      expect(find.text('2026年11月'), findsOneWidget);
      await capture('home_calendar.png');

      // 2. 待发布：只显示 9 辆未来明确日期车辆，银河 星耀6 最早。
      final upcoming = parsed.cars
          .where(
            (c) =>
                c.pendingDate != null &&
                c.pendingDate!.compareTo('2026-10-31') > 0 &&
                c.verificationStatus == 'verified',
          )
          .toList();
      expect(upcoming, hasLength(9));
      expect(
        upcoming.firstWhere((c) => c.name == '银河 星耀6').pendingDate,
        '2026-11-03',
      );
      expect(upcoming.any((c) => c.name.contains('MONA L03')), isFalse);
      await tester.pumpWidget(
        app(CategoryScreen(category: categoryById('pending')!)),
      );
      for (
        var i = 0;
        i < 100 && find.byType(CarListCard).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(find.text('待发布 · 9辆'), findsOneWidget);
      expect(find.textContaining('银河 星耀6'), findsWidgets);
      expect(find.textContaining('MONA L03'), findsNothing);
      await capture('pending_list.png');

      // 3. 已上市混动 HEV 卡片。
      final hev = parsed.cars.firstWhere(
        (c) =>
            c.id == '魏牌-高山8hev' &&
            c.energyType == 'hybrid' &&
            c.energySubType == 'hev' &&
            c.verificationStatus == 'verified',
      );
      await tester.pumpWidget(
        app(CategoryScreen(category: categoryById('listed')!)),
      );
      for (
        var i = 0;
        i < 100 && find.byType(CarListCard).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.enterText(find.byType(TextField), hev.name);
      await tester.pumpAndSettle();
      expect(find.byType(CarListCard), findsOneWidget);
      expect(find.text('混动'), findsOneWidget);
      final badgeText = tester.widget<Text>(find.text('混动'));
      expect(badgeText.style?.color, AppTheme.hybridColor);
      await capture('hybrid_card.png');

      // 4. 第 411 批有 25 张本地工信部照片；网络 client 仍保持失败。
      final batch = parsed.miitBatches.firstWhere((b) => b.batch == 411);
      final photoCars = parsed.cars
          .where(
            (c) =>
                c.miit?.batch == 411 &&
                c.miit?.photoUrl?.startsWith('images/miit/') == true,
          )
          .toList();
      expect(photoCars, isNotEmpty);
      await tester.pumpWidget(
        app(MiitBatchScreen(batch: batch, miitBatches: parsed.miitBatches)),
      );
      for (
        var i = 0;
        i < 100 && find.byType(MiitCarCard).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      final assetImages = tester
          .widgetList<Image>(find.byType(Image))
          .where((image) => miitAsset(image));
      expect(assetImages, isNotEmpty, reason: '至少一张本地工信部 asset 图应渲染');
      // 资产图在测试里要在真实异步里预解码，否则截图时还是空白。
      final ctx = tester.element(find.byType(MiitBatchScreen));
      for (final c in photoCars) {
        final name = c.miit!.photoUrl!.split('/').last;
        await precacheImage(AssetImage('$_miitAsset$name'), ctx);
      }
      // 滚到第一张有照片的卡片，让截图首屏就能看到工信部白底图。
      final firstPhoto = find.byWidgetPredicate(
        (w) => w is Image && miitAsset(w),
      );
      await tester.ensureVisible(firstPhoto.first);
      await tester.pumpAndSettle();
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
      await capture('miit_batch_photos.png');

      // 4b. 工信部照片铺满：详情头图同样 cover，不留黑白边。
      await tester.pumpWidget(
        app(
          DetailScreen(car: photoCars.first, miitBatches: parsed.miitBatches),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
      final miitImgs = tester
          .widgetList<Image>(find.byType(Image))
          .where((image) => miitAsset(image));
      expect(miitImgs, isNotEmpty);
      expect(
        miitImgs.every((i) => i.fit == BoxFit.cover),
        isTrue,
        reason: '工信部照片必须 cover 铺满',
      );
      await capture('miit_detail_header.png');

      // 4c. 其他批次没有照片：整块占位，不是黑框。
      final otherBatch = parsed.miitBatches.firstWhere((b) => b.batch != 411);
      await tester.pumpWidget(
        app(
          MiitBatchScreen(batch: otherBatch, miitBatches: parsed.miitBatches),
        ),
      );
      for (
        var i = 0;
        i < 100 && find.byType(MiitCarCard).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      await capture('miit_no_photo.png');

      // 5. 车系库透明 PNG 来源详情。
      final libraryCar = parsed.cars.firstWhere(
        (c) =>
            c.imageSource?['kind'] == 'autohome_series_png' &&
            c.verificationStatus == 'verified' &&
            c.stage == 'listed',
      );
      await tester.pumpWidget(
        app(DetailScreen(car: libraryCar, miitBatches: parsed.miitBatches)),
      );
      await tester.pumpAndSettle();
      expect(find.text('图片来源：汽车之家车系图库'), findsOneWidget);
      await capture('autohome_library_card.png');
    });
  });
}
