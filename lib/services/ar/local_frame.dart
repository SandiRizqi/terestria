import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'ar_mesh.dart';

/// Lat/lon ke meter timur dan utara dari [origin]. Bidang datar: galatnya di bawah 1 cm pada jarak
/// tampil Camera view (60 m), dan jauh di bawah galat GPS sampai beberapa kilometer.
class LocalFrame {
  LocalFrame(this.origin)
      : _perLat = _metersPerDegree(origin.latitude).$1,
        _perLon = _metersPerDegree(origin.latitude).$2;

  final LatLng origin;
  final double _perLat, _perLon;

  GroundPoint toLocal(LatLng p) =>
      GroundPoint((p.longitude - origin.longitude) * _perLon, (p.latitude - origin.latitude) * _perLat);

  LatLng toLatLng(GroundPoint p) =>
      LatLng(origin.latitude + p.north / _perLat, origin.longitude + p.east / _perLon);

  /// Panjang satu derajat lintang dan bujur di elipsoid WGS84.
  static (double, double) _metersPerDegree(double latitude) {
    const a = 6378137.0, e2 = 0.00669437999014;
    final r = latitude * math.pi / 180, s = math.sin(r);
    final w = 1 - e2 * s * s;
    return (
      a * (1 - e2) / (w * math.sqrt(w)) * math.pi / 180,
      a / math.sqrt(w) * math.cos(r) * math.pi / 180,
    );
  }
}
