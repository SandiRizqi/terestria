import 'package:latlong2/latlong.dart';

import '../models/geo_data_model.dart';
import '../widgets/map/tools/measure_math.dart';

/// Ringkasan geometri satu record yang disimpan bersama koordinatnya (tasks/spec-locimap-port.md P4):
/// daftar record dan peta per area layar memakainya tanpa membaca koordinat.
class GeometryStats {
  const GeometryStats({
    required this.pointCount,
    this.minLat,
    this.minLng,
    this.maxLat,
    this.maxLng,
    this.lengthMeters,
    this.areaSqMeters,
  });

  /// Record tanpa titik.
  static const empty = GeometryStats(pointCount: 0);

  final int pointCount;
  final double? minLat;
  final double? minLng;
  final double? maxLat;
  final double? maxLng;

  /// Panjang bila titiknya ≥ 2 (garis); null bila kurang.
  final double? lengthMeters;

  /// Luas bila titiknya ≥ 3 (poligon); null bila kurang.
  final double? areaSqMeters;

  factory GeometryStats.of(List<GeoPoint> points) {
    if (points.isEmpty) return empty;
    var minLat = points.first.latitude, maxLat = minLat;
    var minLng = points.first.longitude, maxLng = minLng;
    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    final ll = [for (final p in points) LatLng(p.latitude, p.longitude)];
    return GeometryStats(
      pointCount: points.length,
      minLat: minLat,
      minLng: minLng,
      maxLat: maxLat,
      maxLng: maxLng,
      lengthMeters: points.length >= 2 ? polylineLengthMeters(ll) : null,
      areaSqMeters: points.length >= 3 ? polygonAreaSqMeters(ll) : null,
    );
  }

  /// Kolom tabel `geo_data_geometry` selain `geoDataId` dan `points`.
  Map<String, Object?> toColumns() => {
        'pointCount': pointCount,
        'minLat': minLat,
        'minLng': minLng,
        'maxLat': maxLat,
        'maxLng': maxLng,
        'lengthMeters': lengthMeters,
        'areaSqMeters': areaSqMeters,
      };

  static GeometryStats fromColumns(Map<String, Object?> row) {
    double? d(String k) => (row[k] as num?)?.toDouble();
    return GeometryStats(
      pointCount: (row['pointCount'] as num?)?.toInt() ?? 0,
      minLat: d('minLat'),
      minLng: d('minLng'),
      maxLat: d('maxLat'),
      maxLng: d('maxLng'),
      lengthMeters: d('lengthMeters'),
      areaSqMeters: d('areaSqMeters'),
    );
  }
}
