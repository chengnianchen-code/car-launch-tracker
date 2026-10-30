// 首页交互测试：日历（切月/点日期看当天车）、筛选、下拉刷新、懒加载。
import 'dart:io';

import 'package:flutter/material.dart';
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
import 'package:car_launch_tracker/ui/widgets/car_card.dart';
import 'package:car_launch_tracker/ui/widgets/car_image.dart';
import 'package:car_launch_tracker/ui/widgets/calendar.dart';

/// 1x1 透明 PNG（避免网络图片，测试只看布局与交互）。
final Uint8List kTinyPng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x62, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

Future<String> snapshotJson() =>
    rootBundle.loadString('assets/snapshot/cars.json');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String snapshot;

  setUpAll(() async {
    snapshot = await snapshotJson();
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    required http.Client client,
    Map<String, Object> prefs = const {},
    Widget? home,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    AppClock.now = () => DateTime(2026, 10, 12); // 最密集月份里有发布会的日子
    // 手机尺寸视口（默认 800x600 放不下首页布局）
    tester.view.physicalSize = const Size(1081, 2402);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('car_home_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore();
    final repository = CarRepository(
      settings: settings,
      client: client,
      cacheDirProvider: () async => dir,
    );
    await tester.pumpWidget(CarLaunchApp(
      repository: repository,
      settings: settings,
      imageProviderFactory: (url) => MemoryImage(kTinyPng),
      home: home,
    ));
    await tester.pumpAndSettle();
    addTearDown(() => AppClock.now = DateTime.now);
  }

  testWidgets('首页渲染：日历为注入的今天所在月，卡片懒加载', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));

    expect(find.text('新车宣发'), findsOneWidget);
    expect(find.text('2026年10月'), findsOneWidget);
    expect(find.byType(LaunchCalendar), findsOneWidget);
    // 当天（10-12，smart 精灵#2 发布会）列表默认展示
    expect(find.byType(DayCarRow), findsWidgets);
    expect(
      find.descendant(
          of: find.byType(DayCarRow), matching: find.textContaining('精灵#2')),
      findsOneWidget,
    );
    // 卡片懒加载：235 台车只渲染可视部分
    final cards = tester.widgetList<CarCard>(find.byType(CarCard)).length;
    expect(cards, lessThan(30));
    // 状态行
    expect(find.textContaining('已连接数据源'), findsOneWidget);
  });

  testWidgets('点日期：日历下方显示当天发布的车，可关闭', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));

    // 先关闭默认的当天列表
    await tester.tap(find.byIcon(Icons.close).first);
    await tester.pumpAndSettle();
    expect(find.byType(DayCarRow), findsNothing);

    // 点 16 号（工信部公告日，33 台）
    await tester.tap(find.text('16'));
    await tester.pumpAndSettle();
    expect(find.textContaining('10月16日 · 当天发布'), findsOneWidget);
    expect(find.byType(DayCarRow), findsNWidgets(12)); // 超过 12 台截断
    expect(find.textContaining('还有'), findsOneWidget);
  });

  testWidgets('日历可左右切月（箭头与滑动）', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));

    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pumpAndSettle();
    expect(find.text('2026年11月'), findsOneWidget);

    await tester.fling(
        find.byType(LaunchCalendar), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('2026年12月'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(find.text('2026年11月'), findsOneWidget);
  });

  testWidgets('筛选：工信部只显示工信部车，已上市只显示上市车', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));

    // 用 ChoiceChip 定位（卡片上的阶段徽标文本可能同名）
    await tester.tap(find.widgetWithText(ChoiceChip, '工信部'));
    await tester.pumpAndSettle();
    var first = tester.widget<CarCard>(find.byType(CarCard).first);
    expect(first.car.stage, 'miit');
    // 工信部车无图 → 占位样式
    expect(find.byType(CarImagePlaceholder), findsWidgets);

    await tester.tap(find.widgetWithText(ChoiceChip, '已上市'));
    await tester.pumpAndSettle();
    first = tester.widget<CarCard>(find.byType(CarCard).first);
    expect(first.car.stage, anyOf('listed', 'on_sale'));

    await tester.tap(find.widgetWithText(ChoiceChip, '预售中'));
    await tester.pumpAndSettle();
    first = tester.widget<CarCard>(find.byType(CarCard).first);
    expect(first.car.stage, 'presale');

    await tester.tap(find.widgetWithText(ChoiceChip, '全部'));
    await tester.pumpAndSettle();
    expect(find.byType(CarCard), findsWidgets);
  });

  testWidgets('下拉刷新重新拉取数据', (tester) async {
    var calls = 0;
    await pumpApp(tester, client: MockClient((req) async {
      calls++;
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    expect(calls, 1);

    // 下拉超过触发阈值 → 触发 RefreshIndicator
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 350));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // 指示器动画
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('拉不到远程数据时用快照并提示', (tester) async {
    // 快照读取（asset 通道）是真实 IO，需要 runAsync 才能完成
    await tester.runAsync(() async {
      await pumpApp(tester,
          client: MockClient((req) async => throw Exception('offline')));
      expect(find.textContaining('内置快照'), findsOneWidget);
      expect(find.byType(CarCard), findsWidgets);
    });
  });

  testWidgets('点卡片进入详情页（Hero 过渡）', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    final firstCard = find.byType(CarCard).first;
    await tester.tap(firstCard, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('功能亮点'), findsOneWidget);
    expect(find.text('宣发时间线'), findsOneWidget);
  });

  testWidgets('详情页时间线：已发生/未发生/待确认 状态正确', (tester) async {
    // 选一台同时有已发生节点、未来节点、未确认节点的车（容错数据变化）
    final data = CarsData.parse(snapshot);
    final today = DateTime(2026, 10, 12);
    Car? target;
    for (final c in data.cars) {
      final happened = c.timeline.where((e) => isHappened(e, today));
      final future = c.timeline.where((e) => !isHappened(e, today));
      if (happened.isNotEmpty &&
          future.isNotEmpty &&
          c.timeline.any((e) => !e.confirmed)) {
        target = c;
        break;
      }
    }
    if (target == null) return; // 数据变化后可能没有
    await pumpApp(
      tester,
      client: MockClient((req) async => http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'})),
      home: DetailScreen(car: target),
    );
    expect(find.text('功能亮点'), findsOneWidget);
    expect(find.text('宣发时间线'), findsOneWidget);
    // 已发生节点实心、未来节点空心（灰色+未发生），未确认带"待确认"标签
    expect(find.text('已发生'), findsWidgets);
    expect(find.text('未发生'), findsWidgets);
    expect(find.text('待确认'), findsWidgets);
  });

  testWidgets('设置入口可打开设置页', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('数据源地址'), findsOneWidget);
  });
}
