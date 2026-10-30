import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 手动修改的数据：
/// - [fieldOverrides]：对抓取车按字段级别的覆盖（刷新抓取数据时不被覆盖）；
/// - [manualCars]：手动新增的车（完整 car JSON，刷新时保留）。
class ManualData {
  ManualData({Map<String, Map<String, dynamic>>? fieldOverrides, Map<String, Map<String, dynamic>>? manualCars})
      : fieldOverrides = fieldOverrides ?? {},
        manualCars = manualCars ?? {};

  final Map<String, Map<String, dynamic>> fieldOverrides;
  final Map<String, Map<String, dynamic>> manualCars;

  Map<String, dynamic> toJson() => {
        'field_overrides': fieldOverrides,
        'manual_cars': manualCars,
      };

  static ManualData fromJson(Map<String, dynamic> json) {
    Map<String, Map<String, dynamic>> toMap(Object? v) {
      final result = <String, Map<String, dynamic>>{};
      (v as Map<String, dynamic>?)?.forEach((k, val) {
        if (val is Map<String, dynamic>) result[k] = val;
      });
      return result;
    }

    return ManualData(
      fieldOverrides: toMap(json['field_overrides']),
      manualCars: toMap(json['manual_cars']),
    );
  }
}

/// 本地设置与手动修改存储（shared_preferences）。
class SettingsStore {
  SettingsStore({SharedPreferences? prefs}) : _prefsOverride = prefs;

  /// 默认数据地址：serve.sh 在 Mac 上启动的局域网服务。
  static const defaultDataUrl = 'http://192.168.29.119:8787/cars.json';

  static const _kDataUrl = 'data_url';
  static const _kManual = 'manual_data';

  final SharedPreferences? _prefsOverride;

  Future<SharedPreferences> get _prefs =>
      _prefsOverride != null
          ? Future.value(_prefsOverride)
          : SharedPreferences.getInstance();

  Future<String> dataUrl() async {
    final prefs = await _prefs;
    return prefs.getString(_kDataUrl) ?? defaultDataUrl;
  }

  Future<void> setDataUrl(String url) async {
    final prefs = await _prefs;
    await prefs.setString(_kDataUrl, url.trim());
  }

  Future<ManualData> loadManual() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_kManual);
    if (raw == null || raw.isEmpty) return ManualData();
    try {
      return ManualData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return ManualData();
    }
  }

  Future<void> saveManual(ManualData data) async {
    final prefs = await _prefs;
    await prefs.setString(_kManual, jsonEncode(data.toJson()));
  }
}
