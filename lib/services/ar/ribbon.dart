import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'ar_mesh.dart';

/// Pita rebah di tanah sepanjang [path] (tasks/spec-ar-view.md (LociMap), `ar-route`). Memudar sepanjang
/// [fadeMeters] terakhir; tiap potongan [chunkMeters] punya satu warna. [center]: geseran pita ke kiri
/// jalur (negatif = kanan), untuk garis tepi.
List<ArMesh> buildRibbon(
  List<GroundPoint> path, {
  required double width,
  required Color color,
  double center = 0,
  double fadeMeters = 20,
  double chunkMeters = 4,
}) {
  final corners = <GroundPoint>[];
  for (final p in path) {
    if (corners.isEmpty || _distance(corners.last, p) > 0.01) corners.add(p);
  }
  if (corners.length < 2) return const [];

  final lengths = [for (var i = 1; i < corners.length; i++) _distance(corners[i - 1], corners[i])];
  final total = lengths.fold(0.0, (a, b) => a + b);

  final meshes = <ArMesh>[];
  var start = 0.0;
  for (var i = 0; i < lengths.length; i++) {
    final a = corners[i], b = corners[i + 1];
    final (ax, ay) = _edgeOffset(corners, i, i);
    final (bx, by) = _edgeOffset(corners, i, i + 1);
    final l = center + width / 2, r = center - width / 2;
    // Tepi kiri dan kanan dipotong bersama, jadi potongan bersebelahan memakai titik yang sama.
    final parts = math.max(1, (lengths[i] / chunkMeters).ceil());
    for (var k = 0; k < parts; k++) {
      final t0 = k / parts, t1 = (k + 1) / parts;
      final middle = start + lengths[i] * (t0 + t1) / 2;
      final alpha = fadeMeters <= 0 ? 1.0 : ((total - middle) / fadeMeters).clamp(0.0, 1.0);
      final left0 = _lerp(a.east + ax * l, a.north + ay * l, b.east + bx * l, b.north + by * l, t0);
      final left1 = _lerp(a.east + ax * l, a.north + ay * l, b.east + bx * l, b.north + by * l, t1);
      final right0 = _lerp(a.east + ax * r, a.north + ay * r, b.east + bx * r, b.north + by * r, t0);
      final right1 = _lerp(a.east + ax * r, a.north + ay * r, b.east + bx * r, b.north + by * r, t1);
      meshes.add(ArMesh(
        positions: Float32List.fromList([
          left0.$1, 0, -left0.$2, //
          right0.$1, 0, -right0.$2,
          right1.$1, 0, -right1.$2,
          left1.$1, 0, -left1.$2,
        ]),
        indices: Int32List.fromList(const [0, 1, 2, 0, 2, 3]),
        color: color.withValues(alpha: color.a * alpha),
      ));
    }
    start += lengths[i];
  }
  return meshes;
}

double _distance(GroundPoint a, GroundPoint b) =>
    math.sqrt(math.pow(b.east - a.east, 2) + math.pow(b.north - a.north, 2));

(double, double) _lerp(double x0, double y0, double x1, double y1, double t) =>
    (x0 + (x1 - x0) * t, y0 + (y1 - y0) * t);

/// Geseran ke kiri per meter dari garis tengah, di titik [i] untuk ruas [segment]. Di belokan mengikuti garis bagi sudut, jadi dua
/// ruas bertemu tanpa celah. Belokan lebih tajam dari 120° memakai ujung tegak lurus ruasnya sendiri:
/// garis bagi di sana membuat pita terpuntir.
(double, double) _edgeOffset(List<GroundPoint> p, int segment, int i) {
  (double, double) left(int s) {
    final d = _distance(p[s], p[s + 1]);
    return (-(p[s + 1].north - p[s].north) / d, (p[s + 1].east - p[s].east) / d);
  }

  final own = left(segment);
  if (i == 0 || i == p.length - 1) return own;
  final other = left(i == segment ? segment - 1 : segment + 1);
  final mx = own.$1 + other.$1, my = own.$2 + other.$2;
  final len = math.sqrt(mx * mx + my * my);
  final cos = len / 2; // cosinus setengah sudut belok
  if (cos < 0.5) return own;
  return (mx / len / cos, my / len / cos);
}
