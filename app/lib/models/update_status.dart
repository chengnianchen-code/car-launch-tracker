class UpdateStatus {
  UpdateStatus._(
    this.state,
    this.finishedAt,
    this.generatedAt,
    this.total,
    this.previous,
    this.added,
    this.ids,
    this.names,
    this.failedSources,
    this.error,
  );
  final String state;
  final String? finishedAt, generatedAt, error;
  final int? total, previous;
  final int added;
  final List<String> ids, names, failedSources;
  bool get failed => state == 'failed' || state == 'rolled_back';
  String get label => switch (state) {
    'ok' => '成功',
    'partial' => '部分来源异常',
    'rolled_back' => '失败，已保留上一版',
    'failed' => '失败',
    _ => '未知',
  };

  static UpdateStatus? parse(dynamic json) {
    if (json is! Map || json['status'] is! String) return null;
    List<String> strings(dynamic v) =>
        v is List ? v.whereType<String>().toList() : [];
    int? number(dynamic v) => v is num ? v.toInt() : null;
    String? string(dynamic v) => v is String ? v : null;
    return UpdateStatus._(
      json['status'],
      string(json['finished_at']),
      string(json['data_generated_at']),
      number(json['total_cars']),
      number(json['prev_total_cars']),
      number(json['added_count']) ?? 0,
      strings(json['added_ids']),
      strings(json['added_names']),
      strings(json['failed_sources']),
      string(json['error']),
    );
  }
}
