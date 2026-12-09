import 'dart:math' as math;

import '../widgets/map/compass_button.dart' show shortestDelta;

/// Sudut derajat ke rentang [0, 360).
double normalize360(double deg) {
  final m = deg % 360;
  return m < 0 ? m + 360 : m;
}

/// Penghalus sudut melingkar (spec kompas, tasks/spec-locimap-port.md P1 K1): rata-rata eksponensial vektor satuan
/// (sin, cos), jadi 359° dan 1° menghasilkan 0°, bukan 180°.
class AngleSmoother {
  AngleSmoother({this.alpha = 0.3}) : assert(alpha > 0 && alpha <= 1);

  /// Bobot nilai baru (1 = tanpa penghalusan).
  final double alpha;
  double? _x, _y;

  double add(double deg) {
    final r = deg * math.pi / 180;
    final x = math.cos(r), y = math.sin(r);
    _x = _x == null ? x : _x! + alpha * (x - _x!);
    _y = _y == null ? y : _y! + alpha * (y - _y!);
    return normalize360(math.atan2(_y!, _x!) * 180 / math.pi);
  }

  void reset() => _x = _y = null;
}

/// Sudut tampilan yang tidak terpotong di 0/360: tiap nilai baru ditambahkan lewat jalur terpendek,
/// jadi animasi putar 359° → 1° maju 2°, tidak mundur 358°.
double unwrapAngle(double previous, double next) => previous + shortestDelta(previous, next);
