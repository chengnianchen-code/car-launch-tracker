// 截图测试：渲染 首页 / 详情页 / 编辑页 三张 PNG（412x915 @2.625 → 1081x2402）。
//
// 要点：
// - 用 FontLoader 加载 macOS 系统真实中文字体 + MaterialIcons，避免方块字；
// - 数据用 assets/snapshot 快照（"今天"注入为 2026-10-12，快照中节点最
//   密集月份里有发布会的日子，选中当天显示当天列表）；
// - 网络图片通过注入的 ImageProvider 工厂替换为 test/fixtures/images/
//   里预下载的本地图（tool/fetch_fixtures.dart 生成）。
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
  var cjkLoaded = false;
  for (final path in _cjkFontCandidates) {
    try {
      final f = File(path);
      if (!f.existsSync()) continue;
      final bytes = f.readAsBytesSync();
      final loader = FontLoader(_fontFamily)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      cjkLoaded = true;
      break;
    } catch (_) {
      // 试下一个候选
    }
  }
  if (!cjkLoaded) {
    fail('没有可用的中文字体（候选: ${_cjkFontCandidates.join(', ')}）');
  }

  // MaterialIcons：Flutter SDK 自带，避免图标渲染成方块。
  final flutterRoot = _flutterSdkRoot();
  final iconPath = '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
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

/// 详情页截图选车：有图、时间线节点多、有亮点、含未确认节点。
Car _pickDetailCar(List<Car> cars) {
  for (final c in cars) {
    if (c.id == '比亚迪-秦max' && c.imageUrl != null) return c;
  }
  final candidates = cars
      .where((c) =>
          c.imageUrl != null &&
          c.timeline.length >= 2 &&
          c.highlights.isNotEmpty)
      .toList();
  if (candidates.isEmpty) {
    return cars.firstWhere((c) => c.imageUrl != null);
  }
  candidates.sort((a, b) {
    final ua = a.timeline.any((t) => !t.confirmed) ? 1 : 0;
    final ub = b.timeline.any((t) => !t.confirmed) ? 1 : 0;
    if (ua != ub) return ub.compareTo(ua);
    return b.timeline.length.compareTo(a.timeline.length);
  });
  return candidates.first;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String snapshot;
  late CarRepository repository;
  late SettingsStore settings;

  setUpAll(() async {
    snapshot = await rootBundle.loadString('assets/snapshot/cars.json');
    SharedPreferences.setMockInitialValues({});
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
    final fixtureMap = jsonDecode(
            File('test/fixtures/images/map.json').readAsStringSync())
        as Map<String, dynamic>;
    return RepaintBoundary(
      key: _shotKey,
      child: CarLaunchApp(
        repository: repository,
        settings: settings,
        fontFamily: _fontFamily,
        imageProviderFactory:
            _fixtureFactory(fixtureMap.cast<String, String>()),
        home: home,
      ),
    );
  }

  testWidgets('生成三张截图', (tester) async {
    // 图片解码/文件读取是真实 IO，需在 runAsync（真实异步）里跑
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

      // ---- 首页：日历（多个标记 + 选中当天列表）+ 钱包式卡片 ----
      await tester.pumpWidget(app(const HomeScreen()));
      await tester.pumpAndSettle();
      await capture(tester, 'home.png');

      // ---- 详情页 ----
      final result = await repository.load(refreshFromRemote: false);
      final detailCar = _pickDetailCar(result.cars);
      await tester.pumpWidget(app(DetailScreen(car: detailCar)));
      await capture(tester, 'detail.png');

      // ---- 编辑页 ----
      await tester.pumpWidget(app(EditScreen(car: detailCar)));
      await capture(tester, 'edit.png');
    });
  });
}
