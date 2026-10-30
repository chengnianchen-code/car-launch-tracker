/// 数据模型：与 data/cars.json（scraper/SCHEMA.md schema_version 1）一一对应。
/// 解析保持宽容：拿不到的字段留 null / []，不抛异常（除整体 JSON 损坏外）。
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
  final List<TimelineEvent> timeline;
  final Map<String, FieldSource> fieldSources;
  final String? seriesUrl;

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
      timeline: timeline ?? this.timeline,
      fieldSources: fieldSources ?? this.fieldSources,
      seriesUrl: seriesUrl ?? this.seriesUrl,
    );
  }
}

/// 抓取来源状态。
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
