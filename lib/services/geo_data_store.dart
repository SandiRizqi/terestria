import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/geo_data_model.dart';
import '../utils/app_logger.dart';
import '../utils/geometry_stats.dart';
import 'database_service.dart';
import 'large_column_reader.dart';

/// Satu-satunya pintu ke tabel record (tasks/spec-locimap-port.md P4). Semua penulisan, penghapusan
/// dan pembacaan record lewat kelas ini, jadi koordinat dan atribut selalu berubah bersama saat
/// koordinat pindah ke tabel sendiri. `test/services/geo_data_store_guard_test.dart` menolak SQL
/// tabel record di berkas lain.
///
/// Sejak DB v9 record disimpan di dua tabel: `geo_data` (atribut dan status) dan
/// `geo_data_geometry` (koordinat dan [GeometryStats], satu baris per record). View
/// `geo_data_full` menggabungkan keduanya untuk pembacaan record penuh.
///
/// [db] boleh database atau transaksi yang sedang berjalan. Operasi yang menulis kedua tabel
/// dijalankan dalam satu transaksi (lihat [_atomic]).
class GeoDataStore {
  GeoDataStore(this.db);

  final DatabaseExecutor db;

  static const _table = 'geo_data';
  static const _geometry = 'geo_data_geometry';
  static const _full = 'geo_data_full';

  /// Batas id per pernyataan `IN (...)`: di bawah batas parameter SQLite lama (999).
  static const _chunk = 500;

  // ==================== SKEMA ====================

  /// Kolom `geo_data` sejak v9, urut seperti di skema. `points` pindah ke [_geometry].
  static const _columns = <String, String>{
    'id': 'TEXT PRIMARY KEY',
    'projectId': 'TEXT NOT NULL',
    'formData': 'TEXT NOT NULL',
    'createdAt': 'INTEGER NOT NULL',
    'updatedAt': 'INTEGER NOT NULL',
    'isSynced': 'INTEGER DEFAULT 0',
    'syncedAt': 'INTEGER',
    'collectedBy': 'TEXT NOT NULL',
    'serverUpdatedAt': 'INTEGER',
    'lastSyncError': 'TEXT',
    'style': 'TEXT',
    // v10: versi form project saat record diisi (tasks/spec-sync-form-version.md).
    'formVersion': 'INTEGER',
    // v10: status verifikasi server dan alasan penolakan (tasks/spec-sync-needs-fixing.md).
    'lastSyncErrorCode': 'TEXT',
    'verificationStatus': 'TEXT',
    'verificationNote': 'TEXT',
    'verifiedBy': 'TEXT',
    'validationErrors': 'TEXT',
    'rejectedWhileEditing': 'INTEGER DEFAULT 0',
    // v10: dihapus di server saat HP masih punya edit (tasks/spec-sync-server-deleted.md).
    'deletedOnServer': 'INTEGER DEFAULT 0',
    // v12: target penugasan yang dikerjakan titik ini.
    'targetId': 'TEXT',
  };

  /// Kolom `geo_data` yang ditambahkan sesudah v9 (DB v10 dan v12). Test skema lama membuang kolom ini
  /// dari [DatabaseService.geoDataToRow].
  static const columnsAddedAfterV9 = [
    'formVersion',
    'lastSyncErrorCode',
    'verificationStatus',
    'verificationNote',
    'verifiedBy',
    'validationErrors',
    'rejectedWhileEditing',
    'deletedOnServer',
    'targetId',
  ];

  static String _createRecordsSql(String name) => 'CREATE TABLE $name (\n'
      '${_columns.entries.map((e) => '  ${e.key} ${e.value},').join('\n')}\n'
      '  FOREIGN KEY (projectId) REFERENCES projects(id) ON DELETE CASCADE\n)';

  static const _createGeometrySql = '''
CREATE TABLE $_geometry (
  geoDataId TEXT PRIMARY KEY,
  points TEXT NOT NULL,
  pointCount INTEGER NOT NULL DEFAULT 0,
  minLat REAL,
  minLng REAL,
  maxLat REAL,
  maxLng REAL,
  lengthMeters REAL,
  areaSqMeters REAL
)''';

  static const _indexes = [
    'CREATE INDEX idx_geo_data_projectId ON $_table(projectId)',
    'CREATE INDEX idx_geo_data_createdAt ON $_table(createdAt)',
    'CREATE INDEX idx_geo_data_isSynced ON $_table(isSynced)',
  ];

  /// Record tanpa baris geometri (seharusnya tidak ada) tampil dengan `points` NULL dan dilewati
  /// sebagai baris tak terbaca, bukan record tanpa titik yang bisa tersimpan ulang kosong.
  static const _createViewSql = '''
CREATE VIEW $_full AS
  SELECT g.*, m.points AS points
  FROM $_table g LEFT JOIN $_geometry m ON m.geoDataId = g.id''';

  /// Skema record untuk instalasi baru (v9).
  static Future<void> createTables(DatabaseExecutor db) async {
    await db.execute(_createRecordsSql(_table));
    for (final sql in _indexes) {
      await db.execute(sql);
    }
    await db.execute(_createGeometrySql);
    await db.execute(_createViewSql);
  }

  /// Upgrade v8 → v9: koordinat pindah ke [_geometry], `geo_data` dibangun ulang tanpa `points`
  /// (create-copy-drop-rename; `DROP COLUMN` butuh SQLite 3.35). Berjalan di transaksi
  /// `onUpgrade`: gagal di mana pun → DB tetap v8.
  static Future<void> migrateToV9(DatabaseExecutor db) async {
    final before = await _countRows(db, _table);

    await db.execute(_createGeometrySql);
    // Salinan di dalam SQLite: baris besar tidak melewati CursorWindow Android.
    await db.execute('INSERT INTO $_geometry (geoDataId, points) '
        "SELECT id, COALESCE(points, '[]') FROM $_table");

    // Kolom yang benar-benar ada (DB lama mendapat kolom lewat ALTER TABLE, urutannya bisa beda).
    final existing = {
      for (final c in await db.rawQuery('PRAGMA table_info($_table)')) c['name'] as String,
    };
    final copy = _columns.keys.where(existing.contains).join(', ');
    await db.execute(_createRecordsSql('geo_data_v9'));
    await db.execute('INSERT INTO geo_data_v9 ($copy) SELECT $copy FROM $_table');
    await db.execute('DROP TABLE $_table');
    await db.execute('ALTER TABLE geo_data_v9 RENAME TO $_table');
    for (final sql in _indexes) {
      await db.execute(sql);
    }
    await db.execute(_createViewSql);

    final records = await _countRows(db, _table);
    final geometries = await _countRows(db, _geometry);
    if (records != before || geometries != before) {
      throw StateError('geometry split lost rows: $before records before, '
          '$records records and $geometries geometries after');
    }
    await _fillStats(db);
  }

  static Future<int> _countRows(DatabaseExecutor db, String table) async =>
      Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table')) ?? 0;

  /// `pointCount` untuk koordinat yang tidak terbaca: daftar melewatinya seperti baris rusak.
  static const unreadablePoints = -1;

  /// Isi [GeometryStats] semua baris geometri, 200 baris per putaran. Koordinat rusak dibiarkan
  /// apa adanya dengan `pointCount` [unreadablePoints]; record itu tetap tercatat "tidak terbaca".
  static Future<void> _fillStats(DatabaseExecutor db) async {
    final reader = LargeColumnReader(db.rawQuery,
        table: _geometry, column: 'points', keyColumn: 'geoDataId');
    var after = '';
    while (true) {
      final rows = await reader.query(
          where: 'geoDataId > ?', whereArgs: [after], orderBy: 'geoDataId', limit: 200);
      if (rows.isEmpty) return;
      for (final row in rows) {
        final id = row['geoDataId'] as String;
        final stats = _statsOf(id, row['points']);
        await db.update(_geometry, stats?.toColumns() ?? {'pointCount': unreadablePoints},
            where: 'geoDataId = ?', whereArgs: [id]);
      }
      after = rows.last['geoDataId'] as String;
    }
  }

  static GeometryStats? _statsOf(String id, Object? raw) {
    try {
      final list = jsonDecode(raw as String) as List;
      return GeometryStats.of([
        for (final p in list) GeoPoint.fromJson(Map<String, dynamic>.from(p as Map)),
      ]);
    } catch (e) {
      logWarn('geo_data $id: unreadable points kept as they are ($e)', tag: 'DB');
      return null;
    }
  }

  /// Jumlah record tanpa baris geometri yang terbaca. Nol = semua record utuh setelah upgrade.
  Future<int> unreadableCount() async {
    final rows = await db.rawQuery('''
      SELECT COUNT(*) FROM $_table g LEFT JOIN $_geometry m ON m.geoDataId = g.id
      WHERE m.geoDataId IS NULL OR m.pointCount < 0''');
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  // ==================== TULIS ====================

  /// Jalankan [action] dalam transaksi bila [db] belum di dalam transaksi, supaya kedua tabel
  /// selalu berubah bersama.
  Future<T> _atomic<T>(Future<T> Function(GeoDataStore store) action) {
    final executor = db;
    if (executor is Database) {
      return executor.transaction((txn) => action(GeoDataStore(txn)));
    }
    return action(this);
  }

  /// Record daftar tanpa titik: menyimpannya akan menimpa koordinat dengan kosong.
  static void _refuseOmitted(GeoData record) {
    if (record.pointsOmitted) {
      throw StateError('GeoData ${record.id} was loaded without its points and cannot be saved');
    }
  }

  static Map<String, Object?> _geometryRow(GeoData record, Map<String, Object?> row) => {
        'geoDataId': record.id,
        'points': row['points'],
        ...GeometryStats.of(record.points).toColumns(),
      };

  /// Simpan [record] (baru atau ganti seluruhnya) ke kedua tabel.
  Future<void> put(GeoData record) => _atomic((s) async {
        _refuseOmitted(record);
        final row = DatabaseService.geoDataToRow(record);
        final geometry = _geometryRow(record, row);
        row.remove('points');
        await s.db.insert(_table, row, conflictAlgorithm: ConflictAlgorithm.replace);
        await s.db.insert(_geometry, geometry, conflictAlgorithm: ConflictAlgorithm.replace);
      });

  /// Tulis [record] hanya bila baris di DB masih ber-`updatedAt` [expectedUpdatedAt]. False bila
  /// record sudah berubah atau terhapus.
  Future<bool> putIfUnchanged(GeoData record, {required DateTime expectedUpdatedAt}) =>
      _atomic((s) async {
        _refuseOmitted(record);
        final row = DatabaseService.geoDataToRow(record);
        final geometry = _geometryRow(record, row);
        row
          ..remove('id')
          ..remove('points');
        final count = await s.db.update(_table, row,
            where: 'id = ? AND updatedAt = ?',
            whereArgs: [record.id, expectedUpdatedAt.millisecondsSinceEpoch]);
        if (count == 0) return false;
        await s.db.insert(_geometry, geometry, conflictAlgorithm: ConflictAlgorithm.replace);
        return true;
      });

  /// Tambahkan kolom [_columns] yang belum ada di `geo_data` (upgrade v10+). Hanya menambah;
  /// view [_full] memakai `g.*`, jadi ikut melihat kolom baru.
  static Future<void> addMissingColumns(DatabaseExecutor db) async {
    final info = await db.rawQuery('PRAGMA table_info($_table)');
    for (final column in DatabaseService.missingColumns(info, _columns.keys)) {
      await db.execute('ALTER TABLE $_table ADD COLUMN $column ${_columns[column]}');
    }
  }

  /// Ubah kolom atribut atau status record yang cocok dengan [where].
  Future<int> updateWhere(Map<String, Object?> values,
      {required String where, List<Object?>? whereArgs}) {
    assert(!values.containsKey('points'), 'points change only through put()');
    return db.update(_table, values, where: where, whereArgs: whereArgs);
  }

  /// Ubah kolom atribut atau status record [id]. Koordinat hanya berubah lewat [put].
  Future<int> update(String id, Map<String, Object?> values) {
    assert(!values.containsKey('points'), 'points change only through put()');
    return db.update(_table, values, where: 'id = ?', whereArgs: [id]);
  }

  /// Hapus record [ids], geometrinya, dan konflik sync-nya. Mengembalikan jumlah record yang
  /// terhapus.
  Future<int> deleteIds(List<String> ids) async {
    var deleted = 0;
    for (var start = 0; start < ids.length; start += _chunk) {
      final chunk = ids.sublist(start, start + _chunk < ids.length ? start + _chunk : ids.length);
      final marks = List.filled(chunk.length, '?').join(', ');
      deleted += await db.delete(_table, where: 'id IN ($marks)', whereArgs: chunk);
      await db.delete(_geometry, where: 'geoDataId IN ($marks)', whereArgs: chunk);
      await db.delete('sync_conflicts', where: 'geoDataId IN ($marks)', whereArgs: chunk);
    }
    return deleted;
  }

  /// Hapus semua record project [projectId], geometrinya, dan konfliknya. Foreign key SQLite
  /// tidak selalu ditegakkan.
  Future<void> deleteProject(String projectId) => _atomic((s) async {
        await s.db.delete('sync_conflicts', where: 'projectId = ?', whereArgs: [projectId]);
        await s.db.delete(_geometry,
            where: 'geoDataId IN (SELECT id FROM $_table WHERE projectId = ?)',
            whereArgs: [projectId]);
        await s.db.delete(_table, where: 'projectId = ?', whereArgs: [projectId]);
      });

  /// Hapus semua record dan geometrinya.
  Future<void> clearAll() => _atomic((s) async {
        await s.db.delete(_geometry);
        await s.db.delete(_table);
      });

  Future<int> count({String? where, List<Object?>? whereArgs}) async {
    final rows = await db.rawQuery(
        'SELECT COUNT(*) AS count FROM $_table${where == null ? '' : ' WHERE $where'}', whereArgs);
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  /// Kolom [columns] tanpa koordinat.
  Future<List<Map<String, Object?>>> attributes({
    required List<String> columns,
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
  }) {
    assert(!columns.contains('points'), 'use full() for coordinates');
    return db.query(_table, columns: columns, where: where, whereArgs: whereArgs, orderBy: orderBy);
  }

  /// Baris lengkap seperti [DatabaseService.geoDataToRow], termasuk `points`. Koordinat besar
  /// dibaca per potongan (batas CursorWindow Android, lihat [LargeColumnReader]). Pada database,
  /// semua potongan dibaca dalam satu transaksi; pada transaksi, di transaksi itu.
  Future<List<Map<String, dynamic>>> full({
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
    int? limit,
  }) {
    final executor = db;
    if (executor is Database) {
      return readLargeColumnRows(executor,
          table: _full,
          column: 'points',
          where: where,
          whereArgs: whereArgs,
          orderBy: orderBy,
          limit: limit);
    }
    return LargeColumnReader(executor.rawQuery, table: _full, column: 'points')
        .query(where: where, whereArgs: whereArgs, orderBy: orderBy, limit: limit);
  }

  /// Baris record untuk daftar: kolom atribut dan statistik geometri, tanpa `points`.
  /// Record tanpa baris geometri (seharusnya tidak ada) mendapat `pointCount` NULL.
  Future<List<Map<String, Object?>>> listRows({
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
  }) =>
      db.rawQuery(
          'SELECT g.*, m.pointCount, m.minLat, m.minLng, m.maxLat, m.maxLng, '
          'm.lengthMeters, m.areaSqMeters '
          'FROM $_table g LEFT JOIN $_geometry m ON m.geoDataId = g.id'
          '${where == null ? '' : ' WHERE $where'}'
          '${orderBy == null ? '' : ' ORDER BY $orderBy'}',
          whereArgs);

  /// Ringkasan per project: jumlah, belum ter-upload, gagal push, terbaru.
  Future<List<Map<String, Object?>>> projectStats() => db.rawQuery('''
      SELECT projectId,
             COUNT(*) AS total,
             SUM(CASE WHEN isSynced = 0 THEN 1 ELSE 0 END) AS unsynced,
             SUM(CASE WHEN isSynced = 0 AND lastSyncError IS NOT NULL
                       AND lastSyncError != '' THEN 1 ELSE 0 END) AS failed,
             MAX(updatedAt) AS lastUpdated
      FROM $_table
      GROUP BY projectId
    ''');
}
