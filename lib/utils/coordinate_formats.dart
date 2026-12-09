import 'dart:math' as math;

/// Format koordinat di kompas (spec kompas, tasks/spec-locimap-port.md P1 K2), berganti saat diketuk.
enum CoordinateStyle { decimal, degreesMinutes, degreesMinutesSeconds, utm }

typedef CoordinateLine = ({String label, String value});

CoordinateStyle nextStyle(CoordinateStyle s) =>
    CoordinateStyle.values[(s.index + 1) % CoordinateStyle.values.length];

/// Baris untuk [style]; UTM di luar lintang 80°S–84°N tidak didukung (NA).
List<CoordinateLine> formatCoordinate(double lat, double lon, CoordinateStyle style) {
  switch (style) {
    case CoordinateStyle.decimal:
      return [
        (label: 'Latitude', value: lat.toStringAsFixed(6)),
        (label: 'Longitude', value: lon.toStringAsFixed(6)),
      ];
    case CoordinateStyle.degreesMinutes:
      return [
        (label: 'Latitude', value: '${lat < 0 ? 'S' : 'N'} ${_dm(lat)}'),
        (label: 'Longitude', value: '${lon < 0 ? 'W' : 'E'} ${_dm(lon)}'),
      ];
    case CoordinateStyle.degreesMinutesSeconds:
      return [
        (label: 'Latitude', value: '${lat < 0 ? 'S' : 'N'} ${_dms(lat)}'),
        (label: 'Longitude', value: '${lon < 0 ? 'W' : 'E'} ${_dms(lon)}'),
      ];
    case CoordinateStyle.utm:
      final u = toUtm(lat, lon);
      if (u == null) return [(label: 'UTM', value: 'NA')];
      return [
        (label: 'Zone', value: '${u.zone}${u.band}'),
        (label: 'Easting', value: u.easting.round().toString()),
        (label: 'Northing', value: u.northing.round().toString()),
      ];
  }
}

/// Derajat dan menit 3 desimal; dibulatkan dulu dalam satuan terkecil supaya 59.9996′ menjadi
/// derajat berikutnya, bukan 60.000′.
String _dm(double v) {
  final thousandths = (v.abs() * 60 * 1000).round();
  final deg = thousandths ~/ 60000;
  final min = (thousandths % 60000) / 1000;
  return '$deg° ${min.toStringAsFixed(3)}′';
}

String _dms(double v) {
  final tenths = (v.abs() * 3600 * 10).round();
  final deg = tenths ~/ 36000;
  final min = (tenths % 36000) ~/ 600;
  final sec = (tenths % 600) / 10;
  return '$deg° ${min.toString().padLeft(2, '0')}′ ${sec.toStringAsFixed(1).padLeft(4, '0')}″';
}

/// UTM WGS84 (Transverse Mercator, rumus Snyder). Zona standar tanpa pengecualian Norwegia/Svalbard.
({int zone, String band, double easting, double northing})? toUtm(double lat, double lon) {
  if (lat < -80 || lat > 84) return null;
  const a = 6378137.0, f = 1 / 298.257223563, k0 = 0.9996;
  const e2 = f * (2 - f);
  const ep2 = e2 / (1 - e2);
  final zone = math.min(((lon + 180) / 6).floor() + 1, 60);
  final lon0 = ((zone - 1) * 6 - 180 + 3) * math.pi / 180;
  final phi = lat * math.pi / 180;
  final lam = lon * math.pi / 180;
  final sinPhi = math.sin(phi), cosPhi = math.cos(phi), tanPhi = math.tan(phi);
  final n = a / math.sqrt(1 - e2 * sinPhi * sinPhi);
  final t = tanPhi * tanPhi;
  final c = ep2 * cosPhi * cosPhi;
  final aa = cosPhi * (lam - lon0);
  const e4 = e2 * e2, e6 = e4 * e2;
  final m = a *
      ((1 - e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * phi -
          (3 * e2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * math.sin(2 * phi) +
          (15 * e4 / 256 + 45 * e6 / 1024) * math.sin(4 * phi) -
          (35 * e6 / 3072) * math.sin(6 * phi));
  final easting = k0 *
          n *
          (aa +
              (1 - t + c) * math.pow(aa, 3) / 6 +
              (5 - 18 * t + t * t + 72 * c - 58 * ep2) * math.pow(aa, 5) / 120) +
      500000;
  var northing = k0 *
      (m +
          n *
              tanPhi *
              (aa * aa / 2 +
                  (5 - t + 9 * c + 4 * c * c) * math.pow(aa, 4) / 24 +
                  (61 - 58 * t + t * t + 600 * c - 330 * ep2) * math.pow(aa, 6) / 720));
  if (lat < 0) northing += 10000000;
  const bands = 'CDEFGHJKLMNPQRSTUVWX';
  final band = bands[math.min(((lat + 80) / 8).floor(), bands.length - 1)];
  return (zone: zone, band: band, easting: easting, northing: northing);
}
