import 'package:flutter/foundation.dart' show SynchronousFuture;

import 'dart:io';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../app_clock.dart';
import '../models/car.dart';
import '../models/update_status.dart';
import '../models/stage.dart';
import 'settings_store.dart';

/// 数据来源（用于首页提示）。
enum DataSource { remote, cache, snapshot }

/// 一次加载的结果。
class CarLoadResult {
  CarLoadResult({
    required this.cars,
    required this.source,
    this.generatedAt,
    this.error,
    required this.loadedAt,
    this.miitBatches = const [],
    this.miitPending,
    this.update,
  });

  final UpdateStatus? update;
  final List<Car> cars;
  final DataSource source;

  /// 数据文件的 generated_at（远程/缓存数据有；快照为打包时的值）。
  final String? generatedAt;

  /// 远程拉取失败原因（成功后为 null）。
  final String? error;
  final DateTime loadedAt;

  /// 工信部最近 5 批公告信息（v4）。
  final List<MiitBatch> miitBatches;
  final Map<String, dynamic>? miitPending;
}

/// 车辆数据仓库：远程 → 本地缓存 → APK 内置快照 三级回退，
/// 再合并用户手动修改（字段级覆盖 + 手动新增车）。
class CarRepository {
  CarLoadResult? _lastResult;
  CarLoadResult? get lastResult => _lastResult;

  static bool shouldAutoFetch(List<ConnectivityResult> results) =>
      results.isEmpty || results.contains(ConnectivityResult.wifi);

  static bool shouldShowMiitBanner(Map<String, dynamic>? status) {
    final pending = status?['miit_pending'];
    return pending is Map &&
        pending['batch'] is num &&
        pending['missing'] is num &&
        (pending['missing'] as num) > 0;
  }

  static bool shouldAutoRefreshAfterResume(
    DateTime? lastSuccess,
    DateTime now,
  ) =>
      lastSuccess == null ||
      now.difference(lastSuccess) > const Duration(minutes: 5);

  static String? formatGeneratedAt(String? value) {
    final date = value == null ? null : DateTime.tryParse(value)?.toLocal();
    if (date == null) return null;
    return '${date.month}月${date.day}日 ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  CarRepository({
    required this.settings,
    http.Client? client,
    Future<String> Function()? snapshotLoader,
    Future<Directory> Function()? cacheDirProvider,
  }) : _loadSnapshot = snapshotLoader ?? (() => rootBundle.loadString(_snapshotAsset)),
       _client = client ?? http.Client(),
       _cacheDirProvider = cacheDirProvider ?? getApplicationSupportDirectory;

  final SettingsStore settings;
  final http.Client _client;
  final Future<Directory> Function() _cacheDirProvider;

  static const _snapshotAsset = 'assets/snapshot/cars.json';
  static const _cacheFileName = 'cars.json';

  String? _lastDataUrl;
  DateTime? lastSuccessfulFetch;
  Map<String, dynamic>? _status;
  Map<String, dynamic>? get status => _status;

  /// 数据服务根地址（用于拼 local_image 完整地址）。
  String? get imageBaseUrl => _lastDataUrl;

  static String resolveRelativeUrl(String server, String path) =>
      '${SettingsStore.normalizeServer(server)}/${path.replaceFirst(RegExp(r'^/+'), '')}';

  /// 拉取并合并数据。启动与下拉刷新都走这里（每次都先尝试远程）。
  /// [refreshFromRemote] 为 false 时跳过远程（本地编辑后重载用），
  /// 直接用上次缓存/快照再合并手动修改。
  Future<CarLoadResult> load({bool refreshFromRemote = true}) async {
    final configured = await settings.dataUrl();
    final lastGood = await settings.lastGood();
    final manual = await settings.loadManual();

    String? json;
    var source = DataSource.snapshot;
    String? error;

    // 1. 远程
    if (refreshFromRemote) {
      final servers = SettingsStore.candidateServers(
        lastGood: lastGood,
        configured: configured,
      );
      for (final server in servers) {
        try {
          final resp = await _client
              .get(Uri.parse('$server/cars.json'))
              .timeout(const Duration(seconds: 3));
          if (resp.statusCode == 200 && resp.body.isNotEmpty) {
            CarsData.parse(resp.body); // 校验可用，损坏则走缓存
            error = null;
            json = resp.body;
            source = DataSource.remote;
            _lastDataUrl = server;
            await settings.setLastGood(server);
            lastSuccessfulFetch = DateTime.now();
            await _saveCache(resp.body);
            await _loadStatus(server);
            break;
          } else {
            error = '数据源返回 HTTP ${resp.statusCode}';
          }
        } catch (e) {
          error = e.toString();
        }
      }
      if (json == null) {
        final hosts = servers.map((s) => Uri.tryParse(s)?.host ?? s).join('、');
        error = '未连上 Mac（已尝试 $hosts）：$error';
      }
    }

    late CarsData data;
    if (json != null) {
      data = CarsData.parse(json);
    } else {
      data = CarsData.parse(await _loadSnapshot());
      final snapshotTime = DateTime.tryParse(data.generatedAt ?? '')?.toUtc();
      final cached = await _readCache();
      if (cached != null) {
        try {
          final candidate = CarsData.parse(cached);
          final time = DateTime.tryParse(candidate.generatedAt ?? '')?.toUtc();
          if (time != null &&
              (snapshotTime == null || !time.isBefore(snapshotTime))) {
            data = candidate;
            source = DataSource.cache;
          }
        } catch (_) {
          // 覆盖安装时，损坏的旧缓存也可由内置快照恢复。
        }
      }
    }
    if (source == DataSource.cache) {
      _lastDataUrl = lastGood;
      try {
        _status = jsonDecode(await _readCache('status.json') ?? 'null');
      } catch (_) {
        _status = null;
      }
    } else if (source == DataSource.snapshot) {
      _status = null;
    }
    final update = UpdateStatus.parse(_status?['last_update']);
    if (update != null && update.generatedAt != data.generatedAt) {
      _status = null;
    }
    final cars = _mergeManual(data.cars, manual);
    return _lastResult = CarLoadResult(
      cars: cars
          .where(
            (c) =>
                c.verificationStatus == null ||
                c.verificationStatus == 'verified',
          )
          .toList(),
      source: source,
      generatedAt: data.generatedAt,
      error: error,
      loadedAt: AppClock.now(),
      miitBatches: data.miitBatches,
      update: UpdateStatus.parse(_status?['last_update']),
      miitPending: _status?['miit_pending'] is Map<String, dynamic>
          ? _status!['miit_pending'] as Map<String, dynamic>
          : null,
    );
  }

  Future<void> _loadStatus(String server) async {
    _status = null;
    try {
      final r = await _client
          .get(Uri.parse('$server/status.json'))
          .timeout(const Duration(seconds: 3));
      if (r.statusCode == 200) {
        final body = utf8.decode(r.bodyBytes);
        final status = jsonDecode(body);
        if (status is Map<String, dynamic> &&
            (status.containsKey('last_update') ||
                status.containsKey('miit_pending'))) {
          _status = status;
        }
      }
    } catch (_) {}
    if (_status != null) await _saveCache(jsonEncode(_status), 'status.json');
  }

  Future<String> checkServerHealth(String server) async {
    try {
      final uri = Uri.parse(resolveRelativeUrl(server, 'health'));
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) {
        return '连接失败（HTTP ${response.statusCode}）';
      }
      final health = jsonDecode(utf8.decode(response.bodyBytes));
      if (health['ok'] != true) return '连接失败：服务器健康检查未通过';
      return '连接成功 · ${health['ip']} · 数据更新于 ${formatGeneratedAt(health['generated_at']) ?? "—"}';
    } catch (e) {
      return '连接失败：$e';
    }
  }

  Future<String> triggerRemoteUpdate() async {
    try {
      final server = _lastDataUrl ?? await settings.dataUrl();
      final uri = Uri.parse(resolveRelativeUrl(server, 'update/trigger'));
      final response = await _client
          .post(uri)
          .timeout(const Duration(seconds: 3));
      if (response.statusCode == 202 || response.statusCode == 409) {
        return jsonDecode(utf8.decode(response.bodyBytes))['message'] as String;
      }
      return '触发失败（HTTP ${response.statusCode}）';
    } catch (e) {
      return '通知 Mac 失败：$e';
    }
  }

  Future<File> imageCacheFile(String url) async {
    final dir = await _cacheDir();
    return File('${dir.path}/images/${sha1.convert(utf8.encode(url))}');
  }

  /// 已读到内存的图片字节（同一个 Uint8List 实例 → Image.memory 命中图片缓存，
  /// 转场到详情页时头图同步出现，不会先空一帧再「跳」出来）。
  final Map<String, Uint8List> _bytesCache = {};
  final Map<String, Future<Uint8List?>> _bytesFutures = {};

  Uint8List? cachedImageBytes(String url) => _bytesCache[url];

  Future<Uint8List?> loadImageBytes(String url) {
    final hit = _bytesCache[url];
    if (hit != null) return SynchronousFuture<Uint8List?>(hit);
    return _bytesFutures[url] ??= _loadImageBytes(url).then((b) {
      _bytesFutures.remove(url);
      if (b != null) _bytesCache[url] = b;
      return b;
    });
  }

  Future<Uint8List?> _loadImageBytes(String url) async {
    try {
      final file = await imageCacheFile(url);
      if (file.existsSync()) return file.readAsBytesSync();
      final response = await _client
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(response.bodyBytes);
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  /// 保存手动编辑。新车的 [carId] 为 null，会生成 manual-xxx id。
  Future<void> saveManualEdits({
    String? carId,
    required Map<String, dynamic> changes,
  }) async {
    final manual = await settings.loadManual();
    final nowIso = AppClock.now().toIso8601String();
    if (carId == null) {
      final id = 'manual-${AppClock.now().millisecondsSinceEpoch}';
      manual.manualCars[id] = _buildManualCar(id, changes, nowIso);
    } else if (manual.manualCars.containsKey(carId)) {
      manual.manualCars[carId] = _applyChangesToManualCar(
        manual.manualCars[carId]!,
        changes,
        nowIso,
      );
    } else {
      final overrides = manual.fieldOverrides.putIfAbsent(carId, () => {});
      overrides.addAll(changes);
    }
    await settings.saveManual(manual);
  }

  // ---- 内部 ----

  Future<Directory> _cacheDir() async => _cacheDirProvider();

  Future<void> _saveCache(
    String json, [
    String filename = _cacheFileName,
  ]) async {
    try {
      final dir = await _cacheDir();
      // 缓存文件小（~250KB），同步写入：避免 widget 测试的 fake async
      // 环境下真实 IO future 不返回导致挂起；主线程开销可忽略。
      dir.createSync(recursive: true);
      File('${dir.path}/$filename').writeAsStringSync(json);
    } catch (_) {
      // 缓存写失败不影响本次数据展示
    }
  }

  Future<String?> _readCache([String filename = _cacheFileName]) async {
    try {
      final dir = await _cacheDir();
      final f = File('${dir.path}/$filename');
      if (f.existsSync()) {
        final body = f.readAsStringSync();
        if (body.isNotEmpty) return body;
      }
    } catch (_) {}
    return null;
  }

  final Future<String> Function() _loadSnapshot;

  /// 合并手动数据，并对所有车按"今天"重算 stage / next_event。
  ///
  /// JSON 里的 stage/next_event 是抓取时算的，过几天就旧了；
  /// 这里统一按 SCHEMA 阶段规则用 App 的"今天"重算（时间线算不出时
  /// 回退 JSON 值），保证"最近动态"排序与日历提醒随时正确。
  List<Car> _mergeManual(List<Car> base, ManualData manual) {
    final today = AppClock.now();
    final byId = <String, Car>{for (final c in base) c.id: c};

    for (final entry in manual.fieldOverrides.entries) {
      final car = byId[entry.key];
      if (car == null) continue;
      byId[entry.key] = _applyFieldOverrides(car, entry.value, today);
    }
    for (final entry in manual.manualCars.entries) {
      byId[entry.key] = Car.fromJson(entry.value);
    }
    final merged = <Car>[];
    for (final car in byId.values) {
      final stage = computeStage(car.timeline, today) ?? car.stage;
      final next = computeNextEvent(car.timeline, today) ?? car.nextEvent;
      merged.add(
        car.copyWith(
          stage: stage,
          nextEvent: next,
          clearNextEvent: next == null,
        ),
      );
    }
    return merged;
  }

  Car _applyFieldOverrides(
    Car car,
    Map<String, dynamic> overrides,
    DateTime today,
  ) {
    // stage/next_event 不在这里重算，_mergeManual 末尾会对所有车统一重算
    var c = car;
    final sources = Map<String, FieldSource>.of(car.fieldSources);
    final nowIso = today.toIso8601String();

    overrides.forEach((field, value) {
      switch (field) {
        case 'name':
          c = c.copyWith(name: value as String? ?? c.name);
        case 'brand':
          c = c.copyWith(brand: value as String?);
        case 'image_url':
          c = c.copyWith(imageUrl: value as String?);
        case 'highlights':
          c = c.copyWith(highlights: _parseHighlights(value));
        case 'params':
          // 手动参数逐字段覆盖：手动值（含手动清空的 null）永远优先，
          // 服务器新值只作用于没有手动值的字段。
          c = c.copyWith(
            params: _mergeManualParams(c.params, _parseParams(value)),
          );
        case 'timeline':
          c = c.copyWith(timeline: _parseTimeline(value));
      }
      sources[field] = FieldSource(source: 'manual', fetchedAt: nowIso);
    });

    return c.copyWith(fieldSources: sources);
  }

  List<Highlight> _parseHighlights(Object? value) =>
      (value as List?)
          ?.whereType<Map<String, dynamic>>()
          .map(Highlight.fromJson)
          .toList() ??
      const [];

  List<TimelineEvent> _parseTimeline(Object? value) =>
      (value as List?)
          ?.whereType<Map<String, dynamic>>()
          .map(TimelineEvent.fromJson)
          .toList() ??
      const [];

  Map<String, CarParam> _parseParams(Object? value) {
    final result = <String, CarParam>{};
    (value as Map<String, dynamic>?)?.forEach((k, v) {
      if (v is Map<String, dynamic>) result[k] = CarParam.fromJson(v);
    });
    return result;
  }

  /// 合并服务器 params 与手动 params 覆盖：手动记录整条覆盖
  /// （包括手动清空的 value=null），服务器新值只作用于没有手动值的字段；
  /// 服务器空值不覆盖本地已有值（scraper 端已保证数据文件里旧值保留）。
  Map<String, CarParam> _mergeManualParams(
    Map<String, CarParam> server,
    Map<String, CarParam> manual,
  ) {
    final merged = Map<String, CarParam>.of(server);
    manual.forEach((key, param) {
      merged[key] = param;
    });
    return merged;
  }

  /// 从编辑页 changes 构建一辆手动新车的完整 JSON。
  Map<String, dynamic> _buildManualCar(
    String id,
    Map<String, dynamic> changes,
    String nowIso,
  ) {
    final name = changes['name'] as String? ?? '';
    final brand = changes['brand'] as String?;
    var model = name;
    if (brand != null && brand.isNotEmpty && name.startsWith(brand)) {
      model = name.substring(brand.length).trim();
    }
    final timeline = _parseTimeline(changes['timeline']);
    final highlights = _parseHighlights(changes['highlights']);
    final params = _parseParams(changes['params']);
    final today = AppClock.now();
    final fieldSources = <String, Map<String, dynamic>>{
      for (final f in [
        'name',
        'brand',
        'image_url',
        'highlights',
        'params',
        'timeline',
      ])
        f: {'source': 'manual', 'fetched_at': nowIso},
    };
    return {
      'id': id,
      'brand': brand,
      'model': model,
      'name': name,
      'image_url': changes['image_url'] as String?,
      'images': const <String>[],
      'local_image': null,
      'stage': computeStage(timeline, today),
      'next_event': computeNextEvent(timeline, today)?.toJson(),
      'highlights': highlights.map((h) => h.toJson()).toList(),
      'specs': null,
      if (params.isNotEmpty)
        'params': params.map((k, v) => MapEntry(k, v.toJson())),
      'timeline': timeline.map((t) => t.toJson()).toList(),
      'field_sources': fieldSources,
      'series_url': null,
    };
  }

  Map<String, dynamic> _applyChangesToManualCar(
    Map<String, dynamic> carJson,
    Map<String, dynamic> changes,
    String nowIso,
  ) {
    final result = Map<String, dynamic>.of(carJson);
    changes.forEach((field, value) {
      switch (field) {
        case 'name':
          result['name'] = value;
        case 'brand':
          result['brand'] = value;
        case 'image_url':
          result['image_url'] = value;
        case 'highlights':
          result['highlights'] = value;
        case 'params':
          // 手动车整体更新：params 合并（手动新值覆盖旧手动值）
          final oldParams = _parseParams(result['params']);
          final newParams = _parseParams(value);
          final merged = Map<String, CarParam>.of(oldParams);
          newParams.forEach((k, v) => merged[k] = v);
          if (merged.isNotEmpty) {
            result['params'] = merged.map((k, v) => MapEntry(k, v.toJson()));
          }
        case 'timeline':
          result['timeline'] = value;
      }
      final sources = Map<String, dynamic>.of(
        (result['field_sources'] as Map?)?.cast<String, dynamic>() ?? {},
      );
      sources[field] = {'source': 'manual', 'fetched_at': nowIso};
      result['field_sources'] = sources;
    });
    return result;
  }
}

/// 编辑页 → 仓库的修改集合（字段值为 JSON 值）。
Map<String, dynamic> buildEditChanges({
  String? name,
  String? brand,
  String? imageUrl,
  List<Map<String, dynamic>>? highlights,
  Map<String, dynamic>? params,
  List<Map<String, dynamic>>? timeline,
}) {
  final changes = <String, dynamic>{};
  if (name != null) changes['name'] = name;
  if (brand != null) changes['brand'] = brand;
  if (imageUrl != null) changes['image_url'] = imageUrl;
  if (highlights != null) changes['highlights'] = highlights;
  if (params != null) changes['params'] = params;
  if (timeline != null) changes['timeline'] = timeline;
  return changes;
}

/// 手动节点的 JSON（编辑页新增/修改时用）。
Map<String, dynamic> manualEventJson({
  required String type,
  DateTime? date,
  bool confirmed = true,
  String? note,
}) {
  return {
    'type': type,
    'date': formatDate(date),
    'date_text': date != null ? '${formatDateCn(date)} · 手动记录' : '手动记录（日期未定）',
    'confirmed': confirmed,
    'source': 'manual',
    'source_url': null,
    'fetched_at': AppClock.now().toIso8601String(),
    'note': (note == null || note.isEmpty) ? null : note,
  };
}

/// 手动亮点的 JSON。
Map<String, dynamic> manualHighlightJson({
  required String title,
  String? detail,
}) {
  return {
    'title': title,
    'detail': (detail == null || detail.isEmpty) ? null : detail,
    'source': 'manual',
    'fetched_at': AppClock.now().toIso8601String(),
  };
}
