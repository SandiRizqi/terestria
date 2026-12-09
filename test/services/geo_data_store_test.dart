import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/models/sync_conflict.dart';
import 'package:geoform_app/services/database_service.dart';

import '../support/geo_fixtures.dart';
import '../support/sqlite_db.dart';

// tasks/spec-locimap-port.md P4 (G1): semua jalur baca, tulis dan hapus record lewat GeoDataStore,
// diuji di atas SQLite sungguhan. Perilaku DatabaseService harus sama seperti sebelum pemindahan.

String _json(GeoData g) => jsonEncode(g.toJson());

SyncConflict _conflict(String id, {String projectId = 'p1'}) => SyncConflict(
      geoDataId: id,
      projectId: projectId,
      serverJson: {'id': id},
      detectedAt: DateTime.utc(2026, 11, 18),
    );

void main() {
  final db = DatabaseService();
  setUp(useTestSqlite);

  test('a conditional save that lost the race is refused', () async {
    final first = testRecord('g1', points: 2, updatedAt: DateTime.utc(2026, 11, 18, 9));
    await db.saveGeoData(first);

    final edited = testRecord('g1', points: 5, updatedAt: DateTime.utc(2026, 11, 18, 10));
    expect(await db.saveGeoDataIfUnchanged(edited, expectedUpdatedAt: DateTime.utc(2026, 1, 1)), isFalse);
    expect(_json((await db.getGeoDataById('g1'))!), _json(first));

    expect(await db.saveGeoDataIfUnchanged(edited, expectedUpdatedAt: first.updatedAt), isTrue);
    expect((await db.getGeoDataById('g1'))!.points, hasLength(5));
  });

  test('attribute updates keep the coordinates', () async {
    await db.saveGeoData(testRecord('g1', points: 3));

    await db.updateGeoDataSyncStatus('g1', true);
    await db.setGeoDataSyncError('g1', 'Duplicate');
    await db.setGeoDataServerVersion('g1', DateTime.utc(2026, 11, 18, 11));

    final back = (await db.getGeoDataById('g1'))!;
    expect(back.points, hasLength(3));
    expect(back.isSynced, isTrue);
    expect(back.lastSyncError, 'Duplicate');
    expect(back.serverUpdatedAt, DateTime.utc(2026, 11, 18, 11));
  });

  test('deleting records removes their conflicts', () async {
    for (final id in ['a', 'b', 'c']) {
      await db.saveGeoData(testRecord(id));
      await db.saveSyncConflict(_conflict(id));
    }

    await db.deleteGeoData('a');
    expect(await db.deleteGeoDataBatch(['b', 'missing']), 1);

    expect((await db.loadGeoData('p1')).map((g) => g.id), ['c']);
    expect((await db.getSyncConflicts()).map((c) => c.geoDataId), ['c']);
  });

  test('deleting a project removes its records only', () async {
    final now = DateTime.utc(2026, 11, 18);
    for (final p in ['p1', 'p2']) {
      await db.saveProject(Project(
          id: p, name: p, description: '', geometryType: GeometryType.point, formFields: const [], createdAt: now, updatedAt: now));
    }
    await db.saveGeoData(testRecord('a'));
    await db.saveGeoData(testRecord('b', projectId: 'p2'));

    await db.deleteProject('p1');

    expect(await db.getGeoDataCount('p1'), 0);
    expect(await db.getGeoDataCount('p2'), 1);
  });

  test('counts, synced filters, attributes and project stats agree', () async {
    await db.saveGeoData(testRecord('a', points: 2));
    await db.saveGeoData(testRecord('b', isSynced: true));
    await db.saveGeoData(testRecord('c', projectId: 'p2'));
    await db.setGeoDataSyncError('c', 'Rejected');

    expect(await db.getGeoDataCount('p1'), 2);
    expect(await db.getUnsyncedGeoDataCount(), 2);
    expect(await db.getUnsyncedGeoDataCount(projectId: 'p1'), 1);
    expect((await db.getUnsyncedGeoData(projectId: 'p1')).single.points, hasLength(2));
    expect((await db.getSyncedGeoData()).single.id, 'b');
    expect((await db.loadGeoDataAttributes(unsyncedOnly: true)).map((a) => a.id).toSet(), {'a', 'c'});

    final stats = await db.getProjectDataStats();
    expect(stats['p1']!.total, 2);
    expect(stats['p1']!.unsynced, 1);
    expect(stats['p2']!.failed, 1);
  });

  test('clearing all data empties the record table', () async {
    await db.saveGeoData(testRecord('a'));
    await db.clearAllData();
    expect(await db.getGeoDataCount('p1'), 0);
  });
}
