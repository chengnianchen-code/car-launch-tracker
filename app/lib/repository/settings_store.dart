import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// 手动修改的数据：
/// - [fieldOverrides]：对抓取车按字段级别的覆盖（刷新抓取数据时不被覆盖）；
/// - [manualCars]：手动新增的车（完整 car JSON，刷新时保留）。
class ManualData {
  ManualData({
    Map<String, Map<String, dynamic>>? fieldOverrides,
    Map<String, Map<String, dynamic>>? manualCars,
  }) : fieldOverrides = fieldOverrides ?? {},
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

  static const _repo = 'chengnianchen-code/car-launch-tracker';
  static const defaultDataUrl = 'https://cdn.jsdelivr.net/gh/$_repo@data';
  static const defaultPublicServers = [
    defaultDataUrl,
    'https://fastly.jsdelivr.net/gh/$_repo@data',
    'https://gcore.jsdelivr.net/gh/$_repo@data',
    'https://raw.githubusercontent.com/$_repo/data',
  ];
  static const _migrated = 'public_servers_migrated';
  static const _legacy = {
    'http://192.168.29.120:8787',
    'http://192.168.29.119:8787',
    'http://macbook-air-3.local:8787',
  };

  static const _kDataUrl = 'data_url';
  static const _kManual = 'manual_data';
  static const _kLastGood = 'last_good';
  static const _kClosedMiitBatch = 'closed_miit_batch';

  final SharedPreferences? _prefsOverride;

  Future<SharedPreferences> get _prefs => _prefsOverride != null
      ? Future.value(_prefsOverride)
      : SharedPreferences.getInstance();

  // 只迁移一次，之后仍可主动填回原来的调试地址。
  Future<SharedPreferences> _serverPrefs() async {
    final prefs = await _prefs;
    if (prefs.getBool(_migrated) != true) {
      for (final key in [_kDataUrl, _kLastGood]) {
        final url = normalizeServer(prefs.getString(key) ?? '');
        if (_legacy.contains(url)) await prefs.remove(key);
      }
      await prefs.setBool(_migrated, true);
    }
    return prefs;
  }

  Future<String> dataUrl() async {
    final prefs = await _serverPrefs();
    return normalizeServer(prefs.getString(_kDataUrl) ?? defaultDataUrl);
  }

  Future<String?> themeMode() async =>
      (await _prefs).get("theme_mode")?.toString();
  Future<void> setThemeMode(String mode) async =>
      (await _prefs).setString("theme_mode", mode);

  Future<String?> lastGood() async =>
      (await _serverPrefs()).getString(_kLastGood);
  Future<void> setLastGood(String value) async =>
      (await _serverPrefs()).setString(_kLastGood, normalizeServer(value));
  Future<int?> closedMiitBatch() async =>
      (await _prefs).getInt(_kClosedMiitBatch);
  Future<void> setClosedMiitBatch(int batch) async =>
      (await _prefs).setInt(_kClosedMiitBatch, batch);

  static String normalizeServer(String value) {
    final root = value
        .trim()
        .split(RegExp(r'[?#]'))
        .first
        .replaceFirst(RegExp(r'/+$'), '')
        .replaceFirst(RegExp(r'/(cars|status)\.json$'), '')
        .replaceFirst(RegExp(r'/+$'), '');
    return Uri.tryParse(root)?.toString() ?? root;
  }

  static bool isValidServer(String value) {
    final uri = Uri.tryParse(normalizeServer(value));
    return uri != null &&
        ['http', 'https'].contains(uri.scheme) &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.host.contains('%') &&
        uri.port > 0 &&
        uri.port <= 65535;
  }

  static bool isLan(String? server) {
    if (server == null || !isValidServer(server)) return false;
    final host = Uri.parse(server).host;
    if (host.endsWith('.local') || host == 'localhost') return true;
    final ip = InternetAddress.tryParse(host);
    if (ip == null) return false;
    final bytes = ip.rawAddress;
    if (ip.isLoopback || ip.isLinkLocal) return true;
    if (ip.type == InternetAddressType.IPv6) return bytes.first & 0xfe == 0xfc;
    return bytes[0] == 10 ||
        (bytes[0] == 192 && bytes[1] == 168) ||
        (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31);
  }

  static List<String> candidateServers({String? lastGood, String? customUrl}) {
    final custom = normalizeServer(customUrl ?? '');
    final last = normalizeServer(lastGood ?? '');
    final hasCustom =
        isValidServer(custom) && !defaultPublicServers.contains(custom);
    return <String>{
      if (hasCustom) custom,
      if (defaultPublicServers.contains(last) ||
          (hasCustom && isValidServer(last)))
        last,
      ...defaultPublicServers,
    }.toList();
  }

  Future<void> setDataUrl(String url) async {
    final prefs = await _serverPrefs();
    final server = normalizeServer(url);
    await prefs.setString(_kDataUrl, server);
    if (server == defaultDataUrl) await prefs.remove(_kLastGood);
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
