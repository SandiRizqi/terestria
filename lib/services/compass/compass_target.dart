import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../models/geo_data_model.dart';
import '../../models/project_model.dart';
import '../../utils/angles.dart';
import '../../utils/record_title.dart';
import '../../widgets/map/compass_button.dart' show shortestDelta;
import '../../widgets/map/tools/measure_math.dart';

/// Tujuan kompas (spec kompas, tasks/spec-locimap-port.md P1 K4): satu titik yang diketik, atau geometri record.
class CompassTarget {
  const CompassTarget({required this.label, required this.points, this.recordId, this.closed = false});

  final String label;

  /// Titik geometri; satu titik untuk koordinat atau record point.
  final List<LatLng> points;

  /// Record asal; null untuk koordinat yang diketik.
  final String? recordId;

  /// Poligon (sisi terakhir kembali ke titik pertama).
  final bool closed;
}

/// Tujuan dari record [data] (geometri lengkap); poligon menutup sisinya. Null bila tanpa titik.
CompassTarget? compassTargetFor(GeoData data, Project project) => data.points.isEmpty
    ? null
    : CompassTarget(
      label: recordTitle(data, project),
      points: [for (final p in data.points) LatLng(p.latitude, p.longitude)],
      recordId: data.id,
      closed: project.geometryType == GeometryType.polygon,
    );

/// Tujuan tetap selama sesi app, untuk sheet dan layar menu (spec K4).
class CompassTargetStore {
  static final ValueNotifier<CompassTarget?> current = ValueNotifier(null);
}

/// Titik terdekat dari [from] pada [target]. Line/polygon: titik terdekat pada sisi-sisinya,
/// dihitung di bidang lokal (akurat untuk jarak lapangan).
LatLng nearestPoint(LatLng from, CompassTarget target) {
  final pts = target.points;
  if (pts.length == 1) return pts.first;
  final cosLat = math.cos(from.latitude * math.pi / 180);
  math.Point<double> xy(LatLng p) =>
      math.Point((p.longitude - from.longitude) * cosLat, p.latitude - from.latitude);
  LatLng back(math.Point<double> p) => LatLng(p.y + from.latitude, p.x / cosLat + from.longitude);

  final segments = [
    for (var i = 0; i + 1 < pts.length; i++) (pts[i], pts[i + 1]),
    if (target.closed && pts.length > 2) (pts.last, pts.first),
  ];
  math.Point<double>? best;
  var bestD = double.infinity;
  for (final (a, b) in segments) {
    final pa = xy(a), pb = xy(b);
    final ab = pb - pa;
    final len2 = ab.x * ab.x + ab.y * ab.y;
    final t = len2 == 0 ? 0.0 : ((-pa.x * ab.x - pa.y * ab.y) / len2).clamp(0.0, 1.0);
    final p = math.Point(pa.x + ab.x * t, pa.y + ab.y * t);
    final d = p.x * p.x + p.y * p.y;
    if (d < bestD) {
      bestD = d;
      best = p;
    }
  }
  return best == null ? pts.first : back(best);
}

/// Jarak (m) dan azimuth ke tujuan terhadap utara sejati.
({double distance, double bearingTrue, LatLng point}) targetFrom(LatLng from, CompassTarget target) {
  final p = nearestPoint(from, target);
  return (
    distance: haversineMeters(from.latitude, from.longitude, p.latitude, p.longitude),
    bearingTrue: normalize360(initialBearingDeg(from.latitude, from.longitude, p.latitude, p.longitude)),
    point: p,
  );
}

/// Petunjuk belok dari arah hadap ke azimuth tujuan (acuan yang sama).
String turnText(double heading, double bearing) {
  final d = shortestDelta(heading, bearing);
  if (d.abs() <= 3) return 'Straight ahead';
  return 'Turn ${d.abs().round()}° ${d > 0 ? 'right' : 'left'}';
}

/// Satu sudut dari teks: desimal ("-6.3"), derajat-menit ("S 6° 18.089′", "6 18.089 S"), atau
/// derajat-menit-detik ("S 6° 18′ 05.3″"). [negative] = huruf belahan negatif (S atau W).
double? parseAngle(String text, {required String negative, required String positive}) {
  var t = text.trim().toUpperCase().replaceAll('−', '-').replaceAll(',', '.');
  if (t.isEmpty) return null;
  var sign = 1.0;
  final letters = RegExp('[$negative$positive]').allMatches(t).toList();
  if (letters.length > 1) return null;
  if (letters.length == 1) {
    if (letters.first.group(0) == negative) sign = -1;
    t = t.replaceAll(RegExp('[$negative$positive]'), ' ');
  }
  final nums = RegExp(r'-?\d+(?:\.\d+)?').allMatches(t).map((m) => double.parse(m.group(0)!)).toList();
  if (nums.isEmpty || nums.length > 3) return null;
  if (RegExp(r'[^0-9.\-\s°′″\x27"]').hasMatch(t)) return null;
  if (nums.first < 0) {
    sign = -sign;
    nums[0] = -nums[0];
  }
  if (nums.skip(1).any((v) => v < 0 || v >= 60)) return null;
  final value = nums[0] + (nums.length > 1 ? nums[1] / 60 : 0) + (nums.length > 2 ? nums[2] / 3600 : 0);
  return sign * value;
}
