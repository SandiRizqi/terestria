import 'dart:math' as math;

import 'ntrip_sourcetable.dart' show distanceKm;
import 'rtk_solution.dart';

/// Membandingkan posisi Phone RTK dengan posisi GPS HP sendiri.
///
/// Di antara gedung tinggi, koreksi bisa menghasilkan posisi yang jauh meleset
/// walau akurasinya tampak bagus. Posisi chip HP lebih kasar tetapi jarang
/// meleset sejauh itu. Selisih sesaat diabaikan; baru disebut tidak cocok bila
/// berlangsung di sebagian besar [window] terakhir.
class PhoneAgreement {
  PhoneAgreement({this.window = const Duration(seconds: 30)});

  final Duration window;

  /// Selisih yang masih wajar untuk GPS HP berakurasi [accuracy] (m).
  static double limitFor(double accuracy) => math.max(15, 2.5 * accuracy);

  static const _minSamples = 10;
  final _samples = <({DateTime at, double gap, bool far})>[];
  bool _disagrees = false;

  /// Selisih khas (m) selama tidak cocok; null = cocok atau belum bisa dinilai.
  double? get gap {
    if (!_disagrees) return null;
    final g = _samples.map((s) => s.gap).toList()..sort();
    return g[g.length ~/ 2];
  }

  void reset() {
    _samples.clear();
    _disagrees = false;
  }

  void add(RtkSolution s) {
    final p = s.phone;
    _samples.removeWhere((x) => s.time.difference(x.at) > window);
    if (s.hasPosition && p != null) {
      final gap = distanceKm(s.lat, s.lon, p.lat, p.lon) * 1000;
      _samples.add((at: s.time, gap: gap, far: gap > limitFor(p.accuracy)));
    }
    if (_samples.length < _minSamples) {
      _disagrees = false;
      return;
    }
    final far = _samples.where((x) => x.far).length / _samples.length;
    // Masuk di atas setengah, keluar di bawah seperempat: tidak bolak-balik.
    _disagrees = far > (_disagrees ? 0.25 : 0.5);
  }
}
