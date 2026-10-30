// 分类列表页测试：展开卡片（图+名+能源徽标+参数精简行）、缺值"—"、搜索、导航。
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
import 'package:car_launch_tracker/ui/widgets/car_list_card.dart';
import 'package:car_launch_tracker/ui/widgets/tags.dart';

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
      settings: settings,
      client: MockClient((req) async => http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'})),
      cacheDirProvider: () async => dir,
    );
    // 预热：先走一次远程把数据写进缓存（CategoryScreen 用缓存重载，不依赖
    // rootBundle 快照的真实异步 IO）。
    await repository.load();
    await tester.pumpWidget(CarLaunchApp(
      repository: repository,
      settings: settings,
      imageProviderFactory: (url) => MemoryImage(kTinyPng),
      home: CategoryScreen(category: categoryById(categoryId)!),
    ));
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('待发布列表：展开卡片显示 车名+能源徽标+阶段+参数精简行', (tester) async {
    await pumpCategory(tester, categoryId: 'pending');

    expect(find.textContaining('待发布 · '), findsOneWidget);
    // 完全展开的卡片（不是层叠）：第一张卡有图 + 车名 + 徽标
    expect(find.byType(CarListCard), findsWidgets);
    final first = tester.widget<CarListCard>(find.byType(CarListCard).first);
    final name = first.car.name;
    expect(find.text(name), findsWidgets);
    expect(find.byType(EnergyBadge), findsWidgets);
    // 参数精简行：尺寸 × 轴距
    expect(find.textContaining('轴距'), findsWidgets);
    // 下一个节点一行小字
    expect(find.textContaining('下一个节点'), findsWidgets);
  });

  testWidgets('已上市列表：按上市日期降序', (tester) async {
    final repository =
        await pumpCategory(tester, categoryId: 'listed');
    // 期望排序：用仓库载入的车（stage/nextEvent 已按"今天"重算）
    final loaded = await repository.load(refreshFromRemote: false);
    final listed = sortForCategory(
        loaded.cars.where((c) => categoryOf(c)?.id == 'listed').toList(),
        categoryById('listed')!);
    // 第一张卡片是排序后第一辆
    final firstCard =
        tester.widget<CarListCard>(find.byType(CarListCard).first);
    expect(firstCard.car.id, listed.first.id);
  });

  testWidgets('工信部列表：无图车显示占位（暂无图片）', (tester) async {
    await pumpCategory(tester, categoryId: 'miit');
    expect(find.byType(CarListCard), findsWidgets);
    // 工信部条目多无图 → 占位样式（列表懒加载，往下滚直到出现）
    expect(find.textContaining('暂无图片'), findsWidgets);
  });

  testWidgets('参数缺值显示"—"', (tester) async {
    await pumpCategory(tester, categoryId: 'pending');
    // 银河星耀6（无 params）在待发布分类里
    final data = CarsData.parse(snapshot);
    final noParams =
        data.cars.firstWhere((c) => c.id == '银河-星耀6');
    expect(noParams.params, isEmpty);
    final summary = paramsSummary(noParams);
    expect(summary, contains('—'));
  });

  testWidgets('搜索框过滤车辆', (tester) async {
    await pumpCategory(tester, categoryId: 'listed');
    final before = tester.widgetList<CarListCard>(find.byType(CarListCard)).length;

    await tester.enterText(find.byType(TextField), '锐界');
    await tester.pumpAndSettle();
    final after = tester.widgetList<CarListCard>(find.byType(CarListCard)).length;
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
