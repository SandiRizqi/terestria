import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/compass/compass_target.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:latlong2/latlong.dart';

import '../support/geo_fixtures.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K4: arah dan jarak ke tujuan.

void main() {
  const here = LatLng(-6.3, 106.7);

  test('a point due north at 0.01° is about 1.1 km at bearing 0', () {
    final t = targetFrom(here, const CompassTarget(label: 'A', points: [LatLng(-6.29, 106.7)]));
    expect(t.distance, closeTo(1112, 2));
    expect(t.bearingTrue, closeTo(0, 1e-6));
  });

  test('a point due east is at bearing 90, south-west at about 225', () {
    expect(targetFrom(here, const CompassTarget(label: 'E', points: [LatLng(-6.3, 106.71)])).bearingTrue,
        closeTo(90, 0.01));
    expect(targetFrom(here, const CompassTarget(label: 'SW', points: [LatLng(-6.31, 106.69)])).bearingTrue,
        closeTo(224.83, 0.01)); // 0,01° bujur di −6,3° sedikit lebih pendek dari 0,01° lintang
  });

  test('a line is reached at its nearest point, not its first vertex', () {
    // Garis utara–selatan 0,01° di timur kita: titik terdekat tepat di timur.
    const line = CompassTarget(label: 'L', points: [LatLng(-6.4, 106.71), LatLng(-6.2, 106.71)]);
    final t = targetFrom(here, line);
    expect(t.point.latitude, closeTo(-6.3, 1e-9));
    expect(t.bearingTrue, closeTo(90, 0.01));
  });

  test('a polygon uses its closing edge too', () {
    const square = CompassTarget(
        label: 'P',
        closed: true,
        points: [LatLng(-6.29, 106.71), LatLng(-6.29, 106.72), LatLng(-6.31, 106.72), LatLng(-6.31, 106.71)]);
    final t = targetFrom(here, square);
    expect(t.point.longitude, closeTo(106.71, 1e-9), reason: 'closing edge is the west side');
    expect(t.point.latitude, closeTo(-6.3, 1e-9));
  });

  test('turn hints', () {
    expect(turnText(350, 10), 'Turn 20° right');
    expect(turnText(10, 350), 'Turn 20° left');
    expect(turnText(90, 92), 'Straight ahead');
  });

  group('parseAngle', () {
    double? lat(String s) => parseAngle(s, negative: 'S', positive: 'N');
    test('decimal, DM and DMS with hemisphere letters', () {
      expect(lat('-6.301483'), closeTo(-6.301483, 1e-9));
      expect(lat('S 6° 18.089′'), closeTo(-6.301483, 1e-6));
      expect(lat("6 18.089 S"), closeTo(-6.301483, 1e-6));
      expect(lat('S 6° 18′ 05.3″'), closeTo(-6.301472, 1e-6));
      expect(lat('N 40° 30\''), closeTo(40.5, 1e-9));
      expect(lat('6,5'), 6.5);
    });
    test('rejects nonsense', () {
      expect(lat(''), isNull);
      expect(lat('abc'), isNull);
      expect(lat('6 75'), isNull, reason: 'minutes over 59');
      expect(lat('N 6 S'), isNull);
    });
  });

  group('compassTargetFor', () {
    Project project(GeometryType type) => Project(
        id: 'p',
        name: 'Blok',
        description: '',
        geometryType: type,
        formFields: [FormFieldModel(id: 'a', label: 'Nama', type: FieldType.text)],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026));

    test('a polygon record closes its outline and keeps the record id', () {
      final t = compassTargetFor(testRecord('g1', points: 4, formData: {'Nama': 'Blok C'}), project(GeometryType.polygon))!;
      expect(t.closed, isTrue);
      expect(t.recordId, 'g1');
      expect(t.points, hasLength(4));
      expect(t.label, 'Blok C');
    });

    test('a record without points cannot be a target', () {
      expect(compassTargetFor(testRecord('g1', points: 0), project(GeometryType.point)), isNull);
    });
  });
}
