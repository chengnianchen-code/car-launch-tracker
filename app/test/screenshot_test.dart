// 截图测试：渲染 首页/待发布列表/已上市列表（三种能源标识）/已上市详情（官网按钮）/
// 工信部批次列表/第411批车辆/工信部详情/待发布详情（发布会事件） 八张 PNG
// （412x915 @2.625 → 1081x2402）。
//
// 要点：
// - 用 FontLoader 加载 macOS 系统真实中文字体 + MaterialIcons，避免方块字；
//   字体同时注册为 'CJKShot'（主题字体）与 'Roboto'（Material 默认字体族，
//   AppBar 标题/Chip 标签等显式样式会落到它，必须也注册）；
// - 数据用 assets/snapshot 快照，"今天"统一注入为 2026-10-31（真实抓取日，
//   所有截图用同一个 today）；
// - 首页的数据是异步加载的（runAsync 里 pumpAndSettle 不等真实异步 IO），
//   截图前用循环 pump 等到骨架消失、三分类数量 > 0 且与 categoryOf 统计一致；
//   截图前 pumpAndSettle 等所有入场动画结束；
// - 网络图片通过注入的 ImageProvider 工厂替换为 test/fixtures/images/
//   里预下载的本地图（dart tool/fetch_fixtures.dart 生成，选车规则与
//   本文件的 fixture 覆盖断言保持一致）；
// - 图片在 runAsync（真实异步）里 precache 预解码，保证截图稳定出图。
//
// 运行：RUN_SCREENSHOTS=1 flutter test test/screenshot_test.dart
//   （或先在项目里 touch test/.run_screenshots 再 flutter test，二选一即可）
// 输出：screenshots/home.png、category_pending.png、category_listed.png、
//       detail_listed.png、miit_batches.png、miit_batch.png、
//       detail_miit.png、detail_pending.png
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
import 'package:car_launch_tracker/ui/home_screen.dart';
import 'package:car_launch_tracker/ui/miit_batch_screen.dart';
import 'package:car_launch_tracker/ui/widgets/calendar.dart';
import 'package:car_launch_tracker/ui/widgets/car_list_card.dart';
import 'package:car_launch_tracker/ui/widgets/category_card.dart';
import 'package:car_launch_tracker/ui/widgets/miit_car_card.dart';
import 'package:car_launch_tracker/ui/widgets/skeleton.dart';

const _shotKey = Key('screenshot-root');
const _fontFamily = 'CJKShot';

/// 截图用车（与 tool/fetch_fixtures.dart 的选车规则保持一致）：
/// - 已上市详情：福特-锐界l（燃油 + 品牌官网按钮 + 参数全）；
/// - 待发布详情：大众-idera8x（发布会事件行最多的待发布车：预售发布会 + 亮相）；
/// - 工信部详情：吉利-hq6472（第411批、插混、无白底图 → 占位图）。
const _listedDetailCarId = '福特-锐界l';
const _pendingDetailCarId = '大众-idera8x';
const _miitDetailCarId = '吉利-hq6472';

/// 已上市列表截图用搜索词：'通' 恰好匹配 3 辆已上市车
/// （大通 大家9 纯电 / 大通 星际X 燃油 / 广汽传祺 越7四驱卫星通信版 混动），
/// 首屏即可同时看到三种能源标识（真实数据，不伪造）。
const _listedSearchKeyword = '通';

/// 中文字体候选（优先 ttc，失败换 ttf）。
const _cjkFontCandidates = [
  '/System/Library/Fonts/Hiragino Sans GB.ttc',
  '/System/Library/Fonts/STHeiti Medium.ttc',
  '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
  '/System/Library/Fonts/Supplemental/Songti.ttc',
];

Future<void> _loadFonts() async {
  ByteData? cjk;
  for (final path in _cjkFontCandidates) {
    try {
      final f = File(path);
      if (!f.existsSync()) continue;
      cjk = ByteData.sublistView(f.readAsBytesSync());
      break;
    } catch (_) {
      // 试下一个候选
    }
  }
  if (cjk == null) {
    fail('没有可用的中文字体（候选: ${_cjkFontCandidates.join(', ')}）');
  }
  // 主题字体族 + Material 默认字体族（AppBar 标题、Chip 标签等显式
  // TextStyle 会落到 'Roboto'，必须也注册，否则方块字）
  for (final family in [_fontFamily, 'Roboto']) {
    final loader = FontLoader(family)..addFont(Future.value(cjk));
    await loader.load();
  }

  // MaterialIcons：Flutter SDK 自带，避免图标渲染成方块。
  final iconPath =
      '${_flutterSdkRoot()}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  final iconFile = File(iconPath);
  if (iconFile.existsSync()) {
    final bytes = iconFile.readAsBytesSync();
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

/// 从当前 dart 可执行文件反推 Flutter SDK 根目录。
String _flutterSdkRoot() {
  final exe = File(Platform.resolvedExecutable);
  Directory? dir = exe.parent;
  var guard = 0;
  while (dir != null && guard < 8) {
    if (File('${dir.path}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf')
        .existsSync()) {
      return dir.path;
    }
    dir = dir.parent;
    guard++;
  }
  return '/Users/a1234/development/flutter';
}

ImageProvider Function(String) _fixtureFactory(Map<String, String> map) {
  return (String url) {
    final fname = map[url];
    if (fname != null) {
      final f = File('test/fixtures/images/$fname');
      if (f.existsSync()) return FileImage(f);
    }
    // 未知图片：加载必失败 → 走优雅占位（车辆图标 + 暂无图片）
    return FileImage(File('/nonexistent/fixture-${url.hashCode}.img'));
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String snapshot;
  late CarRepository repository;
  late SettingsStore settings;
  late Map<String, String> fixtureMap;

  setUpAll(() async {
    snapshot = await rootBundle.loadString('assets/snapshot/cars.json');
    SharedPreferences.setMockInitialValues({});
    fixtureMap = (jsonDecode(File('test/fixtures/images/map.json')
            .readAsStringSync()) as Map<String, dynamic>)
        .cast<String, String>();
  });

  Future<void> capture(WidgetTester tester, String filename) async {
    await tester.pumpAndSettle();
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(_shotKey));
    final image = await boundary.toImage(pixelRatio: 2.625);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    expect(data, isNotNull);
    final dir = Directory('screenshots');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final file = File('screenshots/$filename');
    file.writeAsBytesSync(data!.buffer.asUint8List());
    expect(file.lengthSync(), greaterThan(20000),
        reason: '$filename 太小，可能渲染失败');
  }

  Widget app(Widget home) {
    return RepaintBoundary(
      key: _shotKey,
      child: CarLaunchApp(
        repository: repository,
        settings: settings,
        fontFamily: _fontFamily,
        imageProviderFactory: _fixtureFactory(fixtureMap),
        home: home,
      ),
    );
  }

  /// 预解码所有 fixture 图：图片解码是真实异步，在 runAsync 里预载入
  /// ImageCache，之后 pump 时 Image 直接命中缓存，保证稳定出图。
  Future<void> precacheFixtures(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    final context = tester.element(find.byType(MaterialApp).first);
    for (final fname in fixtureMap.values.toSet()) {
      final f = File('test/fixtures/images/$fname');
      if (f.existsSync()) {
        await precacheImage(FileImage(f), context);
      }
    }
    await tester.pumpWidget(const SizedBox());
  }

  /// 循环 pump 直到 [ready] 为 true（runAsync 里真实异步 IO 不会被
  /// pumpAndSettle 等待，需要轮询）。
  Future<void> pumpUntil(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 200 && !ready(); i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('生成八张截图', (tester) async {
    // 截图运行较慢且只在改 UI 后需要：默认跳过（flutter test 全量也能过）。
    // 需要生成时用环境变量 RUN_SCREENSHOTS=1，或先 touch test/.run_screenshots
    final runScreenshots = Platform.environment['RUN_SCREENSHOTS'] == '1' ||
        File('test/.run_screenshots').existsSync();
    if (!runScreenshots) return;
    // 字体文件读取、图片解码/文件 IO 都是真实异步，需在 runAsync 里跑
    await tester.runAsync(() async {
      await _loadFonts();

      // 逻辑尺寸 412x915，devicePixelRatio 2.625（输出约 1081x2402）
      tester.view.physicalSize = const Size(1081, 2402);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(() {
        tester.view.reset();
        AppClock.now = DateTime.now;
      });

      // "今天"统一注入 2026-10-31（真实抓取日；所有截图用同一个 today）
      AppClock.now = () => DateTime(2026, 10, 31);
      final today = AppClock.now();

      final dir = Directory.systemTemp.createTempSync('car_shot_');
      addTearDown(() => dir.deleteSync(recursive: true));
      settings = SettingsStore();
      repository = CarRepository(
        settings: settings,
        client: MockClient((_) async => http.Response(snapshot, 200,
            headers: {'content-type': 'application/json; charset=utf-8'})),
        cacheDirProvider: () async => dir,
      );

      await precacheFixtures(tester);

      // 数据基准：直接载入一次（stage/next_event 已按注入的 today 重算）
      final result = await repository.load(refreshFromRemote: false);
      final cars = result.cars;
      final expectedCounts = <String, int>{};
      for (final c in cars) {
        final cat = categoryOf(c);
        if (cat != null) {
          expectedCounts[cat.id] = (expectedCounts[cat.id] ?? 0) + 1;
        }
      }
      final batches = result.miitBatches;

      // ---- fixture 覆盖断言：截图里实际出现的车都要有 fixture ----
      final needFixtures = <Car>{};
      // 首页当天列表（前 3 台）
      needFixtures.addAll(carsOnDate(cars, today).take(3));
      // 首页分类拼贴缩略图（每类排序后前 3 台有图车）
      for (final cat in carCategories) {
        final sorted = sortForCategory(
            cars.where((c) => categoryOf(c)?.id == cat.id).toList(), cat);
        var added = 0;
        for (final c in sorted) {
          if (c.imageUrl != null) {
            needFixtures.add(c);
            added++;
            if (added >= 3) break;
          }
        }
      }
      // 待发布列表首屏前 4 台（首屏可见前 2.5 张卡）
      final pendingSorted = sortForCategory(
          cars.where((c) => categoryOf(c)?.id == 'pending').toList(),
          categoryById('pending')!);
      needFixtures.addAll(pendingSorted.take(4));
      // 已上市列表：'通' 搜索出的 3 台（三种能源标识）
      final listedSorted = sortForCategory(
          cars.where((c) => categoryOf(c)?.id == 'listed').toList(),
          categoryById('listed')!);
      needFixtures.addAll(listedSorted.where((c) =>
          c.name.contains(_listedSearchKeyword) ||
          (c.brand ?? '').contains(_listedSearchKeyword)));
      // 详情用车
      final listedCar =
          cars.firstWhere((c) => c.id == _listedDetailCarId);
      final pendingCar =
          cars.firstWhere((c) => c.id == _pendingDetailCarId);
      final miitCar = cars.firstWhere((c) => c.id == _miitDetailCarId);
      needFixtures.addAll([listedCar, pendingCar]);
      for (final c in needFixtures) {
        if (c.imageUrl != null) {
          expect(fixtureMap.containsKey(c.imageUrl), isTrue,
              reason: '"${c.name}" 的图不在 fixture 里，先运行: '
                  'dart tool/fetch_fixtures.dart');
        }
      }
      // 工信部详情车无白底图 → 占位图，无需 fixture
      expect(miitCar.miit?.photoUrl, isNull);
      expect(miitCar.imageUrl, isNull);

      // ---- 首页：日历卡片（今天高亮 + 当天节点）+ 三分类入口 ----
      await tester.pumpWidget(app(const HomeScreen()));
      bool homeLoaded() {
        if (find.byType(SkeletonCalendarCard).evaluate().isNotEmpty) {
          return false;
        }
        final cards = tester
            .widgetList<CategoryCard>(find.byType(CategoryCard))
            .toList();
        return cards.length == 3 &&
            cards.every((c) => (c.count ?? 0) > 0);
      }

      await pumpUntil(tester, homeLoaded);
      // 截图前断言：骨架消失、动画结束、三分类数量 > 0 且与 categoryOf 统计一致
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonCalendarCard), findsNothing);
      final homeCards = tester
          .widgetList<CategoryCard>(find.byType(CategoryCard))
          .toList();
      expect(homeCards, hasLength(3));
      for (final card in homeCards) {
        expect(card.count, expectedCounts[card.category.id],
            reason: '首页 ${card.category.name} 数量应与 categoryOf 统计一致');
        expect(card.count! > 0, isTrue);
      }
      expect(find.byKey(const Key('cal-event-dot')), findsWidgets,
          reason: '日历上应有事件点');
      expect(find.byType(DayCarTile), findsWidgets,
          reason: '选中日期的当天车辆列表非空');
      await capture(tester, 'home.png');

      // ---- 待发布列表页（同一 today；首屏卡片带发布会事件行） ----
      await tester.pumpWidget(
          app(CategoryScreen(category: categoryById('pending')!)));
      await pumpUntil(
          tester, () => find.byType(CarListCard).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('待发布 · ${expectedCounts['pending']}辆'),
          findsOneWidget,
          reason: '待发布列表页标题数量应与首页一致');
      await capture(tester, 'category_pending.png');

      // ---- 已上市列表页：搜索'通' → 3 台车恰好覆盖纯电/混动/燃油 ----
      await tester.pumpWidget(
          app(CategoryScreen(category: categoryById('listed')!)));
      await pumpUntil(
          tester, () => find.byType(CarListCard).evaluate().isNotEmpty);
      await tester.enterText(find.byType(TextField), _listedSearchKeyword);
      await tester.pumpAndSettle();
      expect(find.byType(CarListCard), findsNWidgets(3));
      expect(find.text('纯电'), findsOneWidget);
      expect(find.text('混动'), findsOneWidget);
      expect(find.text('燃油'), findsOneWidget);
      // 滚到底部：让第三张卡的能源标识完整进入首屏
      await tester.drag(
          find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await capture(tester, 'category_listed.png');

      // ---- 已上市详情页（官网按钮） ----
      await tester.pumpWidget(
          app(DetailScreen(car: listedCar, miitBatches: batches)));
      await tester.pumpAndSettle();
      expect(find.text('查看官网'), findsOneWidget);
      expect(find.text('车辆基本参数'), findsOneWidget);
      await capture(tester, 'detail_listed.png');

      // ---- 工信部批次列表页（最近 10 批） ----
      await tester.pumpWidget(
          app(CategoryScreen(category: categoryById('miit')!)));
      await pumpUntil(tester,
          () => find.textContaining('第411批 · ').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.text('工信部 · 10批'), findsOneWidget);
      await capture(tester, 'miit_batches.png');

      // ---- 第411批车辆列表 ----
      final batch411 = batches.firstWhere((b) => b.batch == 411);
      await tester.pumpWidget(app(MiitBatchScreen(
        batch: batch411,
        miitBatches: batches,
      )));
      await pumpUntil(
          tester, () => find.byType(MiitCarCard).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(find.textContaining('第411批 · '), findsOneWidget);
      await capture(tester, 'miit_batch.png');

      // ---- 工信部详情页（公告信息 + 查看公告原文） ----
      await tester.pumpWidget(
          app(DetailScreen(car: miitCar, miitBatches: batches)));
      await tester.pumpAndSettle();
      expect(find.text('公告信息'), findsOneWidget);
      expect(find.text('查看公告原文'), findsOneWidget);
      await capture(tester, 'detail_miit.png');

      // ---- 待发布详情页（宣发节奏：发布会事件行） ----
      await tester.pumpWidget(
          app(DetailScreen(car: pendingCar, miitBatches: batches)));
      await tester.pumpAndSettle();
      expect(find.text('宣发节奏'), findsOneWidget);
      expect(find.textContaining('预售'), findsWidgets);
      await capture(tester, 'detail_pending.png');
    });
  });
}
