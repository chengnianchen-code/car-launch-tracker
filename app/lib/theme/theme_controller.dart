import 'dart:async';

import 'package:flutter/material.dart';

import '../app_clock.dart';
import '../repository/settings_store.dart';
import 'sun_calculator.dart';

enum AppThemeMode { auto, light, dark }

class ThemeController extends ChangeNotifier {
  ThemeController(
    this.settings, {
    DateTime Function()? clock,
    this.enableTimer = true,
  }) : clock = clock ?? AppClock.now {
    reEvaluate();
  }
  final SettingsStore settings;
  final DateTime Function() clock;
  final bool enableTimer;
  AppThemeMode mode = AppThemeMode.auto;
  late Brightness brightness;
  Timer? _timer;
  bool _disposed = false;
  int _revision = 0;

  Future<void> load() async {
    final revision = _revision;
    final value = await settings.themeMode();
    if (_disposed || revision != _revision) return;
    final restored =
        AppThemeMode.values.where((m) => m.name == value).firstOrNull ??
        AppThemeMode.auto;
    if (mode == restored) return;
    mode = restored;
    reEvaluate();
  }

  Future<void> setMode(AppThemeMode value) async {
    _revision++;
    mode = value;
    reEvaluate();
    await settings.setThemeMode(value.name);
  }

  void reEvaluate() {
    _timer?.cancel();
    final now = clock();
    brightness = switch (mode) {
      AppThemeMode.light => Brightness.light,
      AppThemeMode.dark => Brightness.dark,
      AppThemeMode.auto =>
        isDaytimeInBeijing(now) ? Brightness.light : Brightness.dark,
    };
    if (enableTimer && mode == AppThemeMode.auto) {
      final delay =
          nextTransitionAfter(now).difference(now) + const Duration(seconds: 1);
      _timer = Timer(
        Duration(milliseconds: delay.inMilliseconds.clamp(1000, 43200000)),
        reEvaluate,
      );
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
