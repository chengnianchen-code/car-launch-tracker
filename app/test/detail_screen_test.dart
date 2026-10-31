// 详情页测试：已上市（无时间线 + 查看官网按钮/无链接置灰/品牌官网小字）、
// 待发布（时间线保留）、工信部（公告信息分组 + 查看公告原文）、
// 车辆基本参数只显示有值行、参数待公布、参数来源弹层、编辑按钮。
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
import 'package:car_launch_tracker/ui/widgets/miit_car_card.dart';
import 'package:car_launch_tracker/ui/widgets/car_image.dart';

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

CarParam p(Object? v, {String? sub, String? kind}) => CarParam(
  value: v,
  source: 'autohome_params',
  fetchedAt: '2026-10-31T00:40:00+08:00',
  sourceUrl: 'https://www.autohome.com.cn/config/series/1.html',
  subType: sub,
  kind: kind,
);

Car makeCar(
  String id,
  Map<String, CarParam> params, {
  String? stage,
  List<TimelineEvent>? timeline,
}) {
  return Car(
    id: id,
    brand: '测试',
    model: id,
    name: id,
    imageUrl: null,
    stage: stage ?? 'listed',
    params: params,
    timeline:
        timeline ??
        [
          TimelineEvent(
            type: 'listed',
            date: DateTime(2026, 10, 16),
            confirmed: true,
            source: 'autohome',
          ),
          TimelineEvent(
            type: 'presale',
            dateText: '将于11月预售',
            confirmed: false,
            source: 'autohome',
          ),
        ],
  );
}

Car makeMiitCar() {
  return Car(
    id: '红旗-ca6500',
    brand: '红旗',
    model: 'CA6500',
    name: '红旗 CA6500',
    imageUrl: null,
    stage: 'miit',
    miit: MiitInfo(
      batch: 411,
      modelCode: 'CA6500',
      productName: '插电式混合动力多用途乘用车',
      brand: '红旗',
      company: '中国第一汽车集团有限公司',
      photoUrl: null,
    ),
    params: {
      'energy_type': p('hybrid', sub: 'phev'),
      'energy_detail': p('插电式混合动力'),
    },
    timeline: [
      TimelineEvent(
        type: 'miit',
        date: DateTime(2026, 10, 16),
        dateText: '《道路机动车辆生产企业及产品》第411批公告',
        confirmed: true,
        source: 'miit',
        sourceUrl: 'https://www.miit.gov.cn/art_411.html',
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<Uri>> pumpDetail(
    WidgetTester tester,
    Car car, {
    List<MiitBatch> miitBatches = const [],
  }) async {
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
      client: MockClient(
        (req) async => http.Response(
          '{"cars": []}',
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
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
        home: DetailScreen(car: car, miitBatches: miitBatches),
      ),
    );
    await tester.pumpAndSettle();
    return launched;
  }

  testWidgets('三类详情头图都完整显示车辆，不使用 cover 裁切', (tester) async {
    final cars = [
      makeCar('pending-car', {}, stage: 'pending'),
      makeCar('listed-car', {}, stage: 'listed'),
      makeMiitCar(),
    ];
    for (final car in cars) {
      await pumpDetail(tester, car);
      final image = tester.widget<CarImage>(find.byType(CarImage).first);
      expect(image.fit, BoxFit.contain);
      expect(image.forceMiitCover, isFalse);
    }
  });

  group('已上市详情页（无时间线 + 官网按钮）', () {
    testWidgets('纯电车：显示电池/电机，不显示排量/发动机行；无宣发时间线', (tester) async {
      final car = makeCar('nev', {
        'energy_type': p('bev'),
        'energy_detail': p('纯电动'),
        'length_mm': p(4780),
        'width_mm': p(1895),
        'height_mm': p(1460),
        'wheelbase_mm': p(2850),
        'battery_kwh': p(77.0),
        'motor_kw': p(200),
        'price_text': p('22.98万'),
        'range_km': p(640),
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
      // 已上市：没有宣发时间线
      expect(find.text('宣发节奏'), findsNothing);
      // 能源徽标：bev
      final badge = tester.widget<EnergyBadge>(find.byType(EnergyBadge));
      expect(badge.energyType, 'bev');
    });

    testWidgets('燃油车：显示排量/发动机，不显示电池/电机行', (tester) async {
      final car = makeCar('ice', {
        'energy_type': p('ice'),
        'energy_detail': p('汽油'),
        'length_mm': p(5011),
        'width_mm': p(1961),
        'height_mm': p(1773),
        'wheelbase_mm': p(2950),
        'displacement_l': p(2.0),
        'engine_kw': p(185),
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

    testWidgets('插混车：电池/电机/排量/功率四项都有值都显示', (tester) async {
      final car = makeCar('phev', {
        'energy_type': p('hybrid', sub: 'phev'),
        'energy_detail': p('插电式混合动力'),
        'battery_kwh': p(25.3),
        'motor_kw': p(175),
        'displacement_l': p(1.5),
        'engine_kw': p(74),
      });
      await pumpDetail(tester, car);
      expect(find.text('电池容量'), findsOneWidget);
      expect(find.text('电机功率'), findsOneWidget);
      expect(find.text('发动机排量'), findsOneWidget);
      expect(find.text('发动机功率'), findsOneWidget);
    });

    testWidgets('参数全缺：显示"参数待公布"，没有"—"行', (tester) async {
      final car = makeCar('unknown', {});
      await pumpDetail(tester, car);
      expect(find.text('参数待公布'), findsOneWidget);
      expect(find.text('—'), findsNothing);
      // 能源未知 → 徽标"待确认"
      expect(find.text('待确认'), findsOneWidget);
    });

    testWidgets('有官网链接：显示"查看官网"，点击用外部浏览器打开', (tester) async {
      final car = makeCar('with-url', {
        'official_url': p('https://www.bmw.com.cn/5series/', kind: 'model'),
      });
      final launched = await pumpDetail(tester, car);
      expect(find.text('查看官网'), findsOneWidget);
      expect(find.text('车型页暂缺，打开品牌官网'), findsNothing); // kind=model 无小字
      await tester.tap(find.text('查看官网'));
      await tester.pumpAndSettle();
      expect(launched, [Uri.parse('https://www.bmw.com.cn/5series/')]);
    });

    testWidgets('kind=brand：按钮下小字"车型页暂缺，打开品牌官网"', (tester) async {
      final car = makeCar('brand-url', {
        'official_url': p('https://www.ford.com', kind: 'brand'),
      });
      await pumpDetail(tester, car);
      expect(find.text('查看官网'), findsOneWidget);
      expect(find.text('车型页暂缺，打开品牌官网'), findsOneWidget);
    });

    testWidgets('无官网链接：按钮置灰"官网链接待补充"，点击不打开', (tester) async {
      final car = makeCar('no-url', {});
      final launched = await pumpDetail(tester, car);
      expect(find.text('官网链接待补充'), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('官网链接待补充'),
          matching: find.byType(FilledButton),
        ),
      );
      expect(button.onPressed, isNull);
      await tester.tap(find.text('官网链接待补充'));
      await tester.pumpAndSettle();
      expect(launched, isEmpty);
    });

    testWidgets('点参数行 ⓘ 弹出来源与抓取时间', (tester) async {
      final car = makeCar('nev', {
        'energy_type': p('bev'),
        'length_mm': p(4780),
        'width_mm': p(1895),
        'height_mm': p(1460),
        'wheelbase_mm': p(2850),
        'battery_kwh': p(77.0),
        'motor_kw': p(200),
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
  });

  group('待发布详情页（时间线保留）', () {
    testWidgets('宣发节奏时间线保留：已发生/未发生/待确认', (tester) async {
      final car = makeCar(
        'pending',
        {},
        stage: 'teaser',
        timeline: [
          TimelineEvent(
            type: 'official_images',
            date: DateTime(2026, 10, 1),
            confirmed: true,
            source: 'test',
          ),
          TimelineEvent(
            type: 'teaser',
            date: DateTime(2026, 11, 3),
            confirmed: true,
            source: 'test',
          ),
        ],
      );
      await pumpDetail(tester, car);
      expect(find.text('宣发节奏'), findsOneWidget);
      expect(find.text('已发生'), findsWidgets);
      expect(find.text('未发生'), findsWidgets);
      // 能源未知徽标"待确认" + 未确认节点的"待确认"标签
      expect(find.text('待确认'), findsWidgets);
      // 待发布没有官网按钮
      expect(find.text('查看官网'), findsNothing);
    });
  });

  group('工信部详情页（公告信息分组 + 查看公告原文）', () {
    test('工信部卡片名称优先用通用名称首个别名，目录列表值显示范围', () {
      final base = makeMiitCar();
      final car = Car(
        id: base.id,
        brand: base.brand,
        model: base.model,
        name: base.name,
        stage: base.stage,
        miit: MiitInfo(
          batch: 411,
          modelCode: 'CA6500',
          productName: '纯电动多用途乘用车',
          brand: '红旗',
          commonName: '红旗V9X,V9X远山',
        ),
        params: {
          'curb_weight_kg': CarParam(
            value: [2100, 2300],
            source: 'miit_catalog',
          ),
          'battery_kwh': CarParam(value: 100, source: 'miit_catalog'),
          'ev_range_km': CarParam(value: [500, 600], source: 'miit_catalog'),
          'displacement_l': CarParam(value: 2.0, source: 'miit_catalog'),
        },
      );
      expect(MiitCarCard.displayName(car), '红旗 V9X');
      expect(MiitCarCard.paramLines(car), contains(('整备质量', '2100–2300 kg')));
      expect(MiitCarCard.paramLines(car), contains(('电池', '100 kWh')));
      expect(MiitCarCard.paramLines(car), contains(('纯电续航', '500–600 km')));
      expect(MiitCarCard.paramLines(car), contains(('排量', '2 L')));
    });

    testWidgets('目录参数来源显示工信部公告附件说明', (tester) async {
      final base = makeMiitCar();
      final car = Car(
        id: base.id,
        brand: base.brand,
        model: base.model,
        name: base.name,
        stage: base.stage,
        miit: base.miit,
        params: {'battery_kwh': CarParam(value: 100, source: 'miit_catalog')},
      );
      await pumpDetail(tester, car);
      await tester.tap(find.text('电池'));
      await tester.pumpAndSettle();
      expect(find.text('工信部公告附件（车船税/购置税目录）'), findsOneWidget);
    });

    testWidgets('公告信息分组：型号/产品名称/商标/企业/批次/燃料类型 + 查看公告原文', (tester) async {
      final launched = await pumpDetail(tester, makeMiitCar());
      expect(find.text('公告信息'), findsOneWidget);
      expect(find.text('产品型号'), findsOneWidget);
      // 占位图里也显示车型号（car.model），所以 CA6500 不止一处
      expect(find.text('CA6500'), findsWidgets);
      expect(find.text('产品名称'), findsOneWidget);
      expect(find.text('插电式混合动力多用途乘用车'), findsOneWidget);
      expect(find.text('商标'), findsOneWidget);
      expect(find.text('红旗'), findsWidgets); // 占位图里也显示品牌首字
      expect(find.text('生产企业'), findsOneWidget);
      expect(find.text('中国第一汽车集团有限公司'), findsOneWidget);
      expect(find.text('公告批次'), findsOneWidget);
      expect(find.text('第411批'), findsOneWidget);
      expect(find.text('燃料类型'), findsOneWidget);
      // 没有时间线、没有"车辆基本参数"
      expect(find.text('宣发节奏'), findsNothing);
      expect(find.text('车辆基本参数'), findsNothing);
      // 公告原文按钮：用该车 miit 节点的 source_url
      await tester.tap(find.text('查看公告原文'));
      await tester.pumpAndSettle();
      expect(launched, [Uri.parse('https://www.miit.gov.cn/art_411.html')]);
    });

    testWidgets('时间线无 source_url 时回退到 miit_batches 的批次链接', (tester) async {
      final car = makeMiitCar();
      final noUrl = Car(
        id: car.id,
        brand: car.brand,
        model: car.model,
        name: car.name,
        stage: car.stage,
        miit: car.miit,
        params: car.params,
        timeline: [
          TimelineEvent(
            type: 'miit',
            date: DateTime(2026, 10, 16),
            confirmed: true,
            source: 'miit',
          ),
        ],
      );
      final batches = [
        MiitBatch(
          batch: 411,
          publishedAt: DateTime(2026, 10, 16),
          sourceUrl: 'https://www.miit.gov.cn/art_batch411.html',
        ),
      ];
      final launched = await pumpDetail(tester, noUrl, miitBatches: batches);
      await tester.tap(find.text('查看公告原文'));
      await tester.pumpAndSettle();
      expect(launched, [
        Uri.parse('https://www.miit.gov.cn/art_batch411.html'),
      ]);
    });
  });

  testWidgets('右上角编辑按钮打开编辑页', (tester) async {
    final car = makeCar('nev', {});
    await pumpDetail(tester, car);
    await tester.tap(find.byTooltip('编辑'));
    await tester.pumpAndSettle();
    expect(find.byType(EditScreen), findsOneWidget);
  });
}
