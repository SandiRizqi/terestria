import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../../theme/app_theme.dart';
import 'ar_alignment.dart';
import 'ar_mesh.dart';
import 'ribbon.dart';

/// Rute dalam meter lokal, dengan jarak tempuh di tiap titik.
class RoutePath {
  RoutePath(this.points) : along = _measure(points);

  final List<GroundPoint> points;

  /// Jarak dari awal rute ke tiap titik.
  final List<double> along;

  double get length => along.isEmpty ? 0 : along.last;

  static List<double> _measure(List<GroundPoint> p) {
    final out = <double>[];
    for (var i = 0; i < p.length; i++) {
      out.add(i == 0 ? 0 : out.last + groundDistance(p[i - 1], p[i]));
    }
    return out;
  }

  /// Titik rute terdekat. [near]: jarak tempuh sebelumnya, supaya rute yang melewati jalan yang sama dua
  /// kali tidak melompat ke bagian lain selama user masih di dekat bagian ini.
  ({GroundPoint point, double along, double distance})? nearest(GroundPoint p, {double? near}) {
    ({GroundPoint point, double along, double distance})? search(double from, double to) {
      ({GroundPoint point, double along, double distance})? best;
      for (var i = 1; i < points.length; i++) {
        if (along[i] < from || along[i - 1] > to) continue;
        final a = points[i - 1], b = points[i], length = along[i] - along[i - 1];
        if (length == 0) continue;
        final t = (((p.east - a.east) * (b.east - a.east) + (p.north - a.north) * (b.north - a.north)) /
                (length * length))
            .clamp(math.max(0.0, (from - along[i - 1]) / length), math.min(1.0, (to - along[i - 1]) / length));
        final q = GroundPoint(a.east + (b.east - a.east) * t, a.north + (b.north - a.north) * t);
        final d = groundDistance(p, q);
        if (best == null || d < best.distance) best = (point: q, along: along[i - 1] + length * t, distance: d);
      }
      return best;
    }

    if (near != null) {
      final local = search(near - 30, near + 50);
      if (local != null && local.distance < 15) return local;
    }
    return search(0, length);
  }

  GroundPoint pointAt(double distance) {
    final d = distance.clamp(0.0, length);
    for (var i = 1; i < points.length; i++) {
      if (along[i] < d) continue;
      final span = along[i] - along[i - 1];
      final t = span == 0 ? 0.0 : (d - along[i - 1]) / span;
      final a = points[i - 1], b = points[i];
      return GroundPoint(a.east + (b.east - a.east) * t, a.north + (b.north - a.north) * t);
    }
    return points.last;
  }

  /// Bagian rute antara dua jarak tempuh, termasuk semua belokan di antaranya.
  List<GroundPoint> section(double from, double to) {
    if (points.length < 2) return const [];
    final a = from.clamp(0.0, length), b = to.clamp(0.0, length);
    if (b <= a) return const [];
    return [
      pointAt(a),
      for (var i = 0; i < points.length; i++)
        if (along[i] > a && along[i] < b) points[i],
      pointAt(b),
    ];
  }
}

const routeAheadMeters = 60.0;
const _chevronSpacing = 5.0, _chevronReach = 42.0;

/// Garis rute di atas jalan: pita [color] tembus pandang supaya lubang dan batu tetap terlihat, tepi putih supaya terbaca di aspal gelap maupun tanah
/// terang, dan panah arah tiap 5 m. Panah diam di tempatnya di rute, tidak ikut bergeser dengan user.
List<ArMesh> buildRouteScene(RoutePath route, double along, {required Color color}) {
  final path = route.section(along - 2, along + routeAheadMeters);
  const width = 1.2, edge = 0.08, white = AppTheme.textLight;
  const offset = (width + edge) / 2;
  return mergeByColor([
    ...buildRibbon(path, width: width, color: color.withValues(alpha: 0.6)),
    ...buildRibbon(path, width: edge, center: offset, color: white),
    ...buildRibbon(path, width: edge, center: -offset, color: white),
    for (var d = (math.max(0, along - 2) / _chevronSpacing).ceil() * _chevronSpacing;
        d < math.min(along + _chevronReach, route.length - 1);
        d += _chevronSpacing)
      if (d >= 1) _chevron(route, d),
  ]);
}

/// Panah ">" rebah di tanah pada jarak tempuh [d], sedikit di atas pita.
ArMesh _chevron(RoutePath route, double d) {
  final at = route.pointAt(d);
  final azimuth = groundAzimuth(route.pointAt(d - 0.6), route.pointAt(d + 0.6));
  // Bentuk menghadap utara; sisi kanan dan kiri masing-masing satu jajar genjang.
  const half = 0.38, rise = 0.8, thick = 0.4;
  const shape = [
    GroundPoint(0, rise / 2), GroundPoint(0, rise / 2 - thick), //
    GroundPoint(half, -rise / 2 - thick), GroundPoint(half, -rise / 2),
    GroundPoint(-half, -rise / 2 - thick), GroundPoint(-half, -rise / 2),
  ];
  final positions = Float32List(shape.length * 3);
  for (var i = 0; i < shape.length; i++) {
    final p = rotateClockwise(shape[i], azimuth);
    positions[i * 3] = at.east + p.east;
    positions[i * 3 + 1] = 0.03;
    positions[i * 3 + 2] = -(at.north + p.north);
  }
  return ArMesh(
    positions: positions,
    indices: Int32List.fromList(const [0, 1, 2, 0, 2, 3, 0, 5, 4, 0, 4, 1]),
    color: AppTheme.textLight,
  );
}

/// Gabungkan mesh sewarna: jumlah objek di native turun dari puluhan menjadi belasan.
List<ArMesh> mergeByColor(List<ArMesh> meshes) {
  final groups = <int, List<ArMesh>>{};
  for (final m in meshes) {
    (groups[m.color.toARGB32()] ??= []).add(m);
  }
  return [
    for (final group in groups.values)
      if (group.length == 1)
        group.first
      else
        () {
          final positions = <double>[], indices = <int>[];
          for (final m in group) {
            final base = positions.length ~/ 3;
            positions.addAll(m.positions);
            indices.addAll(m.indices.map((i) => i + base));
          }
          return ArMesh(
              positions: Float32List.fromList(positions),
              indices: Int32List.fromList(indices),
              color: group.first.color);
        }(),
  ];
}
