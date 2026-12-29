// 仓库回退链（远程 → 缓存 → 快照）与手动修改合并测试。
import 'dart:async';
import 'dart:convert';
import 'package:car_launch_tracker/ui/widgets/data_status.dart';
import 'dart:io';
import 'package:car_launch_tracker/app_version.dart';

import 'package:flutter/services.dart' show rootBundle;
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

/// 把快照 JSON 改一下（改掉某车车名 / 改 params），用于验证手动覆盖不被刷新覆盖。
String tweakedJson(
  String original, {
  required String carId,
  String? newName,
  void Function(Map<String, dynamic> params)? paramsPatch,
}) {
  final data = jsonDecode(original) as Map<String, dynamic>;
  for (final c in (data['cars'] as List)) {
    final m = c as Map<String, dynamic>;
    if (m['id'] == carId) {
      if (newName != null) m['name'] = newName;
      if (paramsPatch != null) {
        final params =
            Map<String, dynamic>.of((m['params'] as Map?)?.cast<String, dynamic>() ?? {});
        paramsPatch(params);
        m['params'] = params;
      }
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
  });

  setUp(() => AppClock.now = () => DateTime(2026, 10, 30));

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

  const stamp = '2026-12-26T01:00:00Z';
  const vehicle = {'id':'1','name':'新车中文名','verification':{'status':'verified'}};
  final valid = {'schema_version':5,'generated_at':stamp,'cars':[vehicle]};
  http.Response jsonResponse(Object doc) => http.Response.bytes(
    utf8.encode(jsonEncode(doc)),200,headers:{'content-type':'application/json'});

  for (final timeout in [true,false]) {
    test('主源${timeout ? "超时" : "HTTP 500"}转 Fastly，无 charset 保留中文与巡检时间', () async {
      final (dir, settings) = await setup();
      final calls = <String>[];
      final store = repo(cacheDir:dir,settings:settings,client:MockClient((req) async {
        calls.add(req.url.toString());
        if(req.url.host == 'cdn.jsdelivr.net'){
          if(timeout) throw TimeoutException('超时');
          return http.Response('',500);
        }
        if(req.url.path.endsWith('status.json')) return jsonResponse({'checked_at':'2026-12-29T01:00:00Z'});
        return jsonResponse(valid);
      }));
      final result = await store.load();
      final backup = SettingsStore.defaultPublicServers[1];
      expect(calls, ['${SettingsStore.defaultDataUrl}/cars.json','$backup/cars.json','$backup/status.json']);
      expect(await settings.lastGood(), backup);
      expect(result.cars.single.name, '新车中文名');
      expect(result.statusAt(DateTime.utc(2026,12,29,2)), '已更新');
      expect(result.error,isNull);
      expect(File('${dir.path}/cars.json.tmp').existsSync(),isFalse);
      expect(await store.checkServerHealth(backup), contains('fastly.jsdelivr.net · 1 辆'));
    });
  }

  test('明确无网不发送请求，缓存损坏改用快照，错误可见', () async {
    final (dir, settings) = await setup();
    File('${dir.path}/cars.json').writeAsStringSync('{');
    var called = false;
    final result = await repo(cacheDir:dir,settings:settings,client:MockClient((_) async {
      called = true;
      return jsonResponse(valid);
    })).load(hasNetwork:false);
    expect(called,isFalse);
    expect(result.source,DataSource.snapshot);
    expect(result.error,contains('当前无网络连接'));
    expect(result.error,contains('缓存不可用'));
  });

  test('全部源失败时逐个记录域名、超时、HTTP 和 JSON 错误', () async {
    final (dir, settings) = await setup();
    final result = await repo(cacheDir:dir,settings:settings,client:MockClient((req) async {
      if(req.url.host.startsWith('cdn.')) throw TimeoutException('timeout');
      if(req.url.host.startsWith('fastly.')) return http.Response('',403);
      return http.Response('<html>',200);
    })).load();
    for (final server in SettingsStore.defaultPublicServers) {
      expect(result.error,contains(Uri.parse(server).host));
    }
    for (final reason in ['超时','HTTP 403','JSON 解析失败']) {
      expect(result.error,contains(reason));
    }
  });

  for (final schema in [null,4,5,6]) {
    test('兼容版本 $schema，未来版本保留提示', () async {
      final (dir, settings) = await setup();
      final data = {
        'schema_version': ?schema,
        'generated_at':stamp,
        'cars':[(schema??4) == 4 ? {'id':'1','name':'旧版车型'} : vehicle],
        'future_field':true,
      };
      final result = await repo(cacheDir:dir, settings:settings, client:MockClient((req) async =>
        jsonResponse(req.url.path.endsWith('cars.json') ? data : {'checked_at':stamp}))).load();
      expect(result.source,DataSource.remote);
      expect(result.schemaVersion,schema);
      expect(result.cars,hasLength(1));
      expect(result.error,schema == 6 ? contains('v6') : isNull);
      expect(jsonDecode(File('${dir.path}/cars.json').readAsStringSync()),data);
    });
  }

  test('非法或不兼容数据不会替换有效缓存', () async {
    final (dir, settings) = await setup();
    final file = File('${dir.path}/cars.json')..writeAsStringSync(snapshot);
    for(final bad in [
      '', '[]', '{}','<html>', jsonEncode({...valid,'generated_at':'2026-02-30T00:00:00Z'}),
      for (final v in [null,3,'5',5.1]) jsonEncode({...valid,'schema_version':v}),
      jsonEncode({...valid,'cars':[]}),
      jsonEncode({...valid,'cars':[{'id':'1','name':'未审核'}]}),
      jsonEncode({...valid,'schema_version':6,'cars':[]}),
      jsonEncode({...valid,'schema_version':6,'cars':[{'id':1}]}),
    ]) {
      final result = await repo(cacheDir:dir,settings:settings,client:MockClient((_) async =>
        http.Response.bytes(utf8.encode(bad),200))).load();
      expect(result.source,DataSource.cache,reason:bad);
      expect(result.error,isNotNull);
      expect(file.readAsStringSync() == snapshot,isTrue);
    }
  });

  test('设置版本与打包配置一致', () {
    expect(File('pubspec.yaml').readAsLinesSync(), contains('version: $appVersionName+$appBuildNumber'));
  });

  for (final year in [2000, 2099]) {
    test('离线对比 $year 年缓存与 APK 快照', () async {
      final (dir, settings) = await setup();
      final payload = jsonDecode(snapshot)..['generated_at'] = '$year-01-01T00:00:00Z';
      File('${dir.path}/cars.json').writeAsStringSync(jsonEncode(payload));
      final result = await repo(cacheDir: dir, settings: settings,
        client: MockClient((_) async => http.Response('',503))).load();
      expect(result.source, year == 2000 ? DataSource.snapshot : DataSource.cache);
      expect(result.generatedAt, year == 2000 ? CarsData.parse(snapshot).generatedAt : payload['generated_at']);
    });
  }

  test('状态请求失败保留有效缓存', () async {
    final (dir, settings) = await setup();
    final file = File('${dir.path}/status.json')..writeAsStringSync('{"miit_pending":{"batch":413}}');
    final result = await repo(cacheDir:dir, settings:settings, client:MockClient((req) async =>
        req.url.path.endsWith('/status.json') ? http.Response('',503) : http.Response.bytes(utf8.encode(snapshot),200))).load();
    expect(result.source,DataSource.remote);
    expect(result.error,contains('HTTP 503'));
    expect(jsonDecode(file.readAsStringSync())['miit_pending']['batch'],413);
  });

  test('远程成功：解析数据并写入缓存，来源=远程', () async {
    final (dir, settings) = await setup();
    final client = MockClient((req) async {
      if (req.url.path.endsWith('status.json')) return jsonResponse({'checked_at':stamp});
      expect(req.url.toString(), '${SettingsStore.defaultDataUrl}/cars.json');
      return http.Response.bytes(utf8.encode(snapshot), 200,
          headers: {'content-type': 'application/json'});
    });
    final result = await repo(
            cacheDir: dir, settings: settings, client: client)
        .load();
    expect(result.source, DataSource.remote, reason: result.error);
    expect(result.error, isNull);
    expect(result.cars.length, greaterThan(200));
    expect(File('${dir.path}/cars.json').existsSync(), isTrue);
    // v4：顶层 miit_batches 透传给界面（工信部批次列表页用）
    expect(result.miitBatches, hasLength(5));
    expect(result.miitBatches.first.batch, CarsData.parse(snapshot).miitBatches.first.batch);
  });

  test('缓存状态只对应相同数据版本', () async {
    final (dir, settings) = await setup();
    final stamp = CarsData.parse(snapshot).generatedAt;
    final status = {'last_update': {'status':'partial','data_generated_at':stamp,'failed_sources':['新出行']}};
    final store = repo(cacheDir:dir,settings:settings,client:MockClient((req) async =>
      http.Response.bytes(utf8.encode(req.url.path.endsWith('status.json')?jsonEncode(status):snapshot),200,
        headers:{'content-type':'application/json; charset=utf-8'})));
    expect((await store.load()).update?.failedSources,['新出行']);
    expect((await store.load(refreshFromRemote:false)).update?.state,'partial');
    File('${dir.path}/status.json').writeAsStringSync('{"last_update":{"status":"failed","data_generated_at":"old"}}');
    expect((await store.load(refreshFromRemote:false)).update,isNull);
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
      if (req.url.path.endsWith('status.json')) return jsonResponse({'checked_at':stamp});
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

    test('亮点覆盖（旧版手动数据兼容）：手动亮点替换抓取亮点', () async {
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

    test('参数手动覆盖：手动值优先不被覆盖；无手动值的字段用服务器新值', () async {
      final (dir, settings) = await setup();
      final data = CarsData.parse(snapshot);
      // 找一台有 battery_kwh 参数的车
      final target = data.cars
          .firstWhere((c) => c.params.containsKey('battery_kwh'));
      // 手动把 length_mm 改成 4780（服务器值是别的数）
      await settings.saveManual(ManualData(
        fieldOverrides: {
          target.id: {
            'params': {
              'length_mm': {
                'value': 4780,
                'source': 'manual',
                'fetched_at': '2026-10-30T12:00:00+08:00',
                'source_url': null,
              },
            },
          },
        },
      ));
      // 服务器数据：length 与 battery 都改成新值
      final v2 = tweakedJson(snapshot,
          carId: target.id,
          paramsPatch: (p) {
            p['length_mm'] = {
              'value': 4999,
              'source': 'autohome_params',
              'fetched_at': '2026-10-31T00:40:00+08:00',
              'source_url': 'u',
            };
            p['battery_kwh'] = {
              'value': 88.8,
              'source': 'autohome_params',
              'fetched_at': '2026-10-31T00:40:00+08:00',
              'source_url': 'u',
            };
          });
      final client = MockClient((req) async => http.Response(v2, 200,
          headers: {'content-type': 'application/json; charset=utf-8'}));
      final result = await repo(
              cacheDir: dir, settings: settings, client: client)
          .load();
      final car = result.cars.firstWhere((c) => c.id == target.id);
      expect(car.lengthMm, 4780); // 手动值优先，不被服务器 4999 覆盖
      expect(car.params['length_mm']?.source, 'manual');
      expect(car.batteryKwh, 88.8); // 无手动值 → 服务器新值生效
      expect(car.params['battery_kwh']?.source, 'autohome_params');
      expect(car.fieldSources['params']?.source, 'manual');
    });

    test('手动清空参数（value=null）：服务器有值也不恢复', () async {
      final (dir, settings) = await setup();
      final data = CarsData.parse(snapshot);
      final target = data.cars
          .firstWhere((c) => c.params.containsKey('range_km'));
      expect(target.rangeKm, isNotNull); // 服务器本有续航
      await settings.saveManual(ManualData(
        fieldOverrides: {
          target.id: {
            'params': {
              'range_km': {
                'value': null,
                'source': 'manual',
                'fetched_at': '2026-10-30T12:00:00+08:00',
                'source_url': null,
              },
            },
          },
        },
      ));
      final client = MockClient(
          (req) async => http.Response(snapshot, 200,
              headers: {'content-type': 'application/json; charset=utf-8'}));
      final result = await repo(
              cacheDir: dir, settings: settings, client: client)
          .load();
      final car = result.cars.firstWhere((c) => c.id == target.id);
      expect(car.rangeKm, isNull); // 手动清空优先
      expect(car.params.containsKey('range_km'), isTrue);
      expect(car.params['range_km']?.value, isNull);
    });

    test('服务器某字段为空（省略）：手动值保留', () async {
      final (dir, settings) = await setup();
      final data = CarsData.parse(snapshot);
      final target = data.cars
          .firstWhere((c) => c.params.containsKey('price_text'));
      await settings.saveManual(ManualData(
        fieldOverrides: {
          target.id: {
            'params': {
              'price_text': {
                'value': '手动价 19.99万',
                'source': 'manual',
                'fetched_at': '2026-10-30T12:00:00+08:00',
                'source_url': null,
              },
            },
          },
        },
      ));
      // 服务器新版数据里 price_text 被去掉（空值不覆盖本地已有值）
      final v2 = tweakedJson(snapshot,
          carId: target.id,
          paramsPatch: (p) => p.remove('price_text'));
      final client = MockClient((req) async => http.Response(v2, 200,
          headers: {'content-type': 'application/json; charset=utf-8'}));
      final result = await repo(
              cacheDir: dir, settings: settings, client: client)
          .load();
      final car = result.cars.firstWhere((c) => c.id == target.id);
      expect(car.priceText, '手动价 19.99万');
    });

    test('旧版 schema（无 params 字段）也能加载', () async {
      final (dir, settings) = await setup();
      final old = jsonDecode(snapshot) as Map<String, dynamic>;
      for (final c in (old['cars'] as List)) {
        (c as Map<String, dynamic>).remove('params');
      }
      final client = MockClient((req) async => http.Response(jsonEncode(old), 200,
          headers: {'content-type': 'application/json; charset=utf-8'}));
      final result = await repo(
              cacheDir: dir, settings: settings, client: client)
          .load();
      expect(result.cars.length, greaterThan(200));
      expect(result.cars.every((c) => c.params.isEmpty), isTrue);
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
          params: {
            'length_mm': {
              'value': 4300,
              'source': 'manual',
              'fetched_at': '2026-10-30T12:00:00+08:00',
              'source_url': null,
            },
            'energy_type': {
              'value': 'bev',
              'source': 'manual',
              'fetched_at': '2026-10-30T12:00:00+08:00',
              'source_url': null,
            },
          },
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
      expect(((newCar['params'] as Map)['length_mm']
          as Map)['value'], 4300);

      // 加载后能取到手动新车（含参数）
      final result = await r.load();
      final ids = result.cars.map((c) => c.id).toSet();
      expect(ids.contains(newCar['id']), isTrue);
      final found = result.cars.firstWhere((c) => c.id == newCar['id']);
      expect(found.name, '全新手动车');
      expect(found.lengthMm, 4300);
      expect(found.energyType, 'bev'); // v4 三分类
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
      final original = CarsData.parse(snapshot).cars.firstWhere(
        (c) => c.verificationStatus == 'verified' && c.brand != null &&
            c.timeline.isNotEmpty && c.stage != null,
      );
      await settings.saveManual(ManualData(
        fieldOverrides: {
          original.id: {'name': '只有车名被改'},
        },
      ));
      final client = MockClient(
          (req) async => http.Response(snapshot, 200,
              headers: {'content-type': 'application/json; charset=utf-8'}));
      final result = await repo(
              cacheDir: dir, settings: settings, client: client)
          .load();
      final car = result.cars.firstWhere((c) => c.id == original.id);
      expect(car.name, '只有车名被改');
      expect(car.brand, original.brand);
      expect(car.timeline, isNotEmpty);
      expect(car.stage, isNotNull);
      expect(car.fieldSources['name']?.source, 'manual');
      expect(car.fieldSources['brand']?.source, isNot('manual'));
    });
  });
}
