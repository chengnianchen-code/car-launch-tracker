// 截图测试：渲染 首页/三个分类列表/新能源详情/燃油详情/编辑 七张 PNG
// （412x915 @2.625 → 1081x2402）。
//
// 要点：
// - 用 FontLoader 加载 macOS 系统真实中文字体 + MaterialIcons，避免方块字；
//   字体同时注册为 'CJKShot'（主题字体）与 'Roboto'（Material 默认字体族，
//   AppBar 标题/Chip 标签等显式样式会落到它，必须也注册）；
// - 数据用 assets/snapshot 快照（"今天"注入为 2026-10-16，当天有 33 个节点，
//   首页默认选中今天，日历下方列出当天车辆）；
// - 网络图片通过注入的 ImageProvider 工厂替换为 test/fixtures/images/
//   里预下载的本地图（dart tool/fetch_fixtures.dart 生成，选车规则与
//   本文件的 fixture 覆盖断言保持一致）；
// - 图片在 runAsync（真实异步）里 precache 预解码，保证截图稳定出图。
//
// 运行：flutter test test/screenshot_test.dart
// 输出：screenshots/home.png、category_pending.png、category_listed.png、
//       category_miit.png、detail_nev.png、detail_ice.png、edit.png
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
import 'package:car_launch_tracker/ui/edit_screen.dart';
import 'package:car_launch_tracker/ui/home_screen.dart';

const _shotKey = Key('screenshot-root');
const _fontFamily = 'CJKShot';

/// 截图里用作详情页/编辑页的车（有图 + 参数较全）。
const _nevDetailCarId = '吉利银河-tt'; // 纯电：尺寸/电池/电机/续航/指导价齐全
const _iceDetailCarId = '福特-锐界l'; // 燃油：尺寸/排量/功率/指导价齐全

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

  testWidgets('生成七张截图', (tester) async {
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

      // "今天"注入：2026-10-16（33 个节点，日历当天列表有内容）
      AppClock.now = () => DateTime(2026, 10, 16);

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

      final result = await repository.load(refreshFromRemote: false);
      final cars = result.cars;
      final today = AppClock.now();

      // ---- fixture 覆盖断言：截图里实际出现的车都要有 fixture ----
      final needFixtures = <Car>{};
      // 首页当天列表（前 3 台）
      needFixtures.addAll(carsOnDate(cars, today).take(3));
      // 首页分类拼贴 + 分类列表页前 4 台（有图的）
      for (final cat in carCategories) {
        final sorted = sortForCategory(
            cars.where((c) => categoryOf(c)?.id == cat.id).toList(), cat);
        needFixtures.addAll(sorted.take(3));
        needFixtures.addAll(sorted.take(4));
      }
      // 详情/编辑用车
      final nevCar =
          cars.firstWhere((c) => c.id == _nevDetailCarId);
      final iceCar =
          cars.firstWhere((c) => c.id == _iceDetailCarId);
      needFixtures.add(nevCar);
      needFixtures.add(iceCar);
      for (final c in needFixtures) {
        if (c.imageUrl != null) {
          expect(fixtureMap.containsKey(c.imageUrl), isTrue,
              reason: '"${c.name}" 的图不在 fixture 里，先运行: '
                  'dart tool/fetch_fixtures.dart');
        }
      }

      // ---- 首页：日历卡片（今天高亮 + 当天节点）+ 三分类入口 ----
      await tester.pumpWidget(app(const HomeScreen()));
      await tester.pumpAndSettle();
      await capture(tester, 'home.png');

      // ---- 分类列表页 ×3 ----
      await tester
          .pumpWidget(app(CategoryScreen(category: categoryById('pending')!)));
      await tester.pumpAndSettle();
      await capture(tester, 'category_pending.png');

      await tester
          .pumpWidget(app(CategoryScreen(category: categoryById('listed')!)));
      await tester.pumpAndSettle();
      await capture(tester, 'category_listed.png');

      await tester
          .pumpWidget(app(CategoryScreen(category: categoryById('miit')!)));
      await tester.pumpAndSettle();
      await capture(tester, 'category_miit.png');

      // ---- 新能源车详情 ----
      await tester.pumpWidget(app(DetailScreen(car: nevCar)));
      await tester.pumpAndSettle();
      await capture(tester, 'detail_nev.png');

      // ---- 燃油车详情 ----
      await tester.pumpWidget(app(DetailScreen(car: iceCar)));
      await tester.pumpAndSettle();
      await capture(tester, 'detail_ice.png');

      // ---- 编辑页（新能源车） ----
      await tester.pumpWidget(app(EditScreen(car: nevCar)));
      await tester.pumpAndSettle();
      await capture(tester, 'edit.png');
    });
  });
}
