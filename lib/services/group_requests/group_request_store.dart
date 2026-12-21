import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../../models/group_request.dart';
import '../database_service.dart';

/// Antrean permintaan project group dan salinan daftar group di HP. Setiap pembacaan dibatasi
/// pada satu username, supaya ganti akun tidak mengirim atau menampilkan milik orang lain.
class GroupRequestStore {
  GroupRequestStore([DatabaseService? db]) : _db = db ?? DatabaseService();

  static final GroupRequestStore instance = GroupRequestStore();

  final DatabaseService _db;

  /// Naik setiap ada perubahan, supaya layar yang terbuka memuat ulang.
  final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static const _requests = 'group_requests';
  static const _groups = 'open_groups';

  static Future<void> createTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_requests (
        id TEXT PRIMARY KEY,
        projectId TEXT NOT NULL,
        groupId INTEGER,
        groupName TEXT NOT NULL,
        username TEXT NOT NULL,
        createdAt INTEGER NOT NULL,
        note TEXT,
        status TEXT,
        localState TEXT,
        sendAttempted INTEGER NOT NULL DEFAULT 0,
        errorCode TEXT,
        errorMessage TEXT,
        errorIssues TEXT,
        decidedAt INTEGER,
        decisionNote TEXT,
        inGroup INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_group_requests_project ON $_requests(username, projectId)');
    // Satu baris: daftar terakhir dari server. Tanpa baris = belum diambil atau server belum
    // mendukung.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $_groups (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        groupsJson TEXT NOT NULL,
        fetchedAt INTEGER NOT NULL
      )
    ''');
  }

  static String userKey(String username) => username.trim().toLowerCase();

  Future<List<GroupRequest>> _query(String where, List<Object?> args, {String? orderBy}) async {
    final db = await _db.database;
    final rows = await db.query(_requests, where: where, whereArgs: args, orderBy: orderBy);
    return rows.map(GroupRequest.fromRow).toList();
  }

  /// Permintaan [username] untuk satu project, terbaru dulu.
  Future<List<GroupRequest>> forProject(String username, String projectId) => _query(
      'username = ? AND projectId = ?', [userKey(username), projectId],
      orderBy: 'createdAt DESC');

  /// Kiriman dan pembatalan yang antre, terlama dulu.
  Future<List<GroupRequest>> queued(String username) => _query(
      'username = ? AND localState IN (?, ?)',
      [userKey(username), GroupRequestLocal.queued.name, GroupRequestLocal.cancelQueued.name],
      orderBy: 'createdAt');

  Future<int> queuedCount(String username) async => (await queued(username)).length;

  Future<GroupRequest?> byId(String id) async => (await _query('id = ?', [id])).firstOrNull;

  Future<void> save(GroupRequest request) async {
    final db = await _db.database;
    await db.insert(_requests, {...request.toRow(), 'username': userKey(request.username)},
        conflictAlgorithm: ConflictAlgorithm.replace);
    changes.value++;
  }

  Future<void> delete(String id) async {
    final db = await _db.database;
    await db.delete(_requests, where: 'id = ?', whereArgs: [id]);
    changes.value++;
  }

  /// Ganti salinan lokal dengan [server]. Pembatalan yang antre tetap antre selama server masih
  /// `pending`. Bila [complete], baris server yang tidak ada lagi di daftar dihapus.
  Future<void> applyServer(String username, List<GroupRequest> server,
      {required bool complete}) async {
    final key = userKey(username);
    final db = await _db.database;
    await db.transaction((txn) async {
      final local = {
        for (final row in await txn.query(_requests, where: 'username = ?', whereArgs: [key]))
          row['id'] as String: GroupRequest.fromRow(row),
      };
      for (final r in server) {
        final keepCancel =
            local[r.id]?.local == GroupRequestLocal.cancelQueued && r.status == 'pending';
        final row = keepCancel ? r.copyWith(local: GroupRequestLocal.cancelQueued) : r;
        await txn.insert(_requests, {...row.toRow(), 'username': key},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (!complete) return;
      final ids = {for (final r in server) r.id};
      for (final r in local.values) {
        if (r.status != null && !ids.contains(r.id)) {
          await txn.delete(_requests, where: 'id = ?', whereArgs: [r.id]);
        }
      }
    });
    changes.value++;
  }

  /// Daftar group terakhir; null bila belum pernah diambil atau server belum mendukung.
  Future<OpenGroupList?> openGroups() async {
    final db = await _db.database;
    final row = (await db.query(_groups, limit: 1)).firstOrNull;
    if (row == null) return null;
    return OpenGroupList(
      OpenGroup.listFromJson(jsonDecode(row['groupsJson'] as String)),
      DateTime.fromMillisecondsSinceEpoch(row['fetchedAt'] as int),
    );
  }

  Future<void> saveOpenGroups(OpenGroupList list) async {
    final db = await _db.database;
    await db.insert(
        _groups,
        {
          'id': 1,
          'groupsJson': jsonEncode([for (final g in list.groups) g.toJson()]),
          'fetchedAt': list.fetchedAt.millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
    changes.value++;
  }

  Future<void> clearOpenGroups() async {
    final db = await _db.database;
    if (await db.delete(_groups) > 0) changes.value++;
  }

  /// Hapus permintaan yang belum diterima server milik project yang dihapus dari HP. Yang sudah
  /// di server tetap berlaku di sana.
  static Future<void> deleteUnsentForProject(DatabaseExecutor db, String projectId) => db.delete(
      _requests,
      where: 'projectId = ? AND status IS NULL AND localState IN (?, ?)',
      whereArgs: [projectId, GroupRequestLocal.queued.name, GroupRequestLocal.failed.name]);

  static Future<void> clearAll(DatabaseExecutor db) async {
    await db.delete(_requests);
    await db.delete(_groups);
  }
}
