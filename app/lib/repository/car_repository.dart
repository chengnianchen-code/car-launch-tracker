import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../app_clock.dart';
import '../models/car.dart';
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
  });

  final List<Car> cars;
  final DataSource source;

  /// 数据文件的 generated_at（远程/缓存数据有；快照为打包时的值）。
  final String? generatedAt;

  /// 远程拉取失败原因（成功后为 null）。
  final String? error;
  final DateTime loadedAt;
}

/// 车辆数据仓库：远程 → 本地缓存 → APK 内置快照 三级回退，
/// 再合并用户手动修改（字段级覆盖 + 手动新增车）。
class CarRepository {
  CarRepository({
    required this.settings,
    http.Client? client,
    Future<Directory> Function()? cacheDirProvider,
  })  : _client = client ?? http.Client(),
        _cacheDirProvider = cacheDirProvider ?? getApplicationSupportDirectory;

  final SettingsStore settings;
  final http.Client _client;
  final Future<Directory> Function() _cacheDirProvider;

  static const _snapshotAsset = 'assets/snapshot/cars.json';
  static const _cacheFileName = 'cars.json';

  String? _lastDataUrl;

  /// 数据服务根地址（用于拼 local_image 完整地址）。
  String? get imageBaseUrl {
    final url = _lastDataUrl;
    if (url == null) return null;
    final i = url.lastIndexOf('/');
    return i > 0 ? url.substring(0, i) : url;
  }

  /// 拉取并合并数据。启动与下拉刷新都走这里（每次都先尝试远程）。
  /// [refreshFromRemote] 为 false 时跳过远程（本地编辑后重载用），
  /// 直接用上次缓存/快照再合并手动修改。
  Future<CarLoadResult> load({bool refreshFromRemote = true}) async {
    final url = await settings.dataUrl();
    _lastDataUrl = url;
    final manual = await settings.loadManual();

    String? json;
    var source = DataSource.snapshot;
    String? error;

    // 1. 远程
    if (refreshFromRemote) {
      try {
        final resp = await _client
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 10));
        if (resp.statusCode == 200 && resp.body.isNotEmpty) {
          CarsData.parse(resp.body); // 校验可用，损坏则走缓存
          json = resp.body;
          source = DataSource.remote;
          await _saveCache(resp.body);
        } else {
          error = '数据源返回 HTTP ${resp.statusCode}';
        }
      } catch (e) {
        error = e.toString();
      }
    }

    // 2. 上次缓存
    if (json == null) {
      final cached = await _readCache();
      if (cached != null) {
        json = cached;
        source = DataSource.cache;
      }
    }

    // 3. APK 内置快照
    if (json == null) {
      json = await _loadSnapshot();
      source = DataSource.snapshot;
    }

    final data = CarsData.parse(json);
    final cars = _mergeManual(data.cars, manual);
    return CarLoadResult(
      cars: cars,
      source: source,
      generatedAt: data.generatedAt,
      error: error,
      loadedAt: AppClock.now(),
    );
  }

  /// 保存手动编辑。新车的 [carId] 为 null，会生成 manual-xxx id。
  Future<void> saveManualEdits({
    String? carId,
    required Map<String, dynamic> changes,
  }) async {
    final manual = await settings.loadManual();
    final nowIso = AppClock.now().toIso8601String();
    if (carId == null) {
      final id =
          'manual-${AppClock.now().millisecondsSinceEpoch}';
      manual.manualCars[id] = _buildManualCar(id, changes, nowIso);
    } else if (manual.manualCars.containsKey(carId)) {
      manual.manualCars[carId] =
          _applyChangesToManualCar(manual.manualCars[carId]!, changes, nowIso);
    } else {
      final overrides = manual.fieldOverrides.putIfAbsent(carId, () => {});
      overrides.addAll(changes);
    }
    await settings.saveManual(manual);
  }

  // ---- 内部 ----

  Future<Directory> _cacheDir() async => _cacheDirProvider();

  Future<void> _saveCache(String json) async {
    try {
      final dir = await _cacheDir();
      // 缓存文件小（~250KB），同步写入：避免 widget 测试的 fake async
      // 环境下真实 IO future 不返回导致挂起；主线程开销可忽略。
      dir.createSync(recursive: true);
      File('${dir.path}/$_cacheFileName').writeAsStringSync(json);
    } catch (_) {
      // 缓存写失败不影响本次数据展示
    }
  }

  Future<String?> _readCache() async {
    try {
      final dir = await _cacheDir();
      final f = File('${dir.path}/$_cacheFileName');
      if (f.existsSync()) {
        final body = f.readAsStringSync();
        if (body.isNotEmpty) return body;
      }
    } catch (_) {}
    return null;
  }

  Future<String> _loadSnapshot() => rootBundle.loadString(_snapshotAsset);

  /// 合并手动数据，并对受影响的车重算 stage / next_event。
  List<Car> _mergeManual(List<Car> base, ManualData manual) {
    final today = AppClock.now();
    final byId = <String, Car>{for (final c in base) c.id: c};

    for (final entry in manual.fieldOverrides.entries) {
      final car = byId[entry.key];
      if (car == null) continue;
      byId[entry.key] = _applyFieldOverrides(car, entry.value, today);
    }
    for (final entry in manual.manualCars.entries) {
      final car = Car.fromJson(entry.value);
      final stage = computeStage(car.timeline, today);
      final next = computeNextEvent(car.timeline, today);
      byId[entry.key] = car.copyWith(
        stage: stage,
        nextEvent: next,
        clearNextEvent: next == null,
      );
    }
    return byId.values.toList();
  }

  Car _applyFieldOverrides(
      Car car, Map<String, dynamic> overrides, DateTime today) {
    var c = car;
    var sources = Map<String, FieldSource>.of(car.fieldSources);
    var timelineChanged = false;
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
        case 'timeline':
          c = c.copyWith(timeline: _parseTimeline(value));
          timelineChanged = true;
      }
      sources[field] = FieldSource(source: 'manual', fetchedAt: nowIso);
    });

    if (timelineChanged) {
      final stage = computeStage(c.timeline, today);
      final next = computeNextEvent(c.timeline, today);
      c = c.copyWith(
        stage: stage ?? c.stage,
        nextEvent: next,
        clearNextEvent: next == null,
      );
    }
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

  /// 从编辑页 changes 构建一辆手动新车的完整 JSON。
  Map<String, dynamic> _buildManualCar(
      String id, Map<String, dynamic> changes, String nowIso) {
    final name = changes['name'] as String? ?? '';
    final brand = changes['brand'] as String?;
    var model = name;
    if (brand != null && brand.isNotEmpty && name.startsWith(brand)) {
      model = name.substring(brand.length).trim();
    }
    final timeline = _parseTimeline(changes['timeline']);
    final highlights = _parseHighlights(changes['highlights']);
    final today = AppClock.now();
    final fieldSources = <String, Map<String, dynamic>>{
      for (final f in ['name', 'brand', 'image_url', 'highlights', 'timeline'])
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
      'timeline': timeline.map((t) => t.toJson()).toList(),
      'field_sources': fieldSources,
      'series_url': null,
    };
  }

  Map<String, dynamic> _applyChangesToManualCar(
      Map<String, dynamic> carJson, Map<String, dynamic> changes, String nowIso) {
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
        case 'timeline':
          result['timeline'] = value;
      }
      final sources = Map<String, dynamic>.of(
          (result['field_sources'] as Map?)?.cast<String, dynamic>() ?? {});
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
  List<Map<String, dynamic>>? timeline,
}) {
  final changes = <String, dynamic>{};
  if (name != null) changes['name'] = name;
  if (brand != null) changes['brand'] = brand;
  if (imageUrl != null) changes['image_url'] = imageUrl;
  if (highlights != null) changes['highlights'] = highlights;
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
    'date_text': date != null
        ? '${formatDateCn(date)} · 手动记录'
        : '手动记录（日期未定）',
    'confirmed': confirmed,
    'source': 'manual',
    'source_url': null,
    'fetched_at': AppClock.now().toIso8601String(),
    'note': (note == null || note.isEmpty) ? null : note,
  };
}

/// 手动亮点的 JSON。
Map<String, dynamic> manualHighlightJson({required String title, String? detail}) {
  return {
    'title': title,
    'detail': (detail == null || detail.isEmpty) ? null : detail,
    'source': 'manual',
    'fetched_at': AppClock.now().toIso8601String(),
  };
}
