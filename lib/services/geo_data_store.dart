import 'package:sqflite/sqflite.dart';

import '../models/geo_data_model.dart';
import 'database_service.dart';
import 'large_column_reader.dart';

/// Satu-satunya pintu ke tabel record (tasks/spec-locimap-port.md P4). Semua penulisan, penghapusan
/// dan pembacaan record lewat kelas ini, jadi koordinat dan atribut selalu berubah bersama saat
/// koordinat pindah ke tabel sendiri. `test/services/geo_data_store_guard_test.dart` menolak SQL
/// tabel record di berkas lain.
///
/// [db] boleh database atau transaksi yang sedang berjalan. Operasi yang terdiri dari beberapa
/// pernyataan SQL harus dipanggil di dalam transaksi bila harus atomik.
class GeoDataStore {
  GeoDataStore(this.db);

  final DatabaseExecutor db;

  static const _table = 'geo_data';

  /// Batas id per pernyataan `IN (...)`: di bawah batas parameter SQLite lama (999).
  static const _chunk = 500;

  /// Simpan [record] (baru atau ganti seluruhnya).
  Future<void> put(GeoData record) => db.insert(_table, DatabaseService.geoDataToRow(record),
      conflictAlgorithm: ConflictAlgorithm.replace);

  /// Tulis [record] hanya bila baris di DB masih ber-`updatedAt` [expectedUpdatedAt]. False bila
  /// record sudah berubah atau terhapus.
  Future<bool> putIfUnchanged(GeoData record, {required DateTime expectedUpdatedAt}) async {
    final row = DatabaseService.geoDataToRow(record)..remove('id');
    final count = await db.update(_table, row,
        where: 'id = ? AND updatedAt = ?',
        whereArgs: [record.id, expectedUpdatedAt.millisecondsSinceEpoch]);
    return count > 0;
  }

  /// Ubah kolom atribut atau status record [id]. Koordinat hanya berubah lewat [put].
  Future<int> update(String id, Map<String, Object?> values) {
    assert(!values.containsKey('points'), 'points change only through put()');
    return db.update(_table, values, where: 'id = ?', whereArgs: [id]);
  }

  /// Hapus record [ids] dan konflik sync-nya. Mengembalikan jumlah record yang terhapus.
  Future<int> deleteIds(List<String> ids) async {
    var deleted = 0;
    for (var start = 0; start < ids.length; start += _chunk) {
      final chunk = ids.sublist(start, start + _chunk < ids.length ? start + _chunk : ids.length);
      final marks = List.filled(chunk.length, '?').join(', ');
      deleted += await db.delete(_table, where: 'id IN ($marks)', whereArgs: chunk);
      await db.delete('sync_conflicts', where: 'geoDataId IN ($marks)', whereArgs: chunk);
    }
    return deleted;
  }

  /// Hapus semua record project [projectId]. Foreign key SQLite tidak selalu ditegakkan.
  Future<void> deleteProject(String projectId) =>
      db.delete(_table, where: 'projectId = ?', whereArgs: [projectId]);

  /// Hapus semua record.
  Future<void> clearAll() => db.delete(_table);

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
          table: _table,
          column: 'points',
          where: where,
          whereArgs: whereArgs,
          orderBy: orderBy,
          limit: limit);
    }
    return LargeColumnReader(executor.rawQuery, table: _table, column: 'points')
        .query(where: where, whereArgs: whereArgs, orderBy: orderBy, limit: limit);
  }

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
