import 'dart:math' as math;

/// Selisih ketinggian (m) dari tekanan [hpa] terhadap tekanan acuan [refHpa], rumus atmosfer standar
/// (ICAO): h = 44330 × (1 − (p/p0)^0.1903).
double pressureAltitudeDelta(double hpa, double refHpa) =>
    44330 * (1 - math.pow(hpa / refHpa, 0.1903).toDouble());

/// Ketinggian dari barometer yang dipasang ke GPS (spec kompas, tasks/spec-locimap-port.md P1 K1): perubahan naik-turun
/// dari barometer (halus), titik nolnya dari GPS selama akurasi vertikal GPS ≤ [gpsGoodEnough]. Jadi
/// tidak melayang jauh dari GPS saat cuaca berubah.
class BarometricAltitude {
  BarometricAltitude({this.gpsGoodEnough = 10, this.offsetAlpha = 0.05});

  final double gpsGoodEnough;

  /// Bobot fix GPS baru pada titik nol; kecil supaya derau GPS tidak masuk ke angka.
  final double offsetAlpha;

  double? _refHpa;
  double? _relative;
  double? _offset;

  /// Ketinggian (m); null sampai ada tekanan dan satu fix GPS yang cukup akurat.
  double? get altitude => (_relative == null || _offset == null) ? null : _relative! + _offset!;

  void addPressure(double hpa) {
    if (hpa.isNaN || hpa <= 0) return;
    _refHpa ??= hpa;
    _relative = pressureAltitudeDelta(hpa, _refHpa!);
  }

  void addGps(double? altitude, double? verticalAccuracy) {
    final rel = _relative;
    if (rel == null || altitude == null || verticalAccuracy == null || verticalAccuracy > gpsGoodEnough) return;
    final target = altitude - rel;
    _offset = _offset == null ? target : _offset! + offsetAlpha * (target - _offset!);
  }

  void reset() => _refHpa = _relative = _offset = null;
}
