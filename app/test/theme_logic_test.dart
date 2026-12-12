import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/theme/sun_calculator.dart';
import 'package:car_launch_tracker/theme/theme_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final (date, rise, set) in [
    ('2026-12-12', 446, 1010),
    ('2026-06-21', 286, 1186),
    ('2026-12-22', 453, 1013),
    ('2026-03-20', 378, 1106),
    ('2026-09-23', 363, 1091),
    ('2026-12-31', 456, 1019),
    ('2027-01-01', 456, 1020),
    ('2028-02-29', 409, 1085),
  ]) {
    test('北京日出日落 $date', () {
      final day = DateTime.parse('${date}T00:00:00Z');
      final times = sunTimes(day);
      double minutes(DateTime utc) =>
          utc.difference(day.subtract(const Duration(hours: 8))).inSeconds / 60;
      expect(minutes(times.sunriseUtc), closeTo(rise, 2));
      expect(minutes(times.sunsetUtc), closeTo(set, 2));
    });
  }
  test('昼夜边界、跨年和闰日', () {
    final t = sunTimes(DateTime.utc(2026, 12, 12));
    const second = Duration(seconds: 1);
    for (final instant in [
      t.sunriseUtc,
      t.sunsetUtc.subtract(second),
      DateTime.utc(2026, 12, 12, 4),
      DateTime.utc(2026, 12, 11, 23, 27),
    ]) {
      expect(isDaytimeInBeijing(instant), true);
    }
    for (final instant in [
      t.sunriseUtc.subtract(second),
      t.sunsetUtc,
      DateTime.utc(2026, 12, 11, 16),
      DateTime.utc(2026, 12, 12, 15, 59, 59),
      DateTime.utc(2026, 12, 11, 23, 25),
    ]) {
      expect(isDaytimeInBeijing(instant), false);
    }
    for (final day in [DateTime.utc(2027, 1, 1), DateTime.utc(2028, 2, 29)]) {
      expect(
        nextTransitionAfter(day.subtract(const Duration(hours: 12))),
        sunTimes(day).sunriseUtc,
      );
    }
    Duration daylight(int month, int day) {
      final t = sunTimes(DateTime.utc(2026, month, day));
      return t.sunsetUtc.difference(t.sunriseUtc);
    }

    expect(
      daylight(6, 21) - daylight(12, 22),
      greaterThan(const Duration(hours: 5)),
    );
  });
  test('手动覆盖与偏好往返', () async {
    for (final initial in [null, '无效']) {
      SharedPreferences.setMockInitialValues({
        'theme_mode': ?initial,
      });
      var now = DateTime.utc(2026, 12, 12, 4);
      ThemeController create() => ThemeController(
        SettingsStore(),
        clock: () => now,
        enableTimer: false,
      );
      final c = create();
      await c.load();
      expect(c.mode, AppThemeMode.auto);
      for (final mode in [
        AppThemeMode.dark,
        AppThemeMode.light,
        AppThemeMode.auto,
      ]) {
        if (mode == AppThemeMode.light) now = DateTime.utc(2026, 12, 12, 14);
        await c.setMode(mode);
        final restored = create();
        await restored.load();
        expect(restored.mode, mode);
        expect(
          c.brightness,
          mode == AppThemeMode.light ? Brightness.light : Brightness.dark,
        );
        expect(restored.brightness, c.brightness);
        restored.dispose();
      }
      c.dispose();
    }
  });
  testWidgets('定时跨日落及前台重评，释放定时器', (tester) async {
    final sunset = sunTimes(DateTime.utc(2026, 12, 12)).sunsetUtc;
    var now = sunset.subtract(const Duration(seconds: 2));
    final c = ThemeController(SettingsStore(), clock: () => now);
    int calls = 0;
    c.addListener(() => calls++);
    expect(c.brightness, Brightness.light);
    now = sunset;
    await tester.pump(const Duration(seconds: 3));
    expect(c.brightness, Brightness.dark);
    expect(calls, 1);
    now = nextTransitionAfter(now);
    c.reEvaluate();
    expect(c.brightness, Brightness.light);
    c.dispose();
  });
}
