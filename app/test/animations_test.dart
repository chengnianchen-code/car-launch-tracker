// 动画/交互测试：统一焦点路由、PressableScale 按压缩放、
// 骨架屏（加载中）、日历滑动切月 + 选中日期弹跳、下拉刷新轻震动。
import 'fixtures/october_snapshot.dart';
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
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/ui/detail_screen.dart';
import 'package:car_launch_tracker/ui/home_screen.dart';
import 'package:car_launch_tracker/ui/widgets/calendar.dart';
import 'package:car_launch_tracker/ui/widgets/car_list_card.dart';
import 'package:car_launch_tracker/ui/widgets/miit_car_card.dart';
import 'package:car_launch_tracker/ui/widgets/pressable_scale.dart';
import 'package:car_launch_tracker/ui/motion/motion_spec.dart';
import 'package:car_launch_tracker/ui/motion/container_route.dart';

final Uint8List kTinyPng = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x62,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

Future<String> snapshotJson() async => octoberSnapshot();

Car testCar({String id = '测试-ev', String stage = 'listed'}) => Car(
  id: id,
  brand: '测试',
  model: 'EV',
  name: '测试 EV',
  imageUrl: null,
  stage: stage,
  params: {'energy_type': CarParam(value: 'bev', source: 'autohome_params')},
  timeline: [
    TimelineEvent(
      type: 'listed',
      date: DateTime(2026, 10, 16),
      confirmed: true,
      source: 'autohome',
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String snapshot;

  setUpAll(() async {
    snapshot = await snapshotJson();
  });

  Future<CarRepository> pumpApp(
    WidgetTester tester, {
    required http.Client client,
    Widget? home,
    DateTime? today,
  }) async {
    SharedPreferences.setMockInitialValues({});
    AppClock.now = () => today ?? DateTime(2026, 10, 16);
    tester.view.physicalSize = const Size(1081, 2402);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    addTearDown(() => AppClock.now = DateTime.now);
    final dir = Directory.systemTemp.createTempSync('car_anim_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore();
    final repository = CarRepository(
      snapshotLoader: () async => snapshot,
      settings: settings,
      client: client,
      cacheDirProvider: () async => dir,
    );
    await tester.pumpWidget(
      CarLaunchApp(
        repository: repository,
        settings: settings,
        imageProviderFactory: (url) => MemoryImage(kTinyPng),
        networkStatusCheck: () async => true,
        home: home,
      ),
    );
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('卡片和详情不使用多个 Hero，避免与焦点展开冲突', (tester) async {
    final car = testCar();
    await pumpApp(
      tester,
      client: MockClient((req) async => http.Response('{"cars": []}', 200)),
      home: Scaffold(
        body: ListView(children: [CarListCard(car: car)]),
      ),
    );
    expect(find.byType(Hero), findsNothing);

    // 工信部卡片也由页面焦点转场承担视觉连续性。
    await tester.pumpWidget(const SizedBox());
    await pumpApp(
      tester,
      client: MockClient((req) async => http.Response('{"cars": []}', 200)),
      home: Scaffold(
        body: ListView(children: [MiitCarCard(car: car)]),
      ),
    );
    expect(find.byType(Hero), findsNothing);

    // 详情页不声明额外共享元素。
    await tester.pumpWidget(const SizedBox());
    await pumpApp(
      tester,
      client: MockClient((req) async => http.Response('{"cars": []}', 200)),
      home: DetailScreen(car: car),
    );
    expect(find.byType(Hero), findsNothing);
  });

  testWidgets('统一规格驱动对称容器路由，reduce-motion 使用 150ms 淡入', (tester) async {
    late Duration normal;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            normal = MotionSpec.duration(context);
            final reduceContext = context;
            final route = ContainerRoute<void>(
              context: reduceContext,
              builder: (_) => const SizedBox(),
            );
            expect(route.transitionDuration, MotionSpec.forward);
            expect(route.reverseTransitionDuration, MotionSpec.forward);
            expect(route.reverseTransitionDuration, route.transitionDuration);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(normal, MotionSpec.forward);
    late Duration reduced;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (context) {
              reduced = MotionSpec.duration(context);
              final route = ContainerRoute<void>(
                context: context,
                builder: (_) => const SizedBox(),
              );
              expect(route.transitionDuration, MotionSpec.reduced);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(reduced, MotionSpec.reduced);
  });

  testWidgets('PressableScale：按下缩到 0.97，松手回弹到 1', (tester) async {
    await pumpApp(
      tester,
      client: MockClient((req) async => http.Response('{"cars": []}', 200)),
      home: Scaffold(
        body: ListView(children: [CarListCard(car: testCar())]),
      ),
    );

    final pressable = find.byType(PressableScale).first;
    final scaleFinder = find.descendant(
      of: pressable,
      matching: find.byType(AnimatedScale),
    );
    expect(tester.widget<AnimatedScale>(scaleFinder).scale, 1.0);

    // 按下：缩到 0.97
    final gesture = await tester.startGesture(tester.getCenter(pressable));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<AnimatedScale>(scaleFinder).scale, 0.97);

    // 松手：回弹到 1
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scaleFinder).scale, 1.0);
  });

  testWidgets('日历：左右滑动切月（横向滑动过渡），月份标题随之变化', (tester) async {
    await pumpApp(
      tester,
      client: MockClient((req) async {
        return http.Response(
          snapshot,
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      home: const HomeScreen(),
    );

    expect(find.text('2026年10月'), findsOneWidget);

    // 左滑 → 下月
    await tester.fling(
      find.byType(LaunchCalendarCard),
      const Offset(-300, 0),
      800,
    );
    await tester.pumpAndSettle();
    expect(find.text('2026年11月'), findsOneWidget);

    // 右滑 → 回上月
    await tester.fling(
      find.byType(LaunchCalendarCard),
      const Offset(300, 0),
      800,
    );
    await tester.pumpAndSettle();
    expect(find.text('2026年10月'), findsOneWidget);
  });

  testWidgets('日历：选中日期圆圈弹跳（1→1.15→1）', (tester) async {
    await pumpApp(
      tester,
      client: MockClient((req) async {
        return http.Response(
          snapshot,
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      home: const HomeScreen(),
    );

    // 点无事件日期避免进入当天列表，选中变化触发弹跳。
    await tester.tap(find.text('1'));
    await tester.pump(); // 重建：didUpdateWidget 启动弹跳 ticker
    await tester.pump(const Duration(milliseconds: 170));
    final scaleFinder = find
        .ancestor(of: find.text('1'), matching: find.byType(ScaleTransition))
        .first;
    expect(
      tester.widget<ScaleTransition>(scaleFinder).scale.value,
      greaterThan(1.1),
      reason: '弹跳峰值应明显大于 1（约 1.15）',
    );

    // 动画结束回到 1
    await tester.pumpAndSettle();
    expect(tester.widget<ScaleTransition>(scaleFinder).scale.value, 1.0);
  });

  testWidgets('下拉刷新完成后调用 HapticFeedback.lightImpact', (tester) async {
    final haptics = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        haptics.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await pumpApp(
      tester,
      client: MockClient((req) async {
        return http.Response(
          snapshot,
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      home: const HomeScreen(),
    );

    // 下拉超过触发阈值 → 触发 CupertinoSliverRefreshControl（与用户手势一致）
    await tester.fling(
      find.byType(CustomScrollView).first,
      const Offset(0, 400),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // 指示器动画
    await tester.pumpAndSettle();

    expect(
      haptics.any(
        (c) =>
            c.method == 'HapticFeedback.vibrate' &&
            c.arguments == 'HapticFeedbackType.lightImpact',
      ),
      isTrue,
      reason: '刷新完成后应有一次轻震动',
    );
  });
}
