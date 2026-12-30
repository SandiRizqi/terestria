import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../../models/assignment.dart';
import '../database_service.dart';

/// Salinan tugas dan targetnya di HP, supaya bisa dikerjakan offline. Isi server disimpan sebagai
/// JSON apa adanya: field baru dari server tidak butuh migrasi. Setiap pembacaan dibatasi pada
/// satu username.
class AssignmentStore {
  AssignmentStore([DatabaseService? db]) : _db = db ?? DatabaseService();

  static final AssignmentStore instance = AssignmentStore();

  final DatabaseService _db;

  /// Naik setiap ada perubahan, supaya layar yang terbuka memuat ulang.
  final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static const _lists = 'assignment_lists';
  static const _assignments = 'assignments';
  static const _targets = 'assignment_targets';

  static Future<void> createTables(DatabaseExecutor db) async {
    // Satu baris per user yang daftarnya pernah diambil. Tanpa baris = server belum mendukung.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_lists (
        username TEXT PRIMARY KEY,
        fetchedAt INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_assignments (
        username TEXT NOT NULL,
        id TEXT NOT NULL,
        projectId TEXT NOT NULL,
        json TEXT NOT NULL,
        targetsVersion TEXT,
        PRIMARY KEY (username, id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_targets (
        username TEXT NOT NULL,
        assignmentId TEXT NOT NULL,
        id TEXT NOT NULL,
        json TEXT NOT NULL,
        PRIMARY KEY (username, assignmentId, id)
      )
    ''');
  }

  static Future<void> clearAll(DatabaseExecutor db) async {
    for (final table in const [_lists, _assignments, _targets]) {
      await db.delete(table);
    }
  }

  static String userKey(String username) => username.trim().toLowerCase();

  /// Kapan daftar terakhir diambil; null = belum pernah, atau server belum mendukung.
  Future<DateTime?> fetchedAt(String username) async {
    final db = await _db.database;
    final row = (await db.query(_lists, where: 'username = ?', whereArgs: [userKey(username)]))
        .firstOrNull;
    return row == null ? null : DateTime.fromMillisecondsSinceEpoch(row['fetchedAt'] as int);
  }

  Future<List<Map<String, Object?>>> _rows(String username) async => (await _db.database)
      .query(_assignments, where: 'username = ?', whereArgs: [userKey(username)]);

  static Assignment _read(Map<String, Object?> row) =>
      Assignment.fromJson(Map<String, dynamic>.from(jsonDecode(row['json'] as String) as Map));

  Future<List<Assignment>> list(String username) async =>
      [for (final row in await _rows(username)) _read(row)];

  Future<Assignment?> byId(String username, String id) async =>
      (await list(username)).where((a) => a.id == id).firstOrNull;

  Future<Assignment?> byProject(String username, String projectId) async =>
      (await list(username)).where((a) => a.projectId == projectId).firstOrNull;

  /// `{id: versi target di HP}`; null = target belum diunduh.
  Future<Map<String, String?>> targetVersions(String username) async => {
        for (final row in await _rows(username))
          row['id'] as String: row['targetsVersion'] as String?,
      };

  Future<List<AssignmentTarget>> targets(String username, String assignmentId) async {
    final rows = await (await _db.database).query(_targets,
        where: 'username = ? AND assignmentId = ?', whereArgs: [userKey(username), assignmentId]);
    return [
      for (final row in rows)
        AssignmentTarget.fromJson(
            Map<String, dynamic>.from(jsonDecode(row['json'] as String) as Map)),
    ];
  }

  /// Ganti daftar tugas dengan [server]. Tugas yang tidak ada lagi (dikeluarkan) dihapus beserta
  /// targetnya; titik yang sudah direkam tetap ada di project-nya.
  Future<void> saveList(String username, List<Map<String, dynamic>> server, DateTime now) async {
    final key = userKey(username);
    final db = await _db.database;
    await db.transaction((txn) async {
      final versions = {
        for (final row in await txn.query(_assignments, where: 'username = ?', whereArgs: [key]))
          row['id'] as String: row['targetsVersion'],
      };
      await txn.delete(_assignments, where: 'username = ?', whereArgs: [key]);
      for (final json in server) {
        final a = Assignment.fromJson(json);
        await txn.insert(
            _assignments,
            {
              'username': key,
              'id': a.id,
              'projectId': a.projectId,
              'json': jsonEncode(json),
              'targetsVersion': versions.remove(a.id),
            },
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final id in versions.keys) {
        await txn.delete(_targets,
            where: 'username = ? AND assignmentId = ?', whereArgs: [key, id]);
      }
      await txn.insert(_lists, {'username': key, 'fetchedAt': now.millisecondsSinceEpoch},
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
    changes.value++;
  }

  Future<void> saveTargets(String username, String assignmentId, String version,
      List<Map<String, dynamic>> server) async {
    final key = userKey(username);
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.delete(_targets,
          where: 'username = ? AND assignmentId = ?', whereArgs: [key, assignmentId]);
      final batch = txn.batch();
      for (final json in server) {
        batch.insert(
            _targets,
            {
              'username': key,
              'assignmentId': assignmentId,
              'id': AssignmentTarget.fromJson(json).id,
              'json': jsonEncode(json),
            },
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
      await txn.update(_assignments, {'targetsVersion': version},
          where: 'username = ? AND id = ?', whereArgs: [key, assignmentId]);
    });
    changes.value++;
  }

  /// Titik untuk target [targetId] sudah diterima server. Versi target dikosongkan supaya
  /// pengambilan berikutnya mengganti tebakan ini dengan status dari server.
  Future<void> markSubmitted(String targetId, String? doneBy) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      for (final row in await txn.query(_targets, where: 'id = ?', whereArgs: [targetId])) {
        final json = Map<String, dynamic>.from(jsonDecode(row['json'] as String) as Map);
        if (Assignment.targetStatus(json['status']) == TargetStatus.approved) continue;
        final key = [row['username'], row['assignmentId']];
        await txn.update(
            _targets,
            {'json': jsonEncode({...json, 'status': TargetStatus.submitted.name, 'doneBy': doneBy})},
            where: 'username = ? AND assignmentId = ? AND id = ?',
            whereArgs: [...key, targetId]);
        await txn.update(_assignments, {'targetsVersion': null},
            where: 'username = ? AND id = ?', whereArgs: key);
      }
    });
    changes.value++;
  }
}
