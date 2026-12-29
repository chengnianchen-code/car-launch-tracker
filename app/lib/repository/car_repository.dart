import 'package:flutter/foundation.dart' show SynchronousFuture;

import 'dart:async';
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
import 'data_validation.dart';
import 'settings_store.dart';

/// 数据来源（用于首页提示）。
enum DataSource { remote, cache, snapshot }

/// 一次加载的结果。
class CarLoadResult {
  CarLoadResult({
    required this.cars,
    required this.source,
    this.generatedAt,
    this.checkedAt,
    this.schemaVersion,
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

  final String? checkedAt;
  final int? schemaVersion;

  /// 加载错误和版本提示。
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
      results.isEmpty || results.any((r) => r != ConnectivityResult.none);

  static bool shouldShowMiitBanner(Map<String, dynamic>? status) {
    final pending = status?['miit_pending'];
    return pending is Map &&
        pending['helper_path'] is String &&
        (pending['helper_path'] as String).isNotEmpty &&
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
  }) : _loadSnapshot =
           snapshotLoader ?? (() => rootBundle.loadString(_snapshotAsset)),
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

  static const _timeout = Duration(seconds: 7);

  Future<String> _get(String server, String filename) async {
    final response = await _client
        .get(Uri.parse('$server/$filename'))
        .timeout(_timeout);
    if (response.statusCode != 200) {
      throw FormatException('HTTP ${response.statusCode}');
    }
    try {
      return utf8.decode(response.bodyBytes);
    } on FormatException {
      throw const FormatException('不是有效的 UTF-8 数据');
    }
  }

  String _reason(Object error) => switch (error) {
    TimeoutException() => '连接超时（7 秒）',
    FormatException() => error.message,
    http.ClientException() => '连接失败（${error.message}）',
    _ => error.toString(),
  };

  /// 首次拿到有效车表即可展示，不必等状态请求结束。
  Future<CarLoadResult> load({
    bool refreshFromRemote = true,
    bool? hasNetwork,
    void Function(CarLoadResult)? onData,
  }) async {
    final configured = await settings.dataUrl();
    final lastGood = await settings.lastGood();
    final manual = await settings.loadManual();
    final errors = <String>[];
    CarsData? data;
    var source = DataSource.snapshot;
    Map<String, dynamic>? status;

    CarLoadResult result(CarsData doc, List<Car> cars) {
      final issues = [
        ...errors,
        if ((doc.schemaVersion ?? 4) > 5)
          '远程数据版本较新（v${doc.schemaVersion}），建议更新 App',
      ];
      return CarLoadResult(
        cars: cars,
        source: source,
        generatedAt: doc.generatedAt,
        schemaVersion: doc.schemaVersion,
        checkedAt: status?['checked_at'] as String?,
        error: issues.isEmpty ? null : issues.join('；'),
        loadedAt: AppClock.now(),
        miitBatches: doc.miitBatches,
        update: UpdateStatus.parse(status?['last_update']),
        miitPending: status?['miit_pending'] is Map<String, dynamic>
            ? status!['miit_pending'] as Map<String, dynamic>
            : null,
      );
    }

    if (refreshFromRemote && hasNetwork == false) {
      errors.add('当前无网络连接，已显示本地数据');
    } else if (refreshFromRemote) {
      final failures = <String>[];
      for (final server in SettingsStore.candidateServers(
        lastGood: lastGood,
        customUrl: configured,
      )) {
        final host = Uri.parse(server).host;
        final String body;
        final CarsData remote;
        try {
          body = await _get(server, 'cars.json');
          remote = validateCars(body);
        } catch (e) {
          failures.add('$host：${_reason(e)}');
          continue;
        }
        source = DataSource.remote;
        _lastDataUrl = server;
        lastSuccessfulFetch = DateTime.now();
        final cars = _mergeManual(remote.cars, manual);
        try {
          await _saveCache(body);
          await settings.setLastGood(server);
        } catch (e) {
          errors.add('本地缓存保存失败：${_reason(e)}');
        }
        onData?.call(result(remote, cars));
        try {
          final raw = await _get(server, 'status.json');
          status = validateStatus(raw, remote.generatedAt);
          try {
            await _saveCache(raw, 'status.json');
          } catch (e) {
            errors.add('巡检记录保存失败：${_reason(e)}');
          }
        } catch (e) {
          errors.add('$host 的 status.json 获取失败：${_reason(e)}');
        }
        _status = status;
        return _lastResult = result(remote, cars);
      }
      errors.add('未能更新最新数据（${failures.join('；')}）');
    }

    try {
      final raw = await _readCache();
      if (raw != null) {
        data = validateCars(raw);
        source = DataSource.cache;
      }
    } catch (e) {
      errors.add('本地缓存不可用：${_reason(e)}');
    }
    try {
      final snapshot = validateCars(await _loadSnapshot());
      if (data == null ||
          DateTime.parse(snapshot.generatedAt!)
              .isAfter(DateTime.parse(data.generatedAt!))) {
        data = snapshot;
        source = DataSource.snapshot;
      }
    } catch (e) {
      errors.add('内置快照不可用：${_reason(e)}');
    }
    _lastDataUrl = source == DataSource.cache ? lastGood : null;
    if (source == DataSource.cache) {
      try {
        final raw = await _readCache('status.json');
        if (raw != null) status = validateStatus(raw, data!.generatedAt);
      } catch (e) {
        errors.add('本地巡检记录不可用：${_reason(e)}');
      }
    }
    _status = status;
    final local = data ?? CarsData(schemaVersion: null);
    return _lastResult = result(local, _mergeManual(local.cars, manual));
  }

  Future<String> checkServerHealth(String server) async {
    if (!SettingsStore.isValidServer(server)) return '连接失败：数据源地址无效';
    final root = SettingsStore.normalizeServer(server);
    try {
      final data = validateCars(await _get(root, 'cars.json'));
      return '连接成功 · ${Uri.parse(root).host} · ${data.cars.length} 辆 · 数据更新于 ${formatGeneratedAt(data.generatedAt)}';
    } catch (e) {
      return '连接失败：${_reason(e)}';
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
    final dir = await _cacheDir();
    dir.createSync(recursive: true);
    final path = '${dir.path}/$filename';
    File('$path.tmp').writeAsStringSync(json, flush: true);
    File('$path.tmp').renameSync(path);
  }

  Future<String?> _readCache([String filename = _cacheFileName]) async {
    final dir = await _cacheDir();
    final file = File('${dir.path}/$filename');
    return file.existsSync() ? file.readAsStringSync() : null;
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
