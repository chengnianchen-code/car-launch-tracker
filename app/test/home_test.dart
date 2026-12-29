// 首页交互测试：日历卡片（今天红点/事件点/当天节点列表）、分类入口、
// 下拉刷新、三级回退、加载中状态。
import 'fixtures/october_snapshot.dart';
import 'dart:async';
import 'dart:convert';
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
import 'package:car_launch_tracker/models/categories.dart';
import 'package:car_launch_tracker/models/stage.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/ui/category_screen.dart';
import 'package:car_launch_tracker/ui/detail_screen.dart';
import 'package:car_launch_tracker/ui/motion/container_route.dart';
import 'package:car_launch_tracker/ui/theme.dart';
import 'package:car_launch_tracker/ui/widgets/calendar.dart';
import 'package:car_launch_tracker/ui/widgets/car_list_card.dart';
import 'package:car_launch_tracker/ui/widgets/category_card.dart';
import 'package:car_launch_tracker/ui/widgets/skeleton.dart';

/// 1x1 透明 PNG（避免网络图片，测试只看布局与交互）。
final Uint8List kTinyPng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x62, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

Future<String> snapshotJson() async => octoberSnapshot();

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
    Future<bool?> Function()? network,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    AppClock.now = () => DateTime(2026, 10, 16); // 有 33 个节点的日子
    // 手机尺寸视口（默认 800x600 放不下首页布局）
    tester.view.physicalSize = const Size(1081, 2402);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('car_home_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore();
    final repository = CarRepository(
      snapshotLoader: () async => snapshot,
      settings: settings,
      client: client,
      cacheDirProvider: () async => dir,
    );
    await tester.pumpWidget(CarLaunchApp(
      repository: repository,
      settings: settings,
      imageProviderFactory: (url) => MemoryImage(kTinyPng),
      networkStatusCheck: network ?? () async => true,
      home: home,
    ));
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pumpAndSettle();
    addTearDown(() => AppClock.now = DateTime.now);
  }

  for (final state in ['ok', 'partial', 'rolled_back']) {
    testWidgets('晨读状态与排期 $state', (tester) async {
      const stamp = '2026-10-16T00:00:00';
      final cars = [for (final day in [25,16,17,18,26,27,31])
        {'id':'id$day','name':'车型$day','model':'车型$day','stage':'teaser',
         'verification':{'status':'verified'},'pending_date':'2026-10-$day',
         'timeline':[{'date':'2026-10-$day','type':'listed','confirmed':true,'source':'xchuxing'}]}];
      final data = {'schema_version':5,'generated_at':stamp, 'cars':state == 'rolled_back'
          ? [{'id':'old','name':'保留车型','verification':{'status':'verified'}}] : cars};
      final status = {'last_update':{'status':state,'data_generated_at':stamp,'finished_at':stamp,
        if(state=='rolled_back') 'error':'候选数据校验失败', 'added_count':1,'added_ids':['id17'],'failed_sources': state=='partial'?['新出行']:[]}};
      await pumpApp(tester, client: MockClient((req) async => http.Response.bytes(
        utf8.encode(jsonEncode(req.url.path.endsWith('status.json')?status:data)),200,
        headers:{'content-type':'application/json; charset=utf-8'})));
      expect(find.text('即将发布'),findsOneWidget);
      expect(find.text('未来 14 天'),findsOneWidget);
      expect(find.byKey(const Key('data-warning')),state == 'ok' ? findsNothing : findsOneWidget);
      expect(find.text(state=='rolled_back'?'更新失败':state=='partial'?'部分异常':'已更新'),findsOneWidget);
      await tester.tap(find.byKey(const Key('home-status-pill')));
      await tester.pumpAndSettle();
      expect(find.textContaining('在线最新'),findsWidgets);
      expect(find.text('当前版本 1.3.0 (build 4)'), findsOneWidget);
      expect(find.textContaining('数据版本 v5'),findsOneWidget);
      if(state=='rolled_back') {
        expect(find.text('候选数据校验失败'),findsOneWidget);
        expect(find.textContaining('自动更新失败'),findsWidgets);
      } else {
        expect(find.text('今日新增 1 辆'), findsOneWidget);
        expect(find.text('本周即将发布 3 辆'), findsOneWidget);
        if(state=='partial') expect(find.text('异常来源：新出行'),findsWidgets);
      }
      Navigator.pop(tester.element(find.text('立即刷新')));
      await tester.pumpAndSettle();
      if (state == 'rolled_back') {
        expect(find.textContaining('近期暂无明确排期'),findsOneWidget);
      } else {
        expect(find.text('今天'), findsWidgets);
        expect(find.text('明天'), findsOneWidget);
        expect(find.text('2天后'), findsOneWidget);
        expect(find.text('车型26'), findsOneWidget);
        expect(find.text('车型27'), findsNothing);
        expect(find.textContaining('›'), findsNothing);
        expect(find.byIcon(Icons.chevron_right), findsWidgets);
        expect(find.text('车型31'), findsNothing);
        expect(tester.getTopLeft(find.text('车型17')).dy,lessThan(tester.getTopLeft(find.text('车型18')).dy));
        await tester.tap(find.text('车型17'));
        await tester.pumpAndSettle();
        expect(ModalRoute.of(tester.element(find.byType(DetailScreen))),isA<ContainerRoute>());
      }
    });
  }

  testWidgets('首页渲染：日历卡片 + 今天高亮 + 当天节点 + 三分类入口', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      if (req.url.path.endsWith('status.json')) return http.Response('{"miit_pending":{}}', 200);
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));

    expect(find.text('新车宣发'), findsOneWidget);
    expect(find.text('2026年10月'), findsOneWidget);
    expect(find.byType(LaunchCalendarCard), findsOneWidget);

    // 今天（10-16）：红色实心圆 + 白字
    final todayText = tester.widget<Text>(find.text('16'));
    expect(todayText.style?.color, Colors.white);
    expect(todayText.style?.fontWeight, FontWeight.w700);
    final todayCircle = find
        .ancestor(of: find.text('16'), matching: find.byType(Container))
        .first;
    final deco = tester.widget<Container>(todayCircle).decoration
        as BoxDecoration?;
    expect(deco?.color, AppTheme.accent);
    expect(deco?.shape, BoxShape.circle);

    // 当天车型默认收起，点日期后在日历卡片内展开。
    expect(find.byType(DayCarTile), findsNothing);

    // 三分类入口卡片 + 数量（都 > 0）
    expect(find.byType(CategoryCard), findsNWidgets(3));
    expect(find.text('待发布'), findsOneWidget);
    expect(find.text('已上市'), findsOneWidget);
    expect(find.text('工信部'), findsOneWidget);
    final cards =
        tester.widgetList<CategoryCard>(find.byType(CategoryCard)).toList();
    expect(cards, hasLength(3));
    for (final card in cards) {
      expect(card.count, isNotNull);
      expect(card.count! > 0, isTrue);
    }

    // 日历上事件点（cal-event-dot）
    expect(find.byKey(const Key('cal-event-dot')), findsWidgets);

    expect(find.byKey(const Key('home-status-pill')), findsOneWidget);
  });

  testWidgets('加载中显示骨架卡片（非 0/空白）；完成后数量与 categoryOf 统计一致且 >0',
      (tester) async {
    final completer = Completer<http.Response>();
    await pumpApp(tester, client: MockClient((_) => completer.future));

    // 加载中：日历与分类入口都是骨架，没有"0 辆"、没有真实卡片
    expect(find.byType(SkeletonCalendarCard), findsOneWidget);
    expect(find.byType(SkeletonCategoryRows), findsOneWidget);
    expect(find.byType(LaunchCalendarCard), findsNothing);
    expect(find.byType(CategoryCard), findsNothing);
    expect(find.textContaining('0 辆'), findsNothing);

    // 完成加载
    completer.complete(http.Response(snapshot, 200,
        headers: {'content-type': 'application/json; charset=utf-8'}));
    await tester.pumpAndSettle();

    // 骨架消失，出现真实内容
    expect(find.byType(SkeletonCalendarCard), findsNothing);
    expect(find.byType(SkeletonCategoryRows), findsNothing);
    expect(find.byType(LaunchCalendarCard), findsOneWidget);

    // 与 CarRepository._mergeManual 相同：按 AppClock 重算阶段，缺少未来
    // 节点时保留抓取结果里的 nextEvent。
    final data = CarsData.parse(snapshot);
    final today = AppClock.now();
    final expected = <String, int>{};
    // Repository first collapses stable IDs into a map, just like its load path.
    final byId = <String, Car>{for (final c in data.cars) c.id: c};
    for (final c in byId.values) {
      final stage = computeStage(c.timeline, today) ?? c.stage;
      final next = computeNextEvent(c.timeline, today) ?? c.nextEvent;
      final recomputed = c.copyWith(
        stage: stage,
        nextEvent: next,
        clearNextEvent: next == null,
      );
      final cat = categoryOf(recomputed);
      if (cat != null) {
        expected[cat.id] = (expected[cat.id] ?? 0) + 1;
      }
    }
    final cards = tester
        .widgetList<CategoryCard>(find.byType(CategoryCard))
        .toList();
    expect(cards, hasLength(3));
    for (final card in cards) {
      expect(card.count, expected[card.category.id],
          reason: '${card.category.name} 数量应与 categoryOf 统计一致');
      expect(card.count! > 0, isTrue);
    }
  });

  testWidgets('日历：点事件日期在卡片内展开，再点收起；无事件日期不跳页', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      if (req.url.path.endsWith('status.json')) return http.Response('{"miit_pending":{}}', 200);
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));

    // 点 23 号（3 个车型）
    await tester.tap(find.text('23'));
    await tester.pumpAndSettle();
    expect(find.textContaining('10月23日 · 当天节点'), findsOneWidget);
    expect(find.byType(DayCarTile), findsNWidgets(3));
    expect(find.byType(Scaffold), findsOneWidget);
    await tester.tap(find.text('23'));
    await tester.pumpAndSettle();
    expect(find.byType(DayCarTile), findsNothing);

    // 点 1 号（无节点）→ 空文案
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    expect(find.byType(DayCarTile), findsNothing);
  });

  testWidgets('日历可左右切月（箭头）', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      if (req.url.path.endsWith('status.json')) return http.Response('{"miit_pending":{}}', 200);
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));

    // 卡片内还有当天列表行的 chevron，取第一个（月份标题行的箭头）
    final calRight = find
        .descendant(
            of: find.byType(LaunchCalendarCard),
            matching: find.byIcon(Icons.chevron_right))
        .first;
    final calLeft = find
        .descendant(
            of: find.byType(LaunchCalendarCard),
            matching: find.byIcon(Icons.chevron_left))
        .first;
    await tester.tap(calRight);
    await tester.pumpAndSettle();
    expect(find.text('2026年11月'), findsOneWidget);

    await tester.tap(calLeft);
    await tester.pumpAndSettle();
    expect(find.text('2026年10月'), findsOneWidget);
  });

  testWidgets('点分类卡片进入分类列表页（标题 = 分类名 + 数量）', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      if (req.url.path.endsWith('status.json')) return http.Response('{"miit_pending":{}}', 200);
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));

    await tester.tap(find.text('待发布'));
    await tester.pumpAndSettle();
    expect(find.byType(CategoryScreen), findsOneWidget);
    expect(find.textContaining('待发布 · '), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('工信部'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('工信部'));
    await tester.pumpAndSettle();
    expect(find.textContaining('工信部 · '), findsOneWidget);
  });

  testWidgets('下拉刷新重新拉取数据', (tester) async {
    var calls = 0;
    await pumpApp(tester, client: MockClient((req) async {
      if (req.url.path.endsWith('/cars.json')) calls++;
      if (req.url.path.endsWith('status.json')) return http.Response('{"miit_pending":{}}', 200);
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    expect(calls, 1);

    await tester.tap(find.byKey(const Key('home-status-pill')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('立即刷新'));
    await tester.pumpAndSettle();
    expect(calls, 2);

    // 下拉超过触发阈值 → 触发 CupertinoSliverRefreshControl
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 350));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // 指示器动画
    await tester.pumpAndSettle();
    expect(calls, 3);
  });

  testWidgets('拉不到远程数据时用快照并提示', (tester) async {
    // 快照读取（asset 通道）是真实 IO，需要 runAsync 才能完成
    await tester.runAsync(() async {
      await pumpApp(tester,
          client: MockClient((req) async => throw Exception('offline')));
      // 快照读取在真实事件循环上完成，多泵几帧等它回来
      for (var i = 0;
          i < 100 && find.text('未连接').evaluate().isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('未连接'),findsOneWidget);
      expect(find.byType(CategoryCard), findsNWidgets(3));
      await tester.tap(find.byKey(const Key('home-status-pill')));
      await tester.pumpAndSettle();
      expect(find.textContaining('内置快照'), findsWidgets);
      final reason=tester.widget<Text>(find.textContaining('未能更新最新数据').last).data!;
      expect(reason,contains('offline'));
      await tester.tap(find.text('数据源设置'));
      await tester.pumpAndSettle();
      expect(find.text('数据与更新状态').hitTestable(), findsOneWidget);
      expect(find.text(reason), findsOneWidget);
    });
  });

  testWidgets('启动断网立即显示快照与提示，重试联网成功后横幅消失', (tester) async {
    var online = false;
    var calls = 0;
    await pumpApp(tester, network: () async => online, client: MockClient((req) async {
      calls++;
      return http.Response.bytes(utf8.encode(req.url.path.endsWith('cars.json')
          ? snapshot : '{"miit_pending":{"batch":414,"missing":10,"helper_path":"miit/helper.html"}}'), 200);
    }));
    expect(calls, 0);
    expect(find.textContaining('当前无网络连接').hitTestable(),findsOneWidget);
    expect(find.textContaining('当前显示内置快照'),findsOneWidget);
    expect(find.text('查看详情'),findsOneWidget);
    online = true;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byKey(const Key('data-warning')),findsNothing);
    expect(find.textContaining('点此补图'),findsNothing);
  });

  testWidgets('只有巡检请求失败也展示提示，保留车辆列表', (tester) async {
    await pumpApp(tester, client:MockClient((req) async =>
      req.url.path.endsWith('status.json') ? http.Response('',503)
        : http.Response.bytes(utf8.encode(snapshot),200)));
    expect(find.textContaining('status.json 获取失败：HTTP 503'), findsOneWidget);
    expect(find.byType(LaunchCalendarCard), findsOneWidget);
    expect(find.text('重试'),findsOneWidget);
  });

  testWidgets('手动下拉失败可见原因并可检查设置', (tester) async {
    await pumpApp(tester, client:MockClient((_)async=>http.Response('',503)));
    await tester.drag(find.byType(CustomScrollView).first,const Offset(0,350));
    await tester.pump();
    await tester.pump(const Duration(seconds:1));
    await tester.pumpAndSettle();
    expect(find.descendant(of:find.byType(SnackBar),matching:find.textContaining('HTTP 503')),findsOneWidget);
    expect(find.text('去设置'),findsOneWidget);
  });

  testWidgets('设置入口可打开设置页', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      if (req.url.path.endsWith('status.json')) return http.Response('{"miit_pending":{}}', 200);
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('数据源设置'), findsWidgets);
  });

  testWidgets('首页搜索按工信部型号实时过滤、清空并可取消收起', (tester) async {
    await pumpApp(tester, client: MockClient((req) async {
      if (req.url.path.endsWith('status.json')) return http.Response('{"miit_pending":{}}', 200);
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    await tester.tap(find.byKey(const Key('home-search-button')));
    await tester.pumpAndSettle(const Duration(milliseconds: 40));
    expect(find.byKey(const Key('home-search-field')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('home-search-field')), 'CA6500');
    await tester.pump();
    expect(find.text('工信部 · 1'), findsOneWidget);
    expect(find.text('红旗 HS7'), findsOneWidget);
    expect(find.byType(CarListCard), findsOneWidget);
    await tester.tap(find.byKey(const Key('home-search-clear')));
    await tester.pump();
    expect(find.text('工信部 · 1'), findsNothing);
    expect(find.text('输入车型名、品牌或工信部型号'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle(const Duration(milliseconds: 40));
    expect(find.byKey(const Key('home-search-field')), findsNothing);
    expect(find.byKey(const Key('home-search-button')), findsOneWidget);
  });

  testWidgets('日历待发布日期点使用橙色，其他事件保留原色', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LaunchCalendarCard(
          eventDates: {'2026-11-03', '2026-11-05'},
          pendingDates: {'2026-11-03'},
          initialMonth: DateTime(2026, 11),
          selectedDate: DateTime(2026, 11, 1),
          today: DateTime(2026, 11, 1),
          dayCars: const [],
          onSelectDate: (_) {},
          onTapCar: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final dots = tester.widgetList<Container>(find.byKey(const Key('cal-event-dot')));
    expect(dots.any((dot) => (dot.decoration as BoxDecoration).color == const Color(0xFFFF9F0A)), isTrue);
    expect(dots.any((dot) => (dot.decoration as BoxDecoration).color == AppTheme.textTertiary), isTrue);
  });

}
