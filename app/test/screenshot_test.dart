// 截图测试：渲染 首页 / 详情页 / 编辑页 三张 PNG（412x915 @2.625 → 1081x2402）。
//
// 要点：
// - 用 FontLoader 加载 macOS 系统真实中文字体 + MaterialIcons，避免方块字；
//   字体同时注册为 'CJKShot'（主题字体）与 'Roboto'（Material 默认字体族，
//   AppBar 标题/Chip 标签等显式样式会落到它，必须也注册）；
// - 数据用 assets/snapshot 快照（"今天"注入为 2026-10-12，快照中节点最
//   密集月份里有发布会的日子，选中当天显示当天列表）；
// - 网络图片通过注入的 ImageProvider 工厂替换为 test/fixtures/images/
//   里预下载的本地图（dart tool/fetch_fixtures.dart 生成，选车规则与该
//   工具的 detailScore/pickDetailCar 保持一致）；
// - 图片在 runAsync（真实异步）里 precache 预解码，保证截图稳定出图。
//
// 运行：flutter test test/screenshot_test.dart
// 输出：screenshots/home.png、detail.png、edit.png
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
import 'package:car_launch_tracker/models/stage.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/ui/detail_screen.dart';
import 'package:car_launch_tracker/ui/edit_screen.dart';
import 'package:car_launch_tracker/ui/home_screen.dart';

const _shotKey = Key('screenshot-root');
const _fontFamily = 'CJKShot';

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
    // 未知图片：加载必失败 → 走优雅占位（品牌首字 + 渐变）
    return FileImage(File('/nonexistent/fixture-${url.hashCode}.img'));
  };
}

/// 详情页截图候选打分（与 tool/fetch_fixtures.dart 的 detailScore 同步）：
/// 亮点越像卖点（续航/价格/动力/智驾…）分越高；"预扣款/现款"等
/// 非卖点噪音条目扣分；要求 有图 + 时间线≥2 + 亮点≥2。
const _sellingCategories = <List<String>>[
  ['续航'],
  ['价格', '售价', '预售', '预订价'],
  ['动力', '插混', '混动', '纯电', '双电机', '电机', '马力', '最大功率'],
  ['智驾', '辅助驾驶', '激光雷达', '智能驾驶'],
  ['油耗'],
  ['轴距'],
];
const _noiseKeywords = ['预扣款', '现款', '配置或迎来升级', '细节升级'];

int _detailScore(Car car) {
  if (car.imageUrl == null ||
      car.timeline.length < 2 ||
      car.highlights.length < 2) {
    return -1;
  }
  var score = 0;
  for (final h in car.highlights) {
    final text = '${h.title} ${h.detail ?? ''}';
    for (final cat in _sellingCategories) {
      if (cat.any(text.contains)) {
        score += 20;
        break;
      }
    }
    for (final cat in _sellingCategories) {
      score += cat.where(text.contains).length * 10;
    }
    if (h.detail != null && h.detail!.isNotEmpty) score += 5;
    for (final k in _noiseKeywords) {
      if (text.contains(k)) score -= 25;
    }
  }
  if (car.timeline.any((e) => !e.confirmed)) score += 10;
  final types = car.timeline.map((e) => e.type).toSet();
  score += types.length * 2 + car.timeline.length;
  return score;
}

/// 从 fixture 覆盖的车里选得分最高的做详情页/编辑页截图。
Car _pickDetailCar(List<Car> cars, Map<String, String> fixtures) {
  final candidates = cars
      .where((c) =>
          _detailScore(c) >= 0 && fixtures.containsKey(c.imageUrl))
      .toList();
  if (candidates.isEmpty) {
    fail('没有 fixture 覆盖的候选车，先运行: dart tool/fetch_fixtures.dart');
  }
  candidates.sort((a, b) => _detailScore(b).compareTo(_detailScore(a)));
  return candidates.first;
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

  testWidgets('生成三张截图', (tester) async {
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

      // "今天"注入：快照中节点最密集月份（2026-10）里有发布会的日子
      AppClock.now = () => DateTime(2026, 10, 12);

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

      // 校验首页可见卡片（最近动态前 6 张有图车）都有 fixture
      final result = await repository.load(refreshFromRemote: false);
      final today = AppClock.now();
      final visible = sortByRecentActivity(result.cars, today)
          .take(6)
          .where((c) => c.imageUrl != null);
      for (final c in visible) {
        expect(fixtureMap.containsKey(c.imageUrl), isTrue,
            reason: '"${c.name}" 的图不在 fixture 里，先运行: '
                'dart tool/fetch_fixtures.dart');
      }

      // ---- 首页：日历（多个标记 + 选中当天列表）+ 钱包式卡片 ----
      await tester.pumpWidget(app(const HomeScreen()));
      await tester.pumpAndSettle();
      await capture(tester, 'home.png');

      // ---- 详情页（卖点最像样的车）----
      final detailCar = _pickDetailCar(result.cars, fixtureMap);
      await tester.pumpWidget(app(DetailScreen(car: detailCar)));
      await capture(tester, 'detail.png');

      // ---- 编辑页 ----
      await tester.pumpWidget(app(EditScreen(car: detailCar)));
      await capture(tester, 'edit.png');
    });
  });
}
