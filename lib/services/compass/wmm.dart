import 'dart:math' as math;

import 'wmm2025_cof.dart';

/// Hasil World Magnetic Model di satu titik.
class MagneticField {
  const MagneticField({required this.declination, required this.inclination, required this.totalNt});

  /// Derajat, timur positif.
  final double declination;

  /// Derajat, ke bawah positif.
  final double inclination;

  /// Kuat medan total (nT).
  final double totalNt;
}

/// World Magnetic Model WMM2025 (spec kompas, tasks/spec-locimap-port.md P1 K1), port algoritma `geomag` NOAA: harmonik
/// bola derajat 12 dengan koefisien Schmidt semi-normalized dan konversi geodetik WGS84 ke
/// koordinat bola. Diuji terhadap `WMM2025_TestValues.txt` resmi.
class Wmm {
  Wmm._() {
    _load();
  }

  static final Wmm instance = Wmm._();

  static const _maxOrd = 12;
  static const _a = 6378.137, _b = 6356.7523142, _re = 6371.2;

  final _c = List.generate(13, (_) => List<double>.filled(13, 0));
  final _cd = List.generate(13, (_) => List<double>.filled(13, 0));
  final _k = List.generate(13, (_) => List<double>.filled(13, 0));
  final _fn = List<double>.filled(13, 0);
  final _fm = List<double>.filled(13, 0);

  void _load() {
    for (final line in wmm2025Cof.split('\n')) {
      final f = line.trim().split(RegExp(r'\s+'));
      if (f.length < 6) continue;
      final n = int.parse(f[0]), m = int.parse(f[1]);
      _c[m][n] = double.parse(f[2]);
      _cd[m][n] = double.parse(f[4]);
      if (m != 0) {
        _c[n][m - 1] = double.parse(f[3]);
        _cd[n][m - 1] = double.parse(f[5]);
      }
    }
    final snorm = List.generate(13, (_) => List<double>.filled(13, 0));
    snorm[0][0] = 1;
    for (var n = 1; n <= _maxOrd; n++) {
      snorm[0][n] = snorm[0][n - 1] * (2 * n - 1) / n;
      var j = 2.0;
      for (var m = 0; m <= n; m++) {
        _k[m][n] = ((n - 1) * (n - 1) - m * m) / ((2 * n - 1) * (2 * n - 3));
        if (m > 0) {
          final flnmj = ((n - m + 1) * j) / (n + m);
          snorm[m][n] = snorm[m - 1][n] * math.sqrt(flnmj);
          j = 1;
          _c[n][m - 1] *= snorm[m][n];
          _cd[n][m - 1] *= snorm[m][n];
        }
        _c[m][n] *= snorm[m][n];
        _cd[m][n] *= snorm[m][n];
      }
      _fn[n] = n + 1.0;
      _fm[n] = n.toDouble();
    }
    _k[1][1] = 0;
  }

  /// Medan magnet di lintang/bujur geodetik (derajat), [altitudeKm] di atas elipsoid, [decimalYear].
  MagneticField at(double lat, double lon, {double altitudeKm = 0, required double decimalYear}) {
    const a2 = _a * _a, b2 = _b * _b, c2 = a2 - b2;
    const a4 = a2 * a2, b4 = b2 * b2, c4 = a4 - b4;
    final dt = decimalYear - wmmEpoch;
    final rlon = lon * math.pi / 180, rlat = lat * math.pi / 180;
    final srlon = math.sin(rlon), crlon = math.cos(rlon);
    final srlat = math.sin(rlat), crlat = math.cos(rlat);
    final srlat2 = srlat * srlat, crlat2 = crlat * crlat;
    final alt = altitudeKm;

    // Geodetik → bola.
    final q = math.sqrt(a2 - c2 * srlat2);
    final q1 = alt * q;
    final q2 = math.pow((q1 + a2) / (q1 + b2), 2);
    final ct = srlat / math.sqrt(q2 * crlat2 + srlat2);
    final st = math.sqrt(1 - ct * ct);
    final r2 = alt * alt + 2 * q1 + (a4 - c4 * srlat2) / (q * q);
    final r = math.sqrt(r2);
    final d = math.sqrt(a2 * crlat2 + b2 * srlat2);
    final ca = (alt + d) / r;
    final sa = c2 * crlat * srlat / (r * d);

    final sp = List<double>.filled(13, 0), cp = List<double>.filled(13, 0);
    sp[0] = 0;
    cp[0] = 1;
    sp[1] = srlon;
    cp[1] = crlon;
    for (var m = 2; m <= _maxOrd; m++) {
      sp[m] = sp[1] * cp[m - 1] + cp[1] * sp[m - 1];
      cp[m] = cp[1] * cp[m - 1] - sp[1] * sp[m - 1];
    }

    final p = List.generate(13, (_) => List<double>.filled(13, 0));
    final dp = List.generate(13, (_) => List<double>.filled(13, 0));
    final tc = List.generate(13, (_) => List<double>.filled(13, 0));
    final pp = List<double>.filled(13, 0);
    p[0][0] = 1;
    pp[0] = 1;

    final aor = _re / r;
    var ar = aor * aor;
    var br = 0.0, bt = 0.0, bp = 0.0, bpp = 0.0;
    for (var n = 1; n <= _maxOrd; n++) {
      ar *= aor;
      for (var m = 0; m <= n; m++) {
        if (n == m) {
          p[m][n] = st * p[m - 1][n - 1];
          dp[m][n] = st * dp[m - 1][n - 1] + ct * p[m - 1][n - 1];
        } else if (n == 1 && m == 0) {
          p[m][n] = ct * p[m][n - 1];
          dp[m][n] = ct * dp[m][n - 1] - st * p[m][n - 1];
        } else if (n > 1 && n != m) {
          if (m > n - 2) {
            p[m][n - 2] = 0;
            dp[m][n - 2] = 0;
          }
          p[m][n] = ct * p[m][n - 1] - _k[m][n] * p[m][n - 2];
          dp[m][n] = ct * dp[m][n - 1] - st * p[m][n - 1] - _k[m][n] * dp[m][n - 2];
        }
        tc[m][n] = _c[m][n] + dt * _cd[m][n];
        if (m != 0) tc[n][m - 1] = _c[n][m - 1] + dt * _cd[n][m - 1];

        final par = ar * p[m][n];
        final double temp1, temp2;
        if (m == 0) {
          temp1 = tc[m][n] * cp[m];
          temp2 = tc[m][n] * sp[m];
        } else {
          temp1 = tc[m][n] * cp[m] + tc[n][m - 1] * sp[m];
          temp2 = tc[m][n] * sp[m] - tc[n][m - 1] * cp[m];
        }
        bt -= ar * temp1 * dp[m][n];
        bp += _fm[m] * temp2 * par;
        br += _fn[n] * temp1 * par;

        // Kutub geografis: komponen timur dihitung terpisah.
        if (st == 0 && m == 1) {
          pp[n] = n == 1 ? pp[n - 1] : ct * pp[n - 1] - _k[m][n] * pp[n - 2];
          bpp += _fm[m] * temp2 * ar * pp[n];
        }
      }
    }
    bp = st == 0 ? bpp : bp / st;

    final bx = -bt * ca - br * sa;
    final by = bp;
    final bz = bt * sa - br * ca;
    final bh = math.sqrt(bx * bx + by * by);
    return MagneticField(
      declination: math.atan2(by, bx) * 180 / math.pi,
      inclination: math.atan2(bz, bh) * 180 / math.pi,
      totalNt: math.sqrt(bh * bh + bz * bz),
    );
  }
}

/// Tahun desimal untuk WMM (mis. 2 Juli 2025 ≈ 2025.5).
double decimalYear(DateTime t) {
  final u = t.toUtc();
  final start = DateTime.utc(u.year);
  final end = DateTime.utc(u.year + 1);
  return u.year + u.difference(start).inMilliseconds / end.difference(start).inMilliseconds;
}
