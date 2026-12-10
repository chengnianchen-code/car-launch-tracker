// 分类列表页测试：展开卡片（图+名+能源徽标+参数精简行）、参数待公布、
// 待发布发布会三类事件行、"发布会时间待公布"、工信部批次列表页
// （10 批降序 + 截断小字）与批次车辆列表、搜索、导航。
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
import 'package:car_launch_tracker/models/categories.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/ui/category_screen.dart';
import 'package:car_launch_tracker/ui/detail_screen.dart';
import 'package:car_launch_tracker/ui/miit_batch_screen.dart';
import 'package:car_launch_tracker/ui/widgets/car_list_card.dart';
import 'package:car_launch_tracker/ui/widgets/car_image.dart';
import 'package:car_launch_tracker/ui/widgets/miit_car_card.dart';
import 'package:car_launch_tracker/ui/widgets/tags.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String snapshot;

  setUpAll(() async {
    snapshot = await snapshotJson();
  });

  Future<CarRepository> pumpCategory(
    WidgetTester tester, {
    required String categoryId,
  }) async {
    SharedPreferences.setMockInitialValues({});
    AppClock.now = () => DateTime(2026, 10, 16);
    tester.view.physicalSize = const Size(1081, 2402);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    addTearDown(() => AppClock.now = DateTime.now);
    final dir = Directory.systemTemp.createTempSync('car_cat_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore();
    final repository = CarRepository(
      snapshotLoader: () async => snapshot,
      settings: settings,
      client: MockClient(
        (req) async => http.Response(
          snapshot,
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
      cacheDirProvider: () async => dir,
    );
    // 预热：先走一次远程把数据写进缓存（CategoryScreen 用缓存重载，不依赖
    // rootBundle 快照的真实异步 IO）。
    await repository.load();
    await tester.pumpWidget(
      CarLaunchApp(
        repository: repository,
        settings: settings,
        imageProviderFactory: (url) => MemoryImage(kTinyPng),
        home: CategoryScreen(category: categoryById(categoryId)!),
      ),
    );
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('待发布列表：展开卡片显示 车名+能源徽标+参数精简行+发布会三类事件', (tester) async {
    await pumpCategory(tester, categoryId: 'pending');

    expect(find.textContaining('待发布 · '), findsOneWidget);
    // 完全展开的卡片（不是层叠）：第一张卡有图 + 车名 + 徽标
    expect(find.byType(CarListCard), findsWidgets);
    final first = tester.widget<CarListCard>(find.byType(CarListCard).first);
    final name = first.car.name;
    expect(find.text(name), findsWidgets);
    expect(find.byType(EnergyBadge), findsWidgets);
    // 参数精简行：尺寸 × 轴距（只含有值参数，无"—"）
    expect(find.textContaining('轴距'), findsWidgets);
    // 发布会三类事件行（待发布卡片核心信息）
    expect(find.textContaining('上市发布会'), findsWidgets);
  });

  testWidgets('待发布列表只展示有明确未来日期的车辆', (tester) async {
    await pumpCategory(tester, categoryId: 'pending');
    expect(find.byType(CarListCard), findsWidgets);
    for (final card in tester.widgetList<CarListCard>(
      find.byType(CarListCard),
    )) {
      expect(categoryOf(card.car, AppClock.now())?.id, 'pending');
    }
  });

  testWidgets('待发布卡片：点发布会事件行用外部浏览器打开 source_url', (tester) async {
    final car = Car(
      id: 'ev',
      brand: '测试',
      model: 'EV',
      name: '测试 EV',
      stage: 'teaser',
      timeline: [
        TimelineEvent(
          type: 'listed',
          date: DateTime(2026, 11, 3),
          confirmed: true,
          source: 'autohome',
          eventKind: 'launch_event_conf',
          title: '测试车将于11月3日上市',
          sourceUrl: 'https://example.com/news/1.html',
        ),
      ],
    );
    SharedPreferences.setMockInitialValues({});
    AppClock.now = () => DateTime(2026, 10, 16);
    addTearDown(() => AppClock.now = DateTime.now);
    final dir = Directory.systemTemp.createTempSync('car_cat_tap_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore();
    final repository = CarRepository(
      snapshotLoader: () async => snapshot,
      settings: settings,
      client: MockClient((req) async => http.Response('{"cars": []}', 200)),
      cacheDirProvider: () async => dir,
    );
    final launched = <Uri>[];
    await tester.pumpWidget(
      CarLaunchApp(
        repository: repository,
        settings: settings,
        imageProviderFactory: (url) => MemoryImage(kTinyPng),
        urlLauncher: (uri) async {
          launched.add(uri);
          return true;
        },
        home: Scaffold(body: CarListCard(car: car)),
      ),
    );
    await tester.pumpAndSettle();
    // 事件行：类型 + 日期（11月3日）+ 新闻标题
    expect(find.text('上市发布会 · 11月3日'), findsOneWidget);
    expect(find.text('测试车将于11月3日上市'), findsOneWidget);
    await tester.tap(find.textContaining('测试车将于11月3日上市'));
    await tester.pumpAndSettle();
    expect(launched, [Uri.parse('https://example.com/news/1.html')]);
  });

  testWidgets('已上市列表：按上市日期降序', (tester) async {
    final repository = await pumpCategory(tester, categoryId: 'listed');
    // 期望排序：用仓库载入的车（stage/nextEvent 已按"今天"重算）
    final loaded = await repository.load(refreshFromRemote: false);
    final listed = sortForCategory(
      loaded.cars.where((c) => categoryOf(c)?.id == 'listed').toList(),
      categoryById('listed')!,
    );
    // 第一张卡片是排序后第一辆
    final firstCard = tester.widget<CarListCard>(
      find.byType(CarListCard).first,
    );
    expect(firstCard.car.id, listed.first.id);
  });

  testWidgets('工信部分类：先显示批次列表页（最近 5 批降序）', (tester) async {
    await pumpCategory(tester, categoryId: 'miit');
    // 批次列表：标题 + 大圆角行"第411批 · 2026-10-16 · 32 款"
    expect(find.text('工信部 · 5批'), findsOneWidget);
    expect(find.textContaining('第411批 · '), findsOneWidget);
    expect(find.textContaining('第407批 · '), findsOneWidget);
    // 批次降序：411 在 403 上面
    final y411 = tester.getTopLeft(find.textContaining('第411批 · ')).dy;
    final y407 = tester.getTopLeft(find.textContaining('第407批 · ')).dy;
    expect(y411, lessThan(y407));
    // 2026-10-31 起抓取不再截断每批 40 款：快照里没有 truncated 批次，就不该出现截断小字
    expect(find.text('仅显示前 40 款乘用车'), findsNothing);
    // 批次列表页不直接展示车辆卡片
    expect(find.byType(CarListCard), findsNothing);
  });

  testWidgets('工信部：点批次进入该批车辆列表（占位图+名称+型号+企业+能源标识）', (tester) async {
    await pumpCategory(tester, categoryId: 'miit');
    await tester.tap(find.textContaining('第411批 · '));
    await tester.pumpAndSettle();
    expect(find.byType(MiitBatchScreen), findsOneWidget);
    expect(find.textContaining('第411批 · '), findsOneWidget); // 列表页标题
    expect(find.byType(MiitCarCard), findsWidgets);
    // 白底图位：有官方照片显示照片，无图时显示占位图。
    expect(find.byType(CarImage), findsWidgets);
    // 名称（品牌+产品名称）/型号/生产企业/能源标识
    final firstCard = tester.widget<MiitCarCard>(
      find.byType(MiitCarCard).first,
    );
    expect(
      MiitCarCard.displayName(firstCard.car),
      firstCard.car.miit!.displayName(firstCard.car),
    );
    expect(find.textContaining('型号 '), findsWidgets);
    expect(find.byType(EnergyBadge), findsWidgets);
    // 无值的目录参数行不显示，有值时按升序范围展示。
    final curbWeight = firstCard.car.params['curb_weight_kg']?.value;
    if (curbWeight == null) {
      expect(find.textContaining('整备质量'), findsNothing);
    } else {
      expect(find.textContaining('整备质量'), findsOneWidget);
    }
    // 点卡片进入工信部详情页（公告信息）
    await tester.tap(find.byType(MiitCarCard).first);
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsOneWidget);
    expect(find.text('公告信息'), findsOneWidget);
  });

  testWidgets('参数全缺显示"参数待公布"（不再出现"—"）', (tester) async {
    await pumpCategory(tester, categoryId: 'pending');
    // 银河星耀6（无 params）在待发布分类里：数据级断言 + 界面滚动到它
    final data = CarsData.parse(snapshot);
    final noParams = data.cars.firstWhere((c) => c.id == '银河-星耀6');
    expect(noParams.params, isEmpty);
    expect(paramsSummary(noParams), '参数待公布');
    await tester.dragUntilVisible(
      find.text('参数待公布'),
      find.byType(ListView),
      const Offset(0, -300),
    );
    expect(find.text('参数待公布'), findsWidgets);
  });

  testWidgets('搜索框过滤车辆', (tester) async {
    await pumpCategory(tester, categoryId: 'listed');
    final before = tester
        .widgetList<CarListCard>(find.byType(CarListCard))
        .length;

    await tester.enterText(find.byType(TextField), '锐界');
    await tester.pumpAndSettle();
    final after = tester
        .widgetList<CarListCard>(find.byType(CarListCard))
        .length;
    expect(after, lessThan(before));
    expect(after, greaterThan(0));
    expect(find.textContaining('锐界'), findsWidgets);
  });

  testWidgets('点卡片进入详情页', (tester) async {
    await pumpCategory(tester, categoryId: 'pending');
    await tester.tap(find.byType(CarListCard).first);
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsOneWidget);
    expect(find.text('车辆基本参数'), findsOneWidget);
  });
}
