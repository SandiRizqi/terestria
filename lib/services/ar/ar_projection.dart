import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/painting.dart' show EdgeInsets;

import '../../widgets/map/compass_button.dart' show shortestDelta;

/// Titik ruang AR ke piksel layar; null bila di belakang kamera.
Offset? projectToScreen(double x, double y, double z,
    {required Float64List view, required Float64List projection, required Size size}) {
  final p = _apply(projection, _apply(view, [x, y, z, 1]));
  if (p[3] <= 0.05) return null;
  return Offset((p[0] / p[3] + 1) / 2 * size.width, (1 - p[1] / p[3]) / 2 * size.height);
}

List<double> _apply(Float64List m, List<double> v) =>
    [for (var r = 0; r < 4; r++) m[r] * v[0] + m[r + 4] * v[1] + m[r + 8] * v[2] + m[r + 12] * v[3]];

/// Setengah lebar pandang kamera, derajat.
double halfFieldOfView(Float64List projection) => math.atan(1 / projection[0]) * 180 / math.pi;

enum TurnHint { none, left, right, around }

/// Ke mana HP harus diputar supaya arah [target] masuk layar.
TurnHint turnHint({required double heading, required double target, required double halfView}) {
  final d = shortestDelta(heading, target);
  if (d.abs() <= halfView * 0.9) return TurnHint.none;
  if (d.abs() > 135) return TurnHint.around;
  return d < 0 ? TurnHint.left : TurnHint.right;
}

/// Ujung bawah label untuk objek di [p]. Label digeser ke dalam layar, ke bawah bar status ([padding]),
/// dan pesan setinggi [top], dan keluar dari peta kecil berukuran [inset] di kanan atas, lewat jalan yang terpendek.
Offset placeLabel(Offset p, {required Size label, required Size view, required EdgeInsets padding, double top = 0, Size? inset}) {
  const gap = 8.0, margin = 12.0;
  final half = label.width / 2, min = padding.left + gap + half;
  final x = p.dx.clamp(min, math.max(min, view.width - half - gap)).toDouble();
  final y = math.max(p.dy, padding.top + top + gap + label.height);
  if (inset == null) return Offset(x, y);
  final left = view.width - padding.right - margin - inset.width - gap;
  final bottom = padding.top + margin + inset.height + gap;
  if (x + half <= left || y - label.height >= bottom) return Offset(x, y);
  final beside = left - half, below = bottom + label.height;
  return beside >= min && x - beside < below - y ? Offset(beside, y) : Offset(x, below);
}
