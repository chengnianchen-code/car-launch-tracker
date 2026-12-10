/// 数据模型：与 data/cars.json（scraper/SCHEMA.md schema_version 5，兼容 v4）一一对应。
/// 解析保持宽容：拿不到的字段留 null / []，不抛异常（除整体 JSON 损坏外）；
/// 旧版 schema（v2/v3：无 miit_batches、energy_type 为 nev）也能读。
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
    this.eventKind,
    this.title,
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

  /// 发布会三类（v3，可选）：presale_event / tech_event / launch_event_conf；
  /// 不属于三类为 null。
  final String? eventKind;

  /// 新闻标题原文（v3，可选）。
  final String? title;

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
      eventKind: json['event_kind'] as String?,
      title: json['title'] as String?,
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
    'event_kind': eventKind,
    'title': title,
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
    String? eventKind,
    String? title,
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
      eventKind: eventKind ?? this.eventKind,
      title: title ?? this.title,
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

  Map<String, dynamic> toJson() => {'source': source, 'fetched_at': fetchedAt};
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
    this.kind,
  });

  final Object? value;
  final String source;
  final String? fetchedAt;

  /// 链接出处（车系参数页 / 工信部文章页）。
  final String? sourceUrl;

  /// 能源细分（energy_type 专用）：bev / phev / reev / fcev / hev。
  final String? subType;

  /// 细分种类（official_url 专用）：model（车型官网页）/ brand（品牌官网）。
  final String? kind;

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
    kind: json['kind'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'value': value,
    'source': source,
    'fetched_at': fetchedAt,
    'source_url': sourceUrl,
    if (subType != null) 'sub_type': subType,
    if (kind != null) 'kind': kind,
  };
}

/// 能源三分类归一化（schema v5）：`bev`/`hybrid`/`ice` 原样返回；
/// 旧 v2/v3 的 `nev` 按 sub_type 映射：bev/fcev → bev，phev/reev/erev → hybrid，
/// 推导不出 → null（界面显示"待确认"）。
String? normalizeEnergyType(
  String? raw,
  String? subType, [
  String? energyDetail,
]) {
  final sub = subType?.toLowerCase();
  final detail = energyDetail?.toLowerCase() ?? '';
  if (sub == 'hev' ||
      sub == 'mhev' ||
      RegExp(r'混合|混动|轻混|hev|48v').hasMatch(detail)) {
    return 'hybrid';
  }
  if (raw == 'bev' || raw == 'hybrid' || raw == 'ice') return raw;
  if (raw != 'nev') return null;
  return switch (sub) {
    'bev' || 'fcev' => 'bev',
    'phev' || 'reev' || 'erev' || 'hev' || 'mhev' => 'hybrid',
    _ => null,
  };
}

/// 工信部公告条目信息（schema v5 的 car.miit 字段）。
/// 公告 doc 目前只有 批次/产品型号/产品名称/商标/企业，其余留 null。
class MiitInfo {
  MiitInfo({
    this.batch,
    this.modelCode,
    this.productName,
    this.brand,
    this.company,
    this.photoUrl,
    this.commonName,
    this.curbWeightKg,
    this.engineModel,
    this.motorModel,
  });

  /// 公告批次号（如 411）。
  final int? batch;

  /// 产品型号（工信部型号，非市场名，如 CA6500）。
  final String? modelCode;

  /// 产品名称（如"插电式混合动力多用途乘用车"）。
  final String? productName;

  /// 商标（如"红旗"）。
  final String? brand;

  /// 生产企业。
  final String? company;

  /// 白底图 URL（公告 doc 无照片，目前恒为 null）。
  final String? photoUrl;

  /// 工信部公告附件目录提供的官方通用名称（逗号分隔时可含别名）。
  final String? commonName;

  /// 整备质量（kg，如有）。
  final num? curbWeightKg;

  /// 发动机型号（如有）。
  final String? engineModel;

  /// 电机型号（如有）。
  final String? motorModel;

  /// 展示名：品牌 + 产品名称（如"红旗 插电式混合动力多用途乘用车"）。
  String displayName(Car car) {
    final b = brand ?? car.brand;
    final common = commonName?.split(',').first.trim();
    if (common != null && common.isNotEmpty) {
      final cleaned = b != null && b.isNotEmpty && common.startsWith(b)
          ? common.substring(b.length).trim()
          : common;
      if (cleaned.isNotEmpty) {
        return b == null || b.isEmpty ? cleaned : '$b $cleaned';
      }
    }
    final product = productName;
    if (b == null || b.isEmpty) return product ?? car.name;
    if (product == null || product.isEmpty) return '$b ${car.model}';
    return '$b $product';
  }

  factory MiitInfo.fromJson(Map<String, dynamic> json) => MiitInfo(
    batch: json['batch'] as int?,
    modelCode: json['model_code'] as String?,
    productName: json['product_name'] as String?,
    brand: json['brand'] as String?,
    company: json['company'] as String?,
    photoUrl: json['photo_url'] as String?,
    commonName: json['common_name'] as String?,
    curbWeightKg: json['curb_weight_kg'] as num?,
    engineModel: json['engine_model'] as String?,
    motorModel: json['motor_model'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'batch': batch,
    'model_code': modelCode,
    'product_name': productName,
    'brand': brand,
    'company': company,
    'photo_url': photoUrl,
    'common_name': commonName,
    'curb_weight_kg': curbWeightKg,
    'engine_model': engineModel,
    'motor_model': motorModel,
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
    this.miit,
    this.params = const {},
    this.timeline = const [],
    this.fieldSources = const {},
    this.seriesUrl,
    this.pendingDate,
    this.verificationStatus,
    this.imageSource,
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

  /// 工信部公告条目信息（schema v5）；非工信部车为 null。
  final MiitInfo? miit;

  /// 车辆基本参数（schema v2/v4）。字段名见 SCHEMA.md：energy_type、
  /// energy_detail、official_url、length_mm、width_mm、height_mm、
  /// wheelbase_mm、battery_kwh、motor_kw、displacement_l、engine_kw、
  /// price_text、range_km。
  final Map<String, CarParam> params;

  final List<TimelineEvent> timeline;
  final Map<String, FieldSource> fieldSources;
  final String? seriesUrl;
  final String? pendingDate;
  final String? verificationStatus;
  final Map<String, dynamic>? imageSource;

  // ---- 参数快捷访问（拿不到为 null） ----

  /// energy_type 三分类：`bev` / `hybrid` / `ice` / null（未知）。
  /// 旧版 `nev` 按 sub_type 自动映射（见 [normalizeEnergyType]）。
  String? get energyType =>
      _miitEnergy?.$1 ??
      normalizeEnergyType(
        params['energy_type']?.textValue,
        params['energy_type']?.subType,
        energyDetail,
      );

  /// 能源细分：bev/phev/reev/erev/fcev/hev。
  String? get energySubType =>
      _miitEnergy?.$2 ?? params['energy_type']?.subType;

  /// 工信部公告「产品名称」写明插电式/增程的，以它为准（混动），
  /// 不让公告 doc 里错位抓到的「燃料种类」把它改成纯电。
  /// 「插电式增程混合动力」算增程。
  (String, String, String)? get _miitEnergy =>
      miitEnergyFromProductName(miit?.productName);

  /// 官网链接（params.official_url.value）；无链接/空返回 null。
  String? get officialUrl {
    final v = params['official_url']?.value?.toString();
    return (v == null || v.isEmpty) ? null : v;
  }

  /// 官网链接种类：model（车型官网页）/ brand（品牌官网）。
  String? get officialUrlKind => params['official_url']?.kind;

  /// 发布会三类事件（presale_event / tech_event / launch_event_conf），
  /// 按"预售 → 技术 → 上市"顺序排列；卡片下方核心信息用。
  List<TimelineEvent> get launchKindEvents {
    const kinds = ['presale_event', 'tech_event', 'launch_event_conf'];
    final events = timeline
        .where((e) => e.eventKind != null && kinds.contains(e.eventKind))
        .toList();
    events.sort(
      (a, b) =>
          kinds.indexOf(a.eventKind!).compareTo(kinds.indexOf(b.eventKind!)),
    );
    return events;
  }

  /// 能源类型原文（如"纯电动""汽油"）。
  String? get energyDetail =>
      _miitEnergy?.$3 ?? params['energy_detail']?.textValue;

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
  bool get hasDims => lengthMm != null && widthMm != null && heightMm != null;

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
      images:
          (json['images'] as List?)?.whereType<String>().toList() ?? const [],
      localImage: json['local_image'] as String?,
      stage: json['stage'] as String?,
      nextEvent: json['next_event'] is Map<String, dynamic>
          ? TimelineEvent.fromJson(json['next_event'] as Map<String, dynamic>)
          : null,
      highlights:
          (json['highlights'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(Highlight.fromJson)
              .toList() ??
          const [],
      specs: json['specs'] is Map<String, dynamic>
          ? Specs.fromJson(json['specs'] as Map<String, dynamic>)
          : null,
      miit: json['miit'] is Map<String, dynamic>
          ? MiitInfo.fromJson(json['miit'] as Map<String, dynamic>)
          : null,
      params: _parseParams(json['params']),
      timeline:
          (json['timeline'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(TimelineEvent.fromJson)
              .toList() ??
          const [],
      fieldSources: fieldSources,
      seriesUrl: json['series_url'] as String?,
      pendingDate: json['pending_date'] as String?,
      verificationStatus:
          (json['verification'] as Map<String, dynamic>?)?['status'] as String?,
      imageSource: json['image_source'] as Map<String, dynamic>?,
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
    'miit': miit?.toJson(),
    if (params.isNotEmpty)
      'params': params.map((k, v) => MapEntry(k, v.toJson())),
    'timeline': timeline.map((t) => t.toJson()).toList(),
    'field_sources': fieldSources.map((k, v) => MapEntry(k, v.toJson())),
    'series_url': seriesUrl,
    if (pendingDate != null) 'pending_date': pendingDate,
    if (verificationStatus != null)
      'verification': {'status': verificationStatus},
    if (imageSource != null) 'image_source': imageSource,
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
    MiitInfo? miit,
    Map<String, CarParam>? params,
    List<TimelineEvent>? timeline,
    Map<String, FieldSource>? fieldSources,
    String? seriesUrl,
    String? pendingDate,
    String? verificationStatus,
    Map<String, dynamic>? imageSource,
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
      miit: miit ?? this.miit,
      params: params ?? this.params,
      timeline: timeline ?? this.timeline,
      fieldSources: fieldSources ?? this.fieldSources,
      seriesUrl: seriesUrl ?? this.seriesUrl,
      pendingDate: pendingDate ?? this.pendingDate,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      imageSource: imageSource ?? this.imageSource,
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

/// 工信部公告批次（顶层 miit_batches，v4；按批次号降序，最近 5 批）。
class MiitBatch {
  MiitBatch({
    this.batch,
    this.title,
    this.publishedAt,
    this.sourceUrl,
    this.fetchedAt,
    this.count = 0,
    this.withPhoto = 0,
    this.truncated = false,
  });

  /// 批次号（如 411）。
  final int? batch;

  /// 公告文章标题原文。
  final String? title;

  /// 公告发布日期。
  final DateTime? publishedAt;

  /// 工信部公告文章页 URL。
  final String? sourceUrl;

  final String? fetchedAt;

  /// 本批保留的乘用车条目数。
  final int count;

  /// 本批有白底图的条目数（目前恒为 0）。
  final int withPhoto;

  /// 本批乘用车超过 40 款、只保留前 40 款时为 true。
  final bool truncated;

  factory MiitBatch.fromJson(Map<String, dynamic> json) => MiitBatch(
    batch: json['batch'] as int?,
    title: json['title'] as String?,
    publishedAt: parseDate(json['published_at'] as String?),
    sourceUrl: json['source_url'] as String?,
    fetchedAt: json['fetched_at'] as String?,
    count: json['count'] as int? ?? 0,
    withPhoto: json['with_photo'] as int? ?? 0,
    truncated: json['truncated'] as bool? ?? false,
  );
}

/// data/cars.json 整体结构。
class CarsData {
  CarsData({
    required this.schemaVersion,
    this.generatedAt,
    this.sources = const [],
    this.cars = const [],
    this.miitBatches = const [],
  });

  final int? schemaVersion;
  final String? generatedAt;
  final List<SourceStatus> sources;
  final List<Car> cars;

  /// 工信部最近 5 批公告信息（v4，可选；旧数据为空）。
  final List<MiitBatch> miitBatches;

  factory CarsData.fromJson(Map<String, dynamic> json) => CarsData(
    schemaVersion: json['schema_version'] as int?,
    generatedAt: json['generated_at'] as String?,
    sources:
        (json['sources'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(SourceStatus.fromJson)
            .toList() ??
        const [],
    cars:
        (json['cars'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(Car.fromJson)
            .toList() ??
        const [],
    miitBatches:
        (json['miit_batches'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(MiitBatch.fromJson)
            .toList() ??
        const [],
  );

  static CarsData parse(String jsonStr) =>
      CarsData.fromJson(jsonDecode(jsonStr) as Map<String, dynamic>);
}

/// 工信部产品名称 → (energy_type, sub_type, 燃料类型文字)；名称里没写插电/增程返回 null。
(String, String, String)? miitEnergyFromProductName(String? name) {
  final n = name ?? '';
  if (n.contains('增程')) return ('hybrid', 'erev', '增程式混合动力');
  if (n.contains('插电')) return ('hybrid', 'phev', '插电式混合动力');
  return null;
}
