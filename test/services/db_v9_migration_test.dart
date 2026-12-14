import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/sync_conflict.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:sqflite/sqflite.dart' show Sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/geo_fixtures.dart';
import '../support/sqlite_db.dart';

// tasks/spec-locimap-port.md P4 (G2): upgrade DB v8 → v9 memindahkan koordinat ke
// `geo_data_geometry` tanpa kehilangan atau mengubah satu record pun.

String _json(GeoData g) => jsonEncode(g.toJson());

Map<String, Object?> _v8Row(GeoData g) => DatabaseService.geoDataToRow(g);

final _records = [
  testRecord('point', points: 1),
  testRecord('line', points: 12, isSynced: true),
  testRecord('polygon', points: 5),
  // Tracking panjang: ±3,8 MB JSON, di atas batas CursorWindow Android (±2 MB per baris).
  testRecord('track', points: 20000),
  testRecord('other-project', projectId: 'p2', points: 2),
];

Future<void> _seed(Database db) async {
  for (final g in _records) {
    await db.insert('geo_data', _v8Row(g));
  }
  await db.insert('geo_data', {..._v8Row(testRecord('broken')), 'points': '{rusak'});
  await db.insert('sync_conflicts', {
    'geoDataId': 'line',
    'projectId': 'p1',
    'serverJson': jsonEncode(testRecord('line').toJson()),
    'detectedAt': 1,
  });
}

Future<void> _seedReadable(Database db) async {
  for (final g in _records) {
    await db.insert('geo_data', _v8Row(g));
  }
}

Future<List<String>> _schema(Database db, String name) async => [
      for (final c in await db.rawQuery('PRAGMA table_info($name)'))
        '${c['name']} ${c['type']} ${c['notnull']} ${c['dflt_value']} ${c['pk']}',
    ];

Future<void> _expectNoOrphans(Database db) async {
  final orphans = await db.rawQuery('''
    SELECT 'record' AS kind, id FROM geo_data WHERE id NOT IN (SELECT geoDataId FROM geo_data_geometry)
    UNION ALL
    SELECT 'geometry', geoDataId FROM geo_data_geometry WHERE geoDataId NOT IN (SELECT id FROM geo_data)
  ''');
  expect(orphans, isEmpty);
}

void main() {
  final service = DatabaseService();
  setUp(useTestSqlite);

  test('every record survives the upgrade unchanged, the broken one stays unreadable', () async {
    await createV8Database(_seed);

    final load = await service.loadGeoDataChecked('p1');

    final db = await service.database;
    expect(await db.getVersion(), DatabaseService.schemaVersion);
    final byId = {for (final g in load.records) g.id: g};
    for (final g in _records.where((g) => g.projectId == 'p1')) {
      expect(_json(byId[g.id]!), _json(g), reason: g.id);
    }
    expect(load.records, hasLength(4));
    expect(load.unreadable, 1);
    expect((await service.loadGeoData('p2')).single.points, hasLength(2));
    expect((await service.getSyncConflicts()).single.geoDataId, 'line');
    expect(await service.getUnsyncedGeoDataCount(), 5);
    await _expectNoOrphans(db);
  });

  test('the upgrade fills the geometry stats', () async {
    await createV8Database(_seed);
    final db = await service.database;

    final rows = await db.query('geo_data_geometry', orderBy: 'geoDataId');
    final byId = {for (final r in rows) r['geoDataId']: r};
    expect(byId['track']!['pointCount'], 20000);
    expect(byId['line']!['pointCount'], 12);
    expect(byId['line']!['lengthMeters'] as double, greaterThan(100));
    expect(byId['polygon']!['areaSqMeters'], isNotNull);
    expect(byId['point']!['lengthMeters'], isNull);
    expect(byId['point']!['minLat'], byId['point']!['maxLat']);
    expect(byId['broken']!['points'], '{rusak');
    expect(byId['broken']!['pointCount'], -1);
  });

  test('an upgraded database has the same schema as a fresh install', () async {
    await createV8Database(_seed);
    final upgraded = await service.database;
    final upgradedSchema = {
      for (final t in ['geo_data', 'geo_data_geometry', 'geo_data_full']) t: await _schema(upgraded, t),
    };
    const indexQuery =
        "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name LIKE 'geo_data%' ORDER BY name";
    final upgradedIndexes = await upgraded.rawQuery(indexQuery);

    await useTestSqlite();
    final fresh = await service.database;

    expect(await fresh.getVersion(), DatabaseService.schemaVersion);
    for (final t in upgradedSchema.keys) {
      expect(await _schema(fresh, t), upgradedSchema[t], reason: t);
    }
    expect(await _schema(fresh, 'geo_data'), isNot(contains(startsWith('points '))));
    expect(await fresh.rawQuery(indexQuery), upgradedIndexes);
  });

  test('a v8 table whose columns were added out of order still upgrades', () async {
    // HP lama mendapat kolom lewat ALTER TABLE (v6, v7), jadi urutannya berbeda dari instalasi baru.
    final db = await databaseFactory.openDatabase(await appDatabasePath(),
        options: OpenDatabaseOptions(version: 8, onCreate: (db, _) async {
      await createV8Schema(db);
      await db.execute('DROP TABLE geo_data');
      await db.execute('''CREATE TABLE geo_data (id TEXT PRIMARY KEY, projectId TEXT NOT NULL,
          formData TEXT NOT NULL, points TEXT NOT NULL, createdAt INTEGER NOT NULL,
          updatedAt INTEGER NOT NULL, isSynced INTEGER DEFAULT 0, syncedAt INTEGER,
          collectedBy TEXT NOT NULL, style TEXT, lastSyncError TEXT, serverUpdatedAt INTEGER)''');
    }));
    final record = testRecord('g1', points: 3);
    await db.insert('geo_data', _v8Row(record));
    await db.close();

    expect(_json((await service.getGeoDataById('g1'))!), _json(record));
  });

  test('a failed upgrade leaves the v8 database as it was', () async {
    await createV8Database((db) async {
      await _seed(db);
      // Nama tabel sementara migrasi sudah terpakai: upgrade gagal setelah koordinat disalin.
      await db.execute('CREATE TABLE geo_data_v9 (x INTEGER)');
    });

    await expectLater(service.database, throwsA(anything));
    await service.close();

    final db = await databaseFactory.openDatabase(await appDatabasePath(),
        options: OpenDatabaseOptions(readOnly: true));
    expect(await db.getVersion(), 8);
    expect(await db.rawQuery("SELECT name FROM sqlite_master WHERE name = 'geo_data_geometry'"), isEmpty);
    final points = await db.rawQuery("SELECT length(points) AS n FROM geo_data WHERE id = 'track'");
    expect(points.single['n'] as int, greaterThan(3000000));
    expect(Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM geo_data')), 6);
    await db.close();
    expect(File('${await appDatabasePath()}.pre-v9.bak').existsSync(), isTrue,
        reason: 'the copy stays while the upgrade has not succeeded');
  });

  test('a copy of the v8 file is made before upgrading and removed once every record reads back',
      () async {
    final path = await appDatabasePath();
    final backup = File('$path.pre-v9.bak');
    var copied = false;
    DatabaseService.debugBeforeOpen = () => copied = copied || backup.existsSync();
    addTearDown(() => DatabaseService.debugBeforeOpen = null);
    await createV8Database(_seedReadable);

    await service.database;

    expect(copied, isTrue);
    expect(backup.existsSync(), isFalse);
  });

  test('the copy is kept while a record cannot be read, and a fresh install makes none', () async {
    await createV8Database(_seed); // berisi satu baris rusak
    final path = await appDatabasePath();

    await service.database;
    final backup = File('$path.pre-v9.bak');
    expect(backup.existsSync(), isTrue);
    final copy = await databaseFactory.openDatabase(backup.path,
        options: OpenDatabaseOptions(readOnly: true));
    expect(await copy.getVersion(), 8);
    expect(Sqflite.firstIntValue(await copy.rawQuery('SELECT COUNT(*) FROM geo_data')), 6);
    await copy.close();

    await useTestSqlite();
    await service.database;
    expect(File('${await appDatabasePath()}.pre-v9.bak').existsSync(), isFalse);
  });

  test('every write and delete keeps one geometry row per record', () async {
    final db = await service.database;
    await service.saveGeoData(testRecord('a', points: 2));
    await service.saveGeoData(testRecord('a', points: 7));
    await service.saveGeoData(testRecord('b'));
    await service.saveGeoData(testRecord('c', projectId: 'p2'));
    await service.saveGeoDataIfUnchanged(testRecord('b', points: 4, updatedAt: DateTime.utc(2027)),
        expectedUpdatedAt: testRecord('b').updatedAt);
    await _expectNoOrphans(db);
    final b = await db.query('geo_data_geometry', where: "geoDataId = 'b'");
    expect(b.single['pointCount'], 4);
    expect((await db.query('geo_data_geometry', where: "geoDataId = 'a'")).single['pointCount'], 7);

    await service.deleteGeoData('a');
    await _expectNoOrphans(db);
    await service.deleteProject('p2');
    await _expectNoOrphans(db);
    await service.deleteGeoDataBatch(['b']);
    await _expectNoOrphans(db);
    await service.saveGeoData(testRecord('d'));
    await service.clearAllData();
    expect(await db.query('geo_data_geometry'), isEmpty);
  });

  test('deleting a project also removes its sync conflicts', () async {
    await service.saveGeoData(testRecord('c', projectId: 'p2'));
    await service.saveSyncConflict(SyncConflict(
        geoDataId: 'c', projectId: 'p2', serverJson: const {'id': 'c'}, detectedAt: DateTime.utc(2026)));
    await service.deleteProject('p2');
    expect(await service.getSyncConflicts(), isEmpty);
  });
}
