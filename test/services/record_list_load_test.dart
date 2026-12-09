import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/models/settings/app_settings.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/utils/record_summary.dart';

import '../support/geo_fixtures.dart';
import '../support/sqlite_db.dart';

// tasks/spec-locimap-port.md P4 (G3): daftar record di detail project dimuat tanpa koordinat.

void main() {
  final service = DatabaseService();
  setUp(useTestSqlite);

  test('list records carry stats but no points, and match the full record otherwise', () async {
    final record = testRecord('line', points: 12);
    await service.saveGeoData(record);

    final listed = (await service.loadGeoDataListChecked('p1')).records.single;

    expect(listed.pointsOmitted, isTrue);
    expect(listed.geometryStats.pointCount, 12);
    expect(listed.geometryStats.toColumns(), record.geometryStats.toColumns());
    expect(listed.formData, record.formData);
    expect(listed.updatedAt.millisecondsSinceEpoch, record.updatedAt.millisecondsSinceEpoch);
    expect(() => listed.points, throwsA(isA<AssertionError>()));
  });

  test('the list never decodes the coordinates', () async {
    await service.saveGeoData(testRecord('g1', points: 3));
    final db = await service.database;
    // Koordinat yang bukan JSON: daftar tetap terbaca karena kolom ini tidak diambil.
    await db.update('geo_data_geometry', {'points': 'NOT JSON'}, where: "geoDataId = 'g1'");

    final load = await service.loadGeoDataListChecked('p1');

    expect(load.unreadable, 0);
    expect(load.records.single.geometryStats.pointCount, 3);
  });

  test('records with unreadable or missing coordinates are counted as unreadable', () async {
    await service.saveGeoData(testRecord('ok'));
    await service.saveGeoData(testRecord('broken'));
    await service.saveGeoData(testRecord('lost'));
    final db = await service.database;
    await db.update('geo_data_geometry', {'pointCount': -1}, where: "geoDataId = 'broken'");
    await db.delete('geo_data_geometry', where: "geoDataId = 'lost'");

    final load = await service.loadGeoDataListChecked('p1');

    expect(load.records.map((g) => g.id), ['ok']);
    expect(load.unreadable, 2);
  });

  test('a list record cannot be saved back', () async {
    await service.saveGeoData(testRecord('g1', points: 4));
    final listed = (await service.loadGeoDataListChecked('p1')).records.single;

    await expectLater(service.saveGeoData(listed.copyWith(formData: {'Nama': 'baru'})),
        throwsA(isA<StateError>()));
    await expectLater(
        service.saveGeoDataIfUnchanged(listed, expectedUpdatedAt: listed.updatedAt),
        throwsA(isA<StateError>()));
    expect((await service.getGeoDataById('g1'))!.points, hasLength(4));
  });

  test('giving a list record new points makes it a full record again', () {
    final listed = testRecord('g1', points: 4).withoutPoints(testRecord('g1', points: 4).geometryStats);
    final full = listed.copyWith(points: [testPoint(0), testPoint(1)]);
    expect(full.pointsOmitted, isFalse);
    expect(full.geometryStats.pointCount, 2);
  });

  test('the row measure is the same for a list record and a full record', () async {
    final settings = AppSettings();
    final line = testRecord('line', points: 12);
    final polygon = testRecord('polygon', points: 5);
    await service.saveGeoData(line);
    await service.saveGeoData(polygon);
    final listed = {
      for (final g in (await service.loadGeoDataListChecked('p1')).records) g.id: g,
    };

    expect(recordMeasureText(listed['line']!, GeometryType.line, settings),
        recordMeasureText(line, GeometryType.line, settings));
    expect(recordMeasureText(listed['polygon']!, GeometryType.polygon, settings),
        recordMeasureText(polygon, GeometryType.polygon, settings));
    expect(recordMeasureText(listed['line']!, GeometryType.line, settings), isNotNull);
    expect(jsonEncode(listed['line']!.geometryStats.toColumns()),
        jsonEncode(line.geometryStats.toColumns()));
  });

  test('full records by id, across more ids than one SQL statement allows', () async {
    for (var i = 0; i < 620; i++) {
      await service.saveGeoData(testRecord('g$i', points: 2));
    }
    final ids = [for (var i = 0; i < 620; i++) 'g$i', 'missing'];

    final full = await service.getGeoDataByIds(ids);

    expect(full.map((g) => g.id).toSet(), ids.toSet()..remove('missing'));
    expect(full.every((g) => g.points.length == 2), isTrue);
    expect(await service.getGeoDataByIds(const []), isEmpty);
  });
}
