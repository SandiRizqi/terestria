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

  /// Galat khas Float/DGPS di HP (m), sama dengan PHONE_ERROR di mesin.
  static const _rtkError = 3.0;

  /// Selisih yang masih wajar untuk GPS HP berakurasi [accuracy] (m): dua kali
  /// gabungan akurasi kedua posisi (4 m → 10 m, 8 m → 17 m).
  static double limitFor(double accuracy) =>
      2 * math.sqrt(_rtkError * _rtkError + accuracy * accuracy);

  static const _minSamples = 10;
  final _samples = <({DateTime at, double gap, bool far})>[];
  RtkSolution? _last;
  bool _disagrees = false;

  /// Selisih khas (m) selama tidak cocok; null = cocok atau belum bisa dinilai.
  double? get gap {
    if (!_disagrees) return null;
    final g = _samples.map((s) => s.gap).toList()..sort();
    return g[g.length ~/ 2];
  }

  void reset() {
    _samples.clear();
    _last = null;
    _disagrees = false;
  }

  void add(RtkSolution s) {
    final p = s.phone;
    _samples.removeWhere((x) => s.time.difference(x.at) > window);
    if (s.hasPosition && p != null) {
      final gap = distanceKm(s.lat, s.lon, p.lat, p.lon) * 1000;
      _samples.add((
        at: s.time,
        gap: gap,
        far: gap > limitFor(p.accuracy) + _movedPerSecond(s)
      ));
    }
    _last = s.hasPosition ? s : null;
    if (_samples.length < _minSamples) {
      _disagrees = false;
      return;
    }
    final far = _samples.where((x) => x.far).length / _samples.length;
    // Masuk di atas setengah, keluar di bawah seperempat: tidak bolak-balik.
    _disagrees = far > (_disagrees ? 0.25 : 0.5);
  }

  /// GPS HP tertinggal sekitar satu detik; di kendaraan itu belasan meter.
  double _movedPerSecond(RtkSolution s) {
    final last = _last;
    if (last == null) return 0;
    final dt = s.time.difference(last.time).inMilliseconds / 1000;
    if (dt <= 0) return 0;
    return distanceKm(s.lat, s.lon, last.lat, last.lon) * 1000 / dt;
  }
}

/// Memilih antara posisi Phone RTK dan GPS HP: yang akurasinya lebih baik.
///
/// Float/DGPS di HP sering tidak lebih baik dari GPS HP sendiri. Dinilai dari
/// nilai tengah [window] terakhir dengan jarak antara batas masuk dan keluar,
/// supaya sumber posisi tidak bolak-balik.
class PhonePreference {
  PhonePreference({this.window = const Duration(seconds: 10)});

  final Duration window;

  /// Kembali ke RTK setelah akurasinya jelas lebih baik, bukan sekadar sama.
  static const _rtkClearlyBetter = 0.85;

  final _ratios = <({DateTime at, double rtkToPhone})>[];
  bool _phoneBetter = false;
  bool get phoneBetter => _phoneBetter;

  void reset() {
    _ratios.clear();
    _phoneBetter = false;
  }

  void add(RtkSolution s) {
    _ratios.removeWhere((x) => s.time.difference(x.at) >= window);
    final p = s.phone;
    if (s.q == 1) return reset(); // Fix: ketelitian cm
    if (s.hasPosition && p != null && p.accuracy > 0 && s.horizontalAccuracy > 0) {
      _ratios.add((at: s.time, rtkToPhone: s.horizontalAccuracy / p.accuracy));
    }
    if (_ratios.isEmpty) {
      // GPS HP tidak ada: RTK satu-satunya sumber. RTK sendiri tanpa posisi:
      // belum ada bukti ia membaik, jadi pilihan terakhir dipertahankan.
      if (s.hasPosition) _phoneBetter = false;
      return;
    }
    final sorted = [for (final x in _ratios) x.rtkToPhone]..sort();
    _phoneBetter =
        sorted[sorted.length ~/ 2] > (_phoneBetter ? _rtkClearlyBetter : 1);
  }
}
