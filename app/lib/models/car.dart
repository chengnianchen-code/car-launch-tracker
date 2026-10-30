/// 数据模型：与 data/cars.json（scraper/SCHEMA.md schema_version 2）一一对应。
/// 解析保持宽容：拿不到的字段留 null / []，不抛异常（除整体 JSON 损坏外）；
/// 旧版 schema（无 params）也能读（params 为空 map，界面显示"—"）。
library;

import 'dart:convert';

/// 解析 `YYYY-MM-DD` 为本地时区的当天零点；非法/空返回 null。
DateTime? parseDate(String? s) {
  if (s == null || s.isEmpty) return null;
  final parts = s.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

/// 格式化为 `YYYY-MM-DD`。
String? formatDate(DateTime? d) {
  if (d == null) return null;
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

/// 格式化为中文：`2026年10月12日`。
String formatDateCn(DateTime d) => '${d.year}年${d.month}月${d.day}日';

/// 时间线节点（宣发事件）。
class TimelineEvent {
  TimelineEvent({
    required this.type,
    this.date,
    this.dateText,
    required this.confirmed,
    required this.source,
    this.sourceUrl,
    this.fetchedAt,
    this.note,
  });

  /// 枚举：miit / official_images / teaser / launch_event / presale / listed / on_sale
  final String type;

  /// 事件日期（仅日期，无时分秒）；日期模糊时为 null。
  final DateTime? date;

  /// 原文描述，如 "2026年10月 · 将于10月26日上市"。
  final String? dateText;

  /// 日期为原文明确给出为 true；推测/未确认为 false。
  final bool confirmed;

  /// 来源 id：miit / autohome / dongchedi / manual …
  final String source;
  final String? sourceUrl;
  final String? fetchedAt;
  final String? note;

  factory TimelineEvent.fromJson(Map<String, dynamic> json) {
    return TimelineEvent(
      type: json['type'] as String? ?? '',
      date: parseDate(json['date'] as String?),
      dateText: json['date_text'] as String?,
      confirmed: json['confirmed'] as bool? ?? false,
      source: json['source'] as String? ?? '',
      sourceUrl: json['source_url'] as String?,
      fetchedAt: json['fetched_at'] as String?,
      note: json['note'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        'date': formatDate(date),
        'date_text': dateText,
        'confirmed': confirmed,
        'source': source,
        'source_url': sourceUrl,
        'fetched_at': fetchedAt,
        'note': note,
      };

  TimelineEvent copyWith({
    String? type,
    DateTime? date,
    bool clearDate = false,
    String? dateText,
    bool? confirmed,
    String? source,
    String? sourceUrl,
    String? fetchedAt,
    String? note,
  }) {
    return TimelineEvent(
      type: type ?? this.type,
      date: clearDate ? null : (date ?? this.date),
      dateText: dateText ?? this.dateText,
      confirmed: confirmed ?? this.confirmed,
      source: source ?? this.source,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      fetchedAt: fetchedAt ?? this.fetchedAt,
      note: note ?? this.note,
    );
  }
}

/// 亮点（官方卖点/价格/续航等）。
class Highlight {
  Highlight({
    required this.title,
    this.detail,
    required this.source,
    this.fetchedAt,
  });

  final String title;
  final String? detail;
  final String source;
  final String? fetchedAt;

  factory Highlight.fromJson(Map<String, dynamic> json) => Highlight(
        title: json['title'] as String? ?? '',
        detail: json['detail'] as String?,
        source: json['source'] as String? ?? '',
        fetchedAt: json['fetched_at'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'title': title,
        'detail': detail,
        'source': source,
        'fetched_at': fetchedAt,
      };
}

/// 参数（工信部来源含 vehicle_type / company / catalog_no）。
class Specs {
  Specs({this.vehicleType, this.company, this.catalogNo});

  final String? vehicleType;
  final String? company;
  final String? catalogNo;

  factory Specs.fromJson(Map<String, dynamic> json) => Specs(
        vehicleType: json['vehicle_type'] as String?,
        company: json['company'] as String?,
        catalogNo: json['catalog_no'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'vehicle_type': vehicleType,
        'company': company,
        'catalog_no': catalogNo,
      };
}

/// 字段来源追溯。
class FieldSource {
  FieldSource({required this.source, this.fetchedAt});

  final String source;
  final String? fetchedAt;

  factory FieldSource.fromJson(Map<String, dynamic> json) => FieldSource(
        source: json['source'] as String? ?? '',
        fetchedAt: json['fetched_at'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'source': source,
        'fetched_at': fetchedAt,
      };
}

/// 车辆基本参数（scraper/SCHEMA.md v2 的 params 字段）。
/// 每个参数一条 `{value, source, fetched_at, source_url}`；查不到的字段整体省略。
/// value 为 String / num / null（手动清空时为 null）。
class CarParam {
  CarParam({
    required this.value,
    required this.source,
    this.fetchedAt,
    this.sourceUrl,
    this.subType,
  });

  final Object? value;
  final String source;
  final String? fetchedAt;

  /// 链接出处（车系参数页 / 工信部文章页）。
  final String? sourceUrl;

  /// 能源细分（energy_type 专用）：bev / phev / reev / fcev / hev。
  final String? subType;

  /// 数值（int/double）；字符串或 null 返回 null。
  num? get numValue {
    final v = value;
    return v is num ? v : num.tryParse(v is String ? v : '');
  }

  /// 文本值。
  String? get textValue => value?.toString();

  factory CarParam.fromJson(Map<String, dynamic> json) => CarParam(
        value: json['value'],
        source: json['source'] as String? ?? '',
        fetchedAt: json['fetched_at'] as String?,
        sourceUrl: json['source_url'] as String?,
        subType: json['sub_type'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'value': value,
        'source': source,
        'fetched_at': fetchedAt,
        'source_url': sourceUrl,
        if (subType != null) 'sub_type': subType,
      };
}

/// 能源类型细分的中文名（energy_type.sub_type → 纯电/插混/增程/燃料电池/油电混合）。
String energySubLabel(String? sub) => switch (sub) {
      'bev' => '纯电',
      'phev' => '插混',
      'reev' => '增程',
      'fcev' => '燃料电池',
      'hev' => '油电混合',
      _ => sub ?? '',
    };

/// 一台车。
class Car {
  Car({
    required this.id,
    this.brand,
    required this.model,
    required this.name,
    this.imageUrl,
    this.images = const [],
    this.localImage,
    this.stage,
    this.nextEvent,
    this.highlights = const [],
    this.specs,
    this.params = const {},
    this.timeline = const [],
    this.fieldSources = const {},
    this.seriesUrl,
  });

  /// 稳定 id（归一化品牌+车型），跨次抓取不变；手动新增车为 `manual-<时间戳>`。
  final String id;
  final String? brand;
  final String model;
  final String name;
  final String? imageUrl;
  final List<String> images;

  /// 相对数据目录的本地图（如 `images/xxx.jpg`），优先于 image_url。
  final String? localImage;

  /// 当前阶段（抓取时计算；手动改过时间线时 App 端重算）。
  final String? stage;

  /// 最近的未来节点（抓取时计算，App 端会按时间线重算）。
  final TimelineEvent? nextEvent;

  final List<Highlight> highlights;
  final Specs? specs;

  /// 车辆基本参数（schema v2）。字段名见 SCHEMA.md：energy_type、
  /// energy_detail、length_mm、width_mm、height_mm、wheelbase_mm、
  /// battery_kwh、motor_kw、displacement_l、engine_kw、price_text、range_km。
  final Map<String, CarParam> params;

  final List<TimelineEvent> timeline;
  final Map<String, FieldSource> fieldSources;
  final String? seriesUrl;

  // ---- 参数快捷访问（拿不到为 null，界面显示"—"） ----

  /// energy_type：`nev` / `ice` / null（未知）。
  String? get energyType => params['energy_type']?.textValue;

  /// 能源细分：bev/phev/reev/fcev/hev。
  String? get energySubType => params['energy_type']?.subType;

  /// 能源类型原文（如"纯电动""汽油"）。
  String? get energyDetail => params['energy_detail']?.textValue;

  int? _intParam(String key) => params[key]?.numValue?.toInt();
  num? _numParam(String key) => params[key]?.numValue;

  int? get lengthMm => _intParam('length_mm');
  int? get widthMm => _intParam('width_mm');
  int? get heightMm => _intParam('height_mm');
  int? get wheelbaseMm => _intParam('wheelbase_mm');
  num? get batteryKwh => _numParam('battery_kwh');
  num? get motorKw => _numParam('motor_kw');
  num? get displacementL => _numParam('displacement_l');
  num? get engineKw => _numParam('engine_kw');
  int? get rangeKm => _intParam('range_km');
  String? get priceText => params['price_text']?.textValue;

  /// 有车身尺寸三围（列表页"4780×1895×1460"精简行用）。
  bool get hasDims =>
      lengthMm != null && widthMm != null && heightMm != null;

  /// 插混/增程/油电混合（详情页四项参数都展示）。
  bool get isHybridPowertrain {
    final sub = energySubType;
    return sub == 'phev' || sub == 'reev' || sub == 'hev';
  }

  /// 卡片/详情页实际使用的图片地址。
  /// [dataBaseUrl] 为数据服务根地址（如 http://192.168.29.119:8787），
  /// 有 local_image 时用它拼出完整地址；否则用 image_url。
  String? imageUrlFor({String? dataBaseUrl}) {
    if (localImage != null && dataBaseUrl != null) {
      return '$dataBaseUrl/$localImage';
    }
    return imageUrl;
  }

  factory Car.fromJson(Map<String, dynamic> json) {
    final fieldSources = <String, FieldSource>{};
    (json['field_sources'] as Map<String, dynamic>?)?.forEach((k, v) {
      if (v is Map<String, dynamic>) fieldSources[k] = FieldSource.fromJson(v);
    });
    return Car(
      id: json['id'] as String? ?? '',
      brand: json['brand'] as String?,
      model: json['model'] as String? ?? '',
      name: json['name'] as String? ?? json['model'] as String? ?? '',
      imageUrl: json['image_url'] as String?,
      images: (json['images'] as List?)?.whereType<String>().toList() ?? const [],
      localImage: json['local_image'] as String?,
      stage: json['stage'] as String?,
      nextEvent: json['next_event'] is Map<String, dynamic>
          ? TimelineEvent.fromJson(json['next_event'] as Map<String, dynamic>)
          : null,
      highlights: (json['highlights'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(Highlight.fromJson)
              .toList() ??
          const [],
      specs: json['specs'] is Map<String, dynamic>
          ? Specs.fromJson(json['specs'] as Map<String, dynamic>)
          : null,
      params: _parseParams(json['params']),
      timeline: (json['timeline'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(TimelineEvent.fromJson)
              .toList() ??
          const [],
      fieldSources: fieldSources,
      seriesUrl: json['series_url'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'brand': brand,
        'model': model,
        'name': name,
        'image_url': imageUrl,
        'images': images,
        'local_image': localImage,
        'stage': stage,
        'next_event': nextEvent?.toJson(),
        'highlights': highlights.map((h) => h.toJson()).toList(),
        'specs': specs?.toJson(),
        if (params.isNotEmpty)
          'params': params.map((k, v) => MapEntry(k, v.toJson())),
        'timeline': timeline.map((t) => t.toJson()).toList(),
        'field_sources':
            fieldSources.map((k, v) => MapEntry(k, v.toJson())),
        'series_url': seriesUrl,
      };

  Car copyWith({
    String? id,
    String? brand,
    String? model,
    String? name,
    String? imageUrl,
    List<String>? images,
    String? localImage,
    String? stage,
    TimelineEvent? nextEvent,
    bool clearNextEvent = false,
    List<Highlight>? highlights,
    Specs? specs,
    Map<String, CarParam>? params,
    List<TimelineEvent>? timeline,
    Map<String, FieldSource>? fieldSources,
    String? seriesUrl,
  }) {
    return Car(
      id: id ?? this.id,
      brand: brand ?? this.brand,
      model: model ?? this.model,
      name: name ?? this.name,
      imageUrl: imageUrl ?? this.imageUrl,
      images: images ?? this.images,
      localImage: localImage ?? this.localImage,
      stage: stage ?? this.stage,
      nextEvent: clearNextEvent ? null : (nextEvent ?? this.nextEvent),
      highlights: highlights ?? this.highlights,
      specs: specs ?? this.specs,
      params: params ?? this.params,
      timeline: timeline ?? this.timeline,
      fieldSources: fieldSources ?? this.fieldSources,
      seriesUrl: seriesUrl ?? this.seriesUrl,
    );
  }
}

/// 解析 params（schema v2）；旧版数据无 params 字段时返回空 map。
Map<String, CarParam> _parseParams(Object? raw) {
  final result = <String, CarParam>{};
  (raw as Map<String, dynamic>?)?.forEach((k, v) {
    if (v is Map<String, dynamic>) result[k] = CarParam.fromJson(v);
  });
  return result;
}
class SourceStatus {
  SourceStatus({
    required this.id,
    required this.name,
    required this.url,
    required this.fetchedAt,
    required this.ok,
    this.count = 0,
    this.error,
  });

  final String id;
  final String name;
  final String url;
  final String? fetchedAt;
  final bool ok;
  final int count;
  final String? error;

  factory SourceStatus.fromJson(Map<String, dynamic> json) => SourceStatus(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        url: json['url'] as String? ?? '',
        fetchedAt: json['fetched_at'] as String?,
        ok: json['ok'] as bool? ?? false,
        count: json['count'] as int? ?? 0,
        error: json['error'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'fetched_at': fetchedAt,
        'ok': ok,
        'count': count,
        'error': error,
      };
}

/// data/cars.json 整体结构。
class CarsData {
  CarsData({
    required this.schemaVersion,
    this.generatedAt,
    this.sources = const [],
    this.cars = const [],
  });

  final int? schemaVersion;
  final String? generatedAt;
  final List<SourceStatus> sources;
  final List<Car> cars;

  factory CarsData.fromJson(Map<String, dynamic> json) => CarsData(
        schemaVersion: json['schema_version'] as int?,
        generatedAt: json['generated_at'] as String?,
        sources: (json['sources'] as List?)
                ?.whereType<Map<String, dynamic>>()
                .map(SourceStatus.fromJson)
                .toList() ??
            const [],
        cars: (json['cars'] as List?)
                ?.whereType<Map<String, dynamic>>()
                .map(Car.fromJson)
                .toList() ??
            const [],
      );

  static CarsData parse(String jsonStr) =>
      CarsData.fromJson(jsonDecode(jsonStr) as Map<String, dynamic>);
}
