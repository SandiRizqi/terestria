import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/utils/geometry_stats.dart';

import '../support/geo_fixtures.dart';

void main() {
  test('no points: zero count and no measures', () {
    final s = GeometryStats.of(const []);
    expect(s.pointCount, 0);
    expect(s.minLat, isNull);
    expect(s.lengthMeters, isNull);
  });

  test('one point: a box of one point and no measures', () {
    final s = GeometryStats.of([testPoint(0)]);
    expect(s.pointCount, 1);
    expect(s.minLat, s.maxLat);
    expect(s.lengthMeters, isNull);
    expect(s.areaSqMeters, isNull);
  });

  test('a square of about 111 m: box, perimeter path and area', () {
    final s = GeometryStats.of([
      testPoint(0, lat: 0, lng: 0),
      testPoint(0, lat: 0, lng: 0.001),
      testPoint(0, lat: 0.001, lng: 0.001),
      testPoint(0, lat: 0.001, lng: 0),
    ]);
    expect(s.pointCount, 4);
    expect([s.minLat, s.minLng, s.maxLat, s.maxLng], [0, 0, 0.001, 0.001]);
    expect(s.lengthMeters, closeTo(333.6, 1));
    expect(s.areaSqMeters, closeTo(12364, 50));
  });

  test('columns round-trip', () {
    final s = GeometryStats.of([testPoint(0), testPoint(5), testPoint(9)]);
    final back = GeometryStats.fromColumns(s.toColumns());
    expect(back.toColumns(), s.toColumns());
  });
}
