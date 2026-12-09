import 'dart:math' as math;

import 'motion_source.dart';

/// Kemiringan HP dari vektor gravitasi accelerometer (spec kompas, tasks/spec-locimap-port.md P1 K6), konvensi Android
/// (`sensors_plus` menyamakan iOS): HP rata layar ke atas → z ≈ +9,8; ujung atas diangkat → y positif.
class Tilt {
  const Tilt({required this.angle, required this.rollDeg});

  /// Sudut sumbu panjang HP dari bidang datar (derajat, ujung atas naik = positif). Letakkan sisi
  /// panjang HP di lereng, atau bidik sepanjang sisi panjang ke puncak objek.
  final double angle;

  /// Miring kiri-kanan (derajat), untuk gelembung saat HP diletakkan rata.
  final double rollDeg;

  static Tilt? fromGravity(Vec3 g, {double zeroOffset = 0}) {
    final len = g.length;
    if (len < 1) return null; // jatuh bebas / data rusak
    final pitch = math.asin((g.y / len).clamp(-1.0, 1.0)) * 180 / math.pi;
    final roll = math.asin((g.x / len).clamp(-1.0, 1.0)) * 180 / math.pi;
    return Tilt(angle: pitch - zeroOffset, rollDeg: roll);
  }

  /// Persen lereng (tan × 100); null mendekati tegak lurus.
  double? get percent => angle.abs() >= 89.5 ? null : math.tan(angle * math.pi / 180) * 100;

  String get text => '${angle.toStringAsFixed(1)}°${percent == null ? '' : ' (${percent!.round()}%)'}';
}
