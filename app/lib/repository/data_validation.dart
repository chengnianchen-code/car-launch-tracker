import 'dart:convert';

import '../models/car.dart';
import '../models/update_status.dart';

// DateTime.tryParse 会把 2 月 30 日等越界日期顺延，不能直接用于验收。
bool validTimestamp(Object? value) {
  if (value is! String || DateTime.tryParse(value) == null) return false;
  final parts = RegExp(
    r'^(\d{4})-(\d\d)-(\d\d)[T ]([01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:[.,]\d+)?)?(?:Z|[+-](?:[01]\d|2[0-3]):?[0-5]\d)?$',
  ).firstMatch(value);
  if (parts == null) return false;
  final year = int.parse(parts[1]!);
  final month = int.parse(parts[2]!);
  final day = int.parse(parts[3]!);
  return month >= 1 &&
      month <= 12 &&
      day >= 1 &&
      day <= DateTime.utc(year, month + 1, 0).day;
}

Map<String, dynamic> _object(String body) {
  try {
    final obj = jsonDecode(body);
    if (obj is Map<String, dynamic>) return obj;
  } on FormatException {
    throw const FormatException('JSON 解析失败');
  }
  throw const FormatException('JSON 顶层必须是对象');
}

CarsData validateCars(String body) {
  final obj = _object(body);
  final version = obj['schema_version'];
  if (obj.containsKey('schema_version') && (version is! int || version < 4)) {
    throw const FormatException('数据版本不兼容，schema_version 应为不小于 4 的整数');
  }
  final schema = version as int? ?? 4;
  try {
    if (!validTimestamp(obj['generated_at'])) {
      throw const FormatException('数据生成时间无效');
    }
    if (obj['cars'] is! List || (obj['cars'] as List).isEmpty) {
      throw const FormatException('车辆列表为空或格式错误');
    }
    final data = CarsData.fromJson(obj);
    // v4 及更早的无版本快照还没有审核字段，显式拒绝的车始终不展示。
    final visible = data.cars
        .where(
          (c) =>
              c.id.trim().isNotEmpty &&
              c.name.trim().isNotEmpty &&
              (c.verificationStatus == 'verified' ||
                  (schema == 4 && c.verificationStatus == null)),
        )
        .toList();
    if (visible.isEmpty) throw const FormatException('没有有效的已核实车辆');
    return CarsData(
      schemaVersion: data.schemaVersion,
      generatedAt: data.generatedAt,
      cars: visible,
      sources: data.sources,
      miitBatches: data.miitBatches,
    );
  } catch (e) {
    if (schema > 5) throw const FormatException('数据版本不兼容，请更新 App');
    if (e is FormatException) rethrow;
    throw const FormatException('车辆字段格式错误');
  }
}

Map<String, dynamic> validateStatus(String body, String? generatedAt) {
  final status = _object(body);
  final update = UpdateStatus.parse(status['last_update']);
  if ((status.containsKey('checked_at') &&
          !validTimestamp(status['checked_at'])) ||
      (status.containsKey('last_update') &&
          !const {
            'ok',
            'partial',
            'failed',
            'rolled_back',
          }.contains(update?.state)) ||
      (update == null &&
          status['checked_at'] == null &&
          status['miit_pending'] is! Map)) {
    throw const FormatException('巡检记录格式错误');
  }
  if (update?.generatedAt != null && update!.generatedAt != generatedAt) {
    throw const FormatException('巡检记录与车辆数据版本不一致');
  }
  return status;
}
