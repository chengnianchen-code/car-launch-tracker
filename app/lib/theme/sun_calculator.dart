import 'dart:math' as math;

const _offset = Duration(hours: 8);

DateTime beijingDateOf(DateTime instant) {
  final local = instant.toUtc().add(_offset);
  return DateTime.utc(local.year, local.month, local.day);
}

String formatBeijingHm(DateTime instant) {
  final local = instant.toUtc().add(_offset + const Duration(seconds: 30));
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

class SunTimes {
  const SunTimes(this.sunriseUtc, this.sunsetUtc);
  final DateTime sunriseUtc, sunsetUtc;
}

double _rad(double degrees) => degrees * math.pi / 180;
double _deg(double radians) => radians * 180 / math.pi;

/// NOAA 儒略世纪公式。date 的年月日代表北京日历日。
SunTimes sunTimes(DateTime date) {
  final noon = DateTime.utc(date.year, date.month, date.day, 4);
  final jd =
      noon.millisecondsSinceEpoch / Duration.millisecondsPerDay + 2440587.5;
  final t = (jd - 2451545) / 36525;
  final longitude = (280.46646 + t * (36000.76983 + t * .0003032)) % 360;
  final l = _rad(longitude);
  final m = _rad(357.52911 + t * (35999.05029 - .0001537 * t));
  final e = .016708634 - t * (.000042037 + .0000001267 * t);
  final center =
      math.sin(m) * (1.914602 - t * (.004817 + .000014 * t)) +
      math.sin(2 * m) * (.019993 - .000101 * t) +
      math.sin(3 * m) * .000289;
  final omega = _rad(125.04 - 1934.136 * t);
  final apparent = _rad(longitude + center - .00569 - .00478 * math.sin(omega));
  final obliq = _rad(
    23 +
        (26 + (21.448 - t * (46.815 + t * (.00059 - .001813 * t))) / 60) / 60 +
        .00256 * math.cos(omega),
  );
  final decl = math.asin(math.sin(obliq) * math.sin(apparent));
  final y = math.pow(math.tan(obliq / 2), 2).toDouble();
  final eq =
      4 *
      _deg(
        y * math.sin(2 * l) -
            2 * e * math.sin(m) +
            4 * e * y * math.sin(m) * math.cos(2 * l) -
            .5 * y * y * math.sin(4 * l) -
            1.25 * e * e * math.sin(2 * m),
      );
  final lat = _rad(39.9042);
  final ha = _deg(
    math.acos(
      (math.cos(_rad(90.833)) / (math.cos(lat) * math.cos(decl)) -
              math.tan(lat) * math.tan(decl))
          .clamp(-1, 1),
    ),
  );
  final solarNoon = 720 - 4 * 116.4074 - eq + 480;
  final midnight = noon.subtract(const Duration(hours: 12));
  DateTime instant(double minutes) =>
      midnight.add(Duration(seconds: (minutes * 60).round()));
  return SunTimes(instant(solarNoon - 4 * ha), instant(solarNoon + 4 * ha));
}

bool isDaytimeInBeijing(DateTime instant) {
  final times = sunTimes(beijingDateOf(instant));
  return !instant.isBefore(times.sunriseUtc) &&
      instant.isBefore(times.sunsetUtc);
}

DateTime nextTransitionAfter(DateTime now) {
  final date = beijingDateOf(now);
  final times = sunTimes(date);
  if (now.isBefore(times.sunriseUtc)) return times.sunriseUtc;
  if (now.isBefore(times.sunsetUtc)) return times.sunsetUtc;
  return sunTimes(date.add(const Duration(days: 1))).sunriseUtc;
}
