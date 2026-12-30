import 'dart:math' as math;

import '../../models/geo_data_model.dart';
import '../project_rules.dart' show gpsAccuracy;

/// Rata-rata posisi GPS HP biasa untuk satu titik. Gunanya menahan fix yang meloncat; galat yang
/// arahnya tetap (pantulan sinyal, atmosfer) tidak hilang, jadi akurasinya tidak diperkecil.

/// Di atas kecepatan tengah ini (km/h) surveyor dianggap berjalan, bukan diam.
const double movingSpeedKmh = 2;

/// Jarak antar permintaan posisi.
const Duration phoneFixInterval = Duration(seconds: 1);

/// Kumpulkan fix dari [read] selama [window], atau sampai [stop] selesai.
Future<List<GeoPoint>> collectPhoneFixes(
    {required Future<GeoPoint?> Function() read,
    required Duration window,
    required Future<void> stop}) async {
  final fixes = <GeoPoint>[];
  var done = false;
  final end = Future.any([Future<void>.delayed(window), stop]).then((_) => done = true);
  while (!done) {
    final fix = await Future.any<GeoPoint?>([read(), end.then((_) => null)]);
    if (fix != null) fixes.add(fix);
    if (!done) await Future.any<void>([Future<void>.delayed(phoneFixInterval), end]);
  }
  return fixes;
}

/// Surveyor bergerak selama [fixes] dikumpulkan? Tanpa data kecepatan dianggap diam.
bool movedWhileAveraging(List<GeoPoint> fixes) {
  final speeds = [for (final p in fixes) if (p.speed case final s?) s];
  return speeds.length >= 3 && _median(speeds) > movingSpeedKmh;
}

/// Rata-rata berbobot akurasi (1/akurasi²) tanpa fix yang jauh dari yang lain; null bila tidak
/// ada fix yang bisa dipakai. Fix yang sama (waktu sama) dihitung sekali.
GeoPoint? averagePhoneFixes(List<GeoPoint> fixes) {
  final usable = {
    for (final p in fixes)
      if (gpsAccuracy(p) != null) p.timestamp: p,
  }.values.toList();
  if (usable.length < 2) return usable.firstOrNull;

  const mPerDegLat = 111320.0;
  final lat0 = usable.first.latitude, lon0 = usable.first.longitude;
  final mPerDegLon = mPerDegLat * math.cos(lat0 * math.pi / 180);
  double north(GeoPoint p) => (p.latitude - lat0) * mPerDegLat;
  double east(GeoPoint p) => (p.longitude - lon0) * mPerDegLon;

  final midN = _median(usable.map(north).toList()), midE = _median(usable.map(east).toList());
  double off(GeoPoint p) =>
      math.sqrt(math.pow(north(p) - midN, 2) + math.pow(east(p) - midE, 2));
  final limit = math.max(3 * _median(usable.map(off).toList()), 2.0);
  final kept = usable.where((p) => off(p) <= limit).toList();

  var weights = 0.0, n = 0.0, e = 0.0, acc2 = 0.0;
  for (final p in kept) {
    final a = gpsAccuracy(p)!, w = 1 / (a * a);
    weights += w;
    n += w * north(p);
    e += w * east(p);
    acc2 += a * a;
  }
  n /= weights;
  e /= weights;
  double sd(double Function(GeoPoint) axis, double mean) => math.sqrt(
      kept.map((p) => math.pow(axis(p) - mean, 2)).reduce((a, b) => a + b) / kept.length);
  double round(double v, int digits) => double.parse(v.toStringAsFixed(digits));
  final altitudes = [for (final p in kept) if (p.altitude case final a?) a];
  return GeoPoint(
    latitude: round(lat0 + n / mPerDegLat, 7),
    longitude: round(lon0 + e / mPerDegLon, 7),
    altitude: altitudes.isEmpty ? null : _median(altitudes),
    accuracy: math.sqrt(acc2 / kept.length),
    timestamp: kept.last.timestamp,
    samples: kept.length,
    sdNorth: round(sd(north, n), 3),
    sdEast: round(sd(east, e), 3),
  );
}

double _median(List<double> values) {
  final v = [...values]..sort();
  final mid = v.length ~/ 2;
  return v.length.isOdd ? v[mid] : (v[mid - 1] + v[mid]) / 2;
}
