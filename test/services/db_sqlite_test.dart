import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/database_service.dart';

import '../support/geo_fixtures.dart';
import '../support/sqlite_db.dart';

// tasks/spec-locimap-port.md P4 (G0): DatabaseService diuji di atas SQLite sungguhan.
void main() {
  setUp(useTestSqlite);

  test('a record saved through DatabaseService reads back the same', () async {
    final record = testRecord('g1', points: 3);
    await DatabaseService().saveGeoData(record);

    final back = await DatabaseService().getGeoDataById('g1');

    expect(jsonEncode(back!.toJson()), jsonEncode(record.toJson()));
  });

  test('records of a project load in one list, others stay apart', () async {
    await DatabaseService().saveGeoData(testRecord('a', points: 2));
    await DatabaseService().saveGeoData(testRecord('b', projectId: 'p2'));

    final p1 = await DatabaseService().loadGeoData('p1');

    expect(p1.map((g) => g.id), ['a']);
    expect(p1.single.points, hasLength(2));
  });
}
