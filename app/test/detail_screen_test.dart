// 详情页测试：车辆基本参数展示规则（新能源/燃油/未知）、缺值"—"、
// 参数来源弹层、宣发节奏时间线、编辑按钮。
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
import 'package:car_launch_tracker/ui/edit_screen.dart';
import 'package:car_launch_tracker/ui/widgets/tags.dart';

final Uint8List kTinyPng = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x62, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

CarParam p(Object? v, {String? sub}) => CarParam(
    value: v, source: 'autohome_params',
    fetchedAt: '2026-10-31T00:40:00+08:00',
    sourceUrl: 'https://www.autohome.com.cn/config/series/1.html',
    subType: sub);

Car makeCar(String id, Map<String, CarParam> params, {String? stage}) {
  return Car(
    id: id,
    brand: '测试',
    model: id,
    name: id,
    imageUrl: null,
    stage: stage ?? 'listed',
    params: params,
    timeline: [
      TimelineEvent(
          type: 'listed',
          date: DateTime(2026, 10, 16),
          confirmed: true,
          source: 'autohome'),
      TimelineEvent(
          type: 'presale',
          dateText: '将于11月预售',
          confirmed: false,
          source: 'autohome'),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpDetail(WidgetTester tester, Car car) async {
    SharedPreferences.setMockInitialValues({});
    AppClock.now = () => DateTime(2026, 10, 16);
    tester.view.physicalSize = const Size(1081, 2402);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    addTearDown(() => AppClock.now = DateTime.now);
    final dir = Directory.systemTemp.createTempSync('car_detail_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore();
    final repository = CarRepository(
      settings: settings,
      client: MockClient((req) async => http.Response('{"cars": []}', 200,
          headers: {'content-type': 'application/json; charset=utf-8'})),
      cacheDirProvider: () async => dir,
    );
    await tester.pumpWidget(CarLaunchApp(
      repository: repository,
      settings: settings,
      imageProviderFactory: (url) => MemoryImage(kTinyPng),
      home: DetailScreen(car: car),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('新能源车：显示电池/电机，不显示排量/发动机行', (tester) async {
    final car = makeCar('nev', {
      'energy_type': p('nev', sub: 'bev'),
      'energy_detail': p('纯电动'),
      'length_mm': p(4780), 'width_mm': p(1895), 'height_mm': p(1460),
      'wheelbase_mm': p(2850),
      'battery_kwh': p(77.0), 'motor_kw': p(200),
      'price_text': p('22.98万'), 'range_km': p(640),
    });
    await pumpDetail(tester, car);
    expect(find.text('车辆基本参数'), findsOneWidget);
    expect(find.text('电池容量'), findsOneWidget);
    expect(find.text('电机功率'), findsOneWidget);
    expect(find.text('发动机排量'), findsNothing);
    expect(find.text('发动机功率'), findsNothing);
    expect(find.text('4780×1895×1460 mm'), findsOneWidget);
    expect(find.text('77.0 kWh'), findsOneWidget);
    expect(find.text('能源类型'), findsOneWidget);
    expect(find.text('纯电动'), findsOneWidget);
    expect(find.text('640 km'), findsOneWidget);
    // 能源徽标：新能源 + 细分小字
    final badge = tester.widget<EnergyBadge>(find.byType(EnergyBadge));
    expect(badge.energyType, 'nev');
  });

  testWidgets('燃油车：显示排量/发动机，不显示电池/电机行', (tester) async {
    final car = makeCar('ice', {
      'energy_type': p('ice'),
      'energy_detail': p('汽油'),
      'length_mm': p(5011), 'width_mm': p(1961), 'height_mm': p(1773),
      'wheelbase_mm': p(2950),
      'displacement_l': p(2.0), 'engine_kw': p(185),
    });
    await pumpDetail(tester, car);
    expect(find.text('发动机排量'), findsOneWidget);
    expect(find.text('发动机功率'), findsOneWidget);
    expect(find.text('2.0 L'), findsOneWidget);
    expect(find.text('电池容量'), findsNothing);
    expect(find.text('电机功率'), findsNothing);
    final badge = tester.widget<EnergyBadge>(find.byType(EnergyBadge));
    expect(badge.energyType, 'ice');
  });

  testWidgets('能源未知：电池/电机/排量/功率四项都显示，缺值"—"', (tester) async {
    final car = makeCar('unknown', {
      'length_mm': p(4780), 'width_mm': p(1895), 'height_mm': p(1460),
      'wheelbase_mm': p(2850),
    });
    await pumpDetail(tester, car);
    expect(find.text('电池容量'), findsOneWidget);
    expect(find.text('电机功率'), findsOneWidget);
    expect(find.text('发动机排量'), findsOneWidget);
    expect(find.text('发动机功率'), findsOneWidget);
    expect(find.text('—'), findsWidgets); // 缺值显示 —
    // 能源未知 → 徽标不显示（无"新能源"/"燃油"标签）
    expect(find.text('新能源'), findsNothing);
    expect(find.text('燃油'), findsNothing);
  });

  testWidgets('插混车：电池/电机/排量/功率四项都显示', (tester) async {
    final car = makeCar('phev', {
      'energy_type': p('nev', sub: 'phev'),
      'energy_detail': p('插电式混合动力'),
      'battery_kwh': p(25.3), 'motor_kw': p(175),
      'displacement_l': p(1.5), 'engine_kw': p(74),
    });
    await pumpDetail(tester, car);
    expect(find.text('电池容量'), findsOneWidget);
    expect(find.text('电机功率'), findsOneWidget);
    expect(find.text('发动机排量'), findsOneWidget);
    expect(find.text('发动机功率'), findsOneWidget);
  });

  testWidgets('点参数行 ⓘ 弹出来源与抓取时间', (tester) async {
    final car = makeCar('nev', {
      'energy_type': p('nev', sub: 'bev'),
      'length_mm': p(4780), 'width_mm': p(1895), 'height_mm': p(1460),
      'wheelbase_mm': p(2850),
      'battery_kwh': p(77.0), 'motor_kw': p(200),
    });
    await pumpDetail(tester, car);
    // 长按"轴距"行
    await tester.longPress(find.text('轴距'));
    await tester.pumpAndSettle();
    expect(find.text('来源'), findsOneWidget);
    expect(find.text('抓取时间'), findsOneWidget);
    // autohome_params 显示为"汽车之家参数配置"
    expect(find.text('汽车之家参数配置'), findsOneWidget);
    expect(find.textContaining('2026-10-31'), findsOneWidget);
  });

  testWidgets('宣发节奏时间线保留：已发生/未发生/待确认', (tester) async {
    final car = makeCar('nev', {});
    await pumpDetail(tester, car);
    expect(find.text('宣发节奏'), findsOneWidget);
    expect(find.text('已发生'), findsWidgets);
    expect(find.text('未发生'), findsWidgets);
    expect(find.text('待确认'), findsOneWidget);
  });

  testWidgets('右上角编辑按钮打开编辑页', (tester) async {
    final car = makeCar('nev', {});
    await pumpDetail(tester, car);
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    expect(find.byType(EditScreen), findsOneWidget);
  });
}
