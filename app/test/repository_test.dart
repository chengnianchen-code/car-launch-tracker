// 仓库回退链（远程 → 缓存 → 快照）与手动修改合并测试。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:car_launch_tracker/app_clock.dart';
import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/models/stage.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';

Future<String> snapshotJson() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  return rootBundle.loadString('assets/snapshot/cars.json');
}

/// 把快照 JSON 改一下（改掉某车车名），用于验证手动覆盖不被刷新覆盖。
String tweakedJson(String original, {required String carId, String? newName}) {
  final data = jsonDecode(original) as Map<String, dynamic>;
  for (final c in (data['cars'] as List)) {
    final m = c as Map<String, dynamic>;
    if (m['id'] == carId) {
      if (newName != null) m['name'] = newName;
      m['generated_at'] = '2099-01-01T00:00:00+08:00';
    }
  }
  data['generated_at'] = '2099-01-01T00:00:00+08:00';
  return jsonEncode(data);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late String snapshot;
  late String firstCarId;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    snapshot = await snapshotJson();
    final data = CarsData.parse(snapshot);
    firstCarId = data.cars.first.id;
    AppClock.now = () => DateTime(2026, 10, 30);
  });

  tearDown(() {
    AppClock.now = DateTime.now;
  });

  Future<(Directory, SettingsStore)> setup(
      {Map<String, Object> prefs = const {}}) async {
    SharedPreferences.setMockInitialValues(prefs);
    final dir = Directory.systemTemp.createTempSync('car_repo_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    return (dir, SettingsStore());
  }

  CarRepository repo({
    required Directory cacheDir,
    required SettingsStore settings,
    required http.Client client,
  }) {
    return CarRepository(
      settings: settings,
      client: client,
      cacheDirProvider: () async => cacheDir,
    );
  }

  test('远程成功：解析数据并写入缓存，来源=远程', () async {
    final (dir, settings) = await setup();
    final client = MockClient((req) async {
      expect(req.url.toString(), SettingsStore.defaultDataUrl);
      return http.Response(snapshot, 200,
          headers: {'content-type': 'application/json'});
    });
    final result = await repo(
            cacheDir: dir, settings: settings, client: client)
        .load();
    expect(result.source, DataSource.remote);
    expect(result.error, isNull);
    expect(result.cars.length, greaterThan(200));
    expect(File('${dir.path}/cars.json').existsSync(), isTrue);
  });

  test('远程失败 → 上次缓存', () async {
    final (dir, settings) = await setup();
    // 第一次远程成功，写入缓存
    await repo(
      cacheDir: dir,
      settings: settings,
      client: MockClient(
          (req) async => http.Response(snapshot, 200,
              headers: {'content-type': 'application/json; charset=utf-8'})),
    ).load();
    // 第二次远程失败 → 用缓存
    final failing = MockClient((req) async => throw Exception('网络不可用'));
    final result = await repo(
            cacheDir: dir, settings: settings, client: failing)
        .load();
    expect(result.source, DataSource.cache);
    expect(result.error, isNotNull);
    expect(result.cars.length, greaterThan(200));
  });

  test('远程返回损坏数据 → 用缓存', () async {
    final (dir, settings) = await setup();
    await repo(
      cacheDir: dir,
      settings: settings,
      client: MockClient(
          (req) async => http.Response(snapshot, 200,
              headers: {'content-type': 'application/json; charset=utf-8'})),
    ).load();
    final result = await repo(
      cacheDir: dir,
      settings: settings,
      client: MockClient(
          (req) async => http.Response('not-json{', 200)),
    ).load();
    expect(result.source, DataSource.cache);
  });

  test('远程失败且无缓存 → 内置快照', () async {
    final (dir, settings) = await setup();
    final failing = MockClient((req) async => throw Exception('网络不可用'));
    final result = await repo(
            cacheDir: dir, settings: settings, client: failing)
        .load();
    expect(result.source, DataSource.snapshot);
    expect(result.cars.length, greaterThan(200));
    expect(result.error, isNotNull);
  });

  test('数据地址可在设置页修改', () async {
    final (dir, settings) = await setup();
    await settings.setDataUrl('http://10.0.0.8:9999/cars.json');
    final client = MockClient((req) async {
      expect(req.url.toString(), 'http://10.0.0.8:9999/cars.json');
      return http.Response(snapshot, 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final result = await repo(
            cacheDir: dir, settings: settings, client: client)
        .load();
    expect(result.source, DataSource.remote);
  });

  group('手动修改合并', () {
    test('字段级覆盖：刷新后手动改过的字段不被覆盖，来源标"手动"', () async {
      final (dir, settings) = await setup();
      // 用户手动改了车名
      await settings.saveManual(ManualData(
        fieldOverrides: {
          firstCarId: {'name': '手动改的车名'},
        },
      ));
      // 刷新拿到的新数据里车名变了（远程抓取更新）
      final client = MockClient((req) async => http.Response(
          tweakedJson(snapshot, carId: firstCarId, newName: '远程新车名'),
          200));
      final result = await repo(
              cacheDir: dir, settings: settings, client: client)
          .load();
      final car = result.cars.firstWhere((c) => c.id == firstCarId);
      expect(car.name, '手动改的车名'); // 不被覆盖
      expect(car.fieldSources['name']?.source, 'manual');
    });

    test('时间线覆盖：节点不被覆盖，stage/next_event 按规则重算', () async {
      final (dir, settings) = await setup();
      // 手动把时间线改成：未来 2027-01-01 上市（未确认）
      await settings.saveManual(ManualData(
        fieldOverrides: {
          firstCarId: {
            'timeline': [
              {
                'type': 'listed',
                'date': '2027-01-01',
                'date_text': '2027年1月 · 将于1月1日上市',
                'confirmed': false,
                'source': 'manual',
                'fetched_at': '2026-10-30T12:00:00+08:00',
                'note': '手动记录',
              },
            ],
          },
        },
      ));
      final client = MockClient(
          (req) async => http.Response(snapshot, 200,
              headers: {'content-type': 'application/json; charset=utf-8'}));
      final result = await repo(
              cacheDir: dir, settings: settings, client: client)
          .load();
      final car = result.cars.firstWhere((c) => c.id == firstCarId);
      expect(car.timeline, hasLength(1));
      expect(car.timeline.single.type, 'listed');
      expect(car.timeline.single.source, 'manual');
      expect(car.fieldSources['timeline']?.source, 'manual');
      // 全部未发生 + 未来上市 → 预热中
      expect(car.stage, 'teaser');
      expect(car.nextEvent?.type, 'listed');
      expect(car.nextEvent?.date, DateTime(2027, 1, 1));
    });

    test('亮点覆盖：手动亮点替换抓取亮点', () async {
      final (dir, settings) = await setup();
      await settings.saveManual(ManualData(
        fieldOverrides: {
          firstCarId: {
            'highlights': [
              {
                'title': '手动亮点',
                'detail': '手动详情',
                'source': 'manual',
                'fetched_at': '2026-10-30T12:00:00+08:00',
              },
            ],
          },
        },
      ));
      final client = MockClient(
          (req) async => http.Response(snapshot, 200,
              headers: {'content-type': 'application/json; charset=utf-8'}));
      final result = await repo(
              cacheDir: dir, settings: settings, client: client)
          .load();
      final car = result.cars.firstWhere((c) => c.id == firstCarId);
      expect(car.highlights, hasLength(1));
      expect(car.highlights.single.title, '手动亮点');
    });

    test('手动新增车：刷新后保留，stage 按时间线计算', () async {
      final (dir, settings) = await setup();
      final manualCar = {
        'id': 'manual-1234567890',
        'brand': '测试',
        'model': '测试车',
        'name': '测试 测试车',
        'image_url': null,
        'images': <String>[],
        'local_image': null,
        'stage': null,
        'next_event': null,
        'highlights': <Object>[],
        'specs': null,
        'timeline': [
          {
            'type': 'presale',
            'date': '2026-12-01',
            'date_text': '2026年12月 · 预售',
            'confirmed': true,
            'source': 'manual',
            'fetched_at': '2026-10-30T12:00:00+08:00',
            'note': null,
          },
        ],
        'field_sources': <String, Object>{},
        'series_url': null,
      };
      await settings.saveManual(ManualData(manualCars: {'manual-1234567890': manualCar}));

      Future<void> check(CarRepository r) async {
        final result = await r.load();
        final manual = result.cars
            .where((c) => c.id == 'manual-1234567890')
            .toList();
        expect(manual, hasLength(1));
        // 未来预售 → 发布会（PRE_STAGE）
        expect(manual.single.stage, 'launch_event');
        expect(manual.single.nextEvent?.type, 'presale');
      }

      // 第一次加载（远程成功）
      await check(repo(
        cacheDir: dir,
        settings: settings,
        client: MockClient(
            (req) async => http.Response(snapshot, 200,
              headers: {'content-type': 'application/json; charset=utf-8'})),
      ));
      // 第二次加载（远程失败走快照）——手动车仍在
      await check(repo(
        cacheDir: dir,
        settings: settings,
        client: MockClient((req) async => throw Exception('网络不可用')),
      ));
    });

    test('保存编辑：已有车写字段覆盖，新车写手动车记录', () async {
      final (dir, settings) = await setup();
      final r = repo(
        cacheDir: dir,
        settings: settings,
        client: MockClient((req) async => throw Exception('off')),
      );
      await r.saveManualEdits(
        carId: firstCarId,
        changes: {'name': '编辑后的名字'},
      );
      await r.saveManualEdits(
        carId: null,
        changes: buildEditChanges(
          name: '全新手动车',
          brand: '测试品牌',
          highlights: [
            manualHighlightJson(title: '卖点', detail: '详情'),
          ],
          timeline: [
            manualEventJson(
                type: LaunchStages.listed,
                date: DateTime(2027, 3, 1)),
          ],
        ),
      );
      final manual = await settings.loadManual();
      expect(manual.fieldOverrides[firstCarId]?['name'], '编辑后的名字');
      expect(manual.manualCars, hasLength(1));
      final newCar = manual.manualCars.values.single;
      expect(newCar['name'], '全新手动车');
      expect(newCar['id'], startsWith('manual-'));
      expect((newCar['timeline'] as List).single['source'], 'manual');

      // 加载后能取到手动新车
      final result = await r.load();
      final ids = result.cars.map((c) => c.id).toSet();
      expect(ids.contains(newCar['id']), isTrue);
      final found = result.cars.firstWhere((c) => c.id == newCar['id']);
      expect(found.name, '全新手动车');
      expect(found.highlights.single.title, '卖点');
    });

    test('普通车也按"今天"从时间线重算 next_event（JSON 值是抓取时的旧值）', () async {
      final (dir, settings) = await setup();
      AppClock.now = () => DateTime(2026, 10, 12);
      final data = CarsData.parse(snapshot);
      // 找一台 JSON next_event 为空、但按 10-12 算时间线有未来节点的车
      final target = data.cars
          .where((c) =>
              c.nextEvent == null &&
              computeNextEvent(c.timeline, AppClock.now()) != null)
          .toList();
      if (target.isEmpty) return; // 快照数据变化后可能没有这种车
      final client = MockClient((req) async => http.Response(snapshot, 200,
          headers: {'content-type': 'application/json; charset=utf-8'}));
      final result = await repo(
              cacheDir: dir, settings: settings, client: client)
          .load();
      final car = result.cars.firstWhere((c) => c.id == target.first.id);
      expect(car.nextEvent, isNotNull);
      expect(car.nextEvent!.date, isNotNull);
      expect(car.nextEvent!.date, computeNextEvent(car.timeline, AppClock.now())!.date);
    });

    test('载入时不破坏原始字段（未覆盖字段保持抓取值）', () async {
      final (dir, settings) = await setup();
      await settings.saveManual(ManualData(
        fieldOverrides: {
          firstCarId: {'name': '只有车名被改'},
        },
      ));
      final client = MockClient(
          (req) async => http.Response(snapshot, 200,
              headers: {'content-type': 'application/json; charset=utf-8'}));
      final result = await repo(
              cacheDir: dir, settings: settings, client: client)
          .load();
      final car = result.cars.firstWhere((c) => c.id == firstCarId);
      expect(car.name, '只有车名被改');
      expect(car.brand, isNotNull);
      expect(car.timeline, isNotEmpty);
      expect(car.stage, isNotNull);
      expect(car.fieldSources['name']?.source, 'manual');
      expect(car.fieldSources['brand']?.source, isNot('manual'));
    });
  });
}
