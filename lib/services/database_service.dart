import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../utils/ios_container.dart';
import '../models/project_model.dart';
import '../models/feature_style.dart';
import '../models/geo_data_model.dart';
import '../models/form_field_model.dart';
import '../models/layer_model.dart';
import '../models/notification_model.dart';
import '../models/sync_conflict.dart';
import '../utils/app_logger.dart';
import '../utils/project_list.dart';
import '../utils/geometry_stats.dart';
import 'assignments/assignment_store.dart';
import 'geo_data_store.dart';
import 'group_requests/group_request_store.dart';
import 'large_column_reader.dart';
import '../utils/unreadable_records.dart';
import 'tracking/session_repository.dart';

/// Akses DB ditolak karena reset logout sedang berjalan.
class DatabaseResetInProgress implements Exception {
  const DatabaseResetInProgress();
  @override
  String toString() =>
      'DatabaseResetInProgress: the local database is being cleared (logout)';
}

/// Hapus record [ids] dan konflik sync-nya lewat [db] (panggil di dalam
/// transaksi). Mengembalikan jumlah record yang terhapus.
Future<int> deleteGeoDataRows(DatabaseExecutor db, List<String> ids) =>
    GeoDataStore(db).deleteIds(ids);

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  factory DatabaseService() => _instance;
  DatabaseService._internal();

  static Database? _database;
  static const int _databaseVersion = 13;

  /// Versi skema DB (dicantumkan di info log diagnostik).
  static const int schemaVersion = _databaseVersion;
  static const String _databaseName = 'geoform.db';

  /// Nama berkas DB utama (reset logout menghapus `geoform.db*`).
  static const String databaseName = _databaseName;

  /// Tutup koneksi (reset logout) — akses berikutnya membuka/membuat DB baru.
  Future<void> close() async {
    final db = _database;
    _database = null;
    _opening = null;
    await db?.close();
  }

  static bool _lockedForReset = false;
  static int _generation = 0; // naik tiap kunci → open yang sedang jalan basi

  /// True selama reset logout (DB ditutup & tak boleh dibuka ulang).
  static bool get isLockedForReset => _lockedForReset;

  /// Tutup koneksi dan KUNCI DB selama reset logout: akses [database]
  /// melempar [DatabaseResetInProgress] alih-alih membuat `geoform.db` baru.
  /// Penulis yang terlambat (pull/sync yang melewati batas tunggu logout)
  /// gagal & tercatat, bukan menulis data user lama ke DB user berikutnya.
  Future<void> lockForReset() async {
    _lockedForReset = true;
    _generation++;
    await close();
  }

  /// Buka kunci setelah reset selesai (langkah terakhir reset).
  void unlockAfterReset() => _lockedForReset = false;

  Future<Database> get database async {
    if (_lockedForReset) throw const DatabaseResetInProgress();
    if (_database != null) return _database!;
    final generation = _generation;
    final db = await _open();
    // Dikunci saat open berjalan → handle ini menunjuk berkas yang akan
    // dihapus; jangan dipakai.
    if (_lockedForReset || generation != _generation) {
      await db.close();
      throw const DatabaseResetInProgress();
    }
    return _database ??= db;
  }

  static Future<Database>? _opening;

  /// Permintaan yang datang selagi DB dibuka menunggu pembukaan yang sama.
  Future<Database> _open() {
    final running = _opening;
    if (running != null) return running;
    late final Future<Database> opening;
    opening = _initDatabase().whenComplete(() {
      if (identical(_opening, opening)) _opening = null;
    });
    return _opening = opening;
  }

  Future<Database> _initDatabase() async {
    String path = join(await getDatabasesPath(), _databaseName);
    await _backupBeforeGeometrySplit(path);
    debugBeforeOpen?.call();

    final db = await openDatabase(
      path,
      version: _databaseVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    await _dropBackupWhenReadable(db, path);
    return db;
  }

  /// Test: dipanggil setelah salinan cadangan dibuat, sebelum DB dibuka.
  @visibleForTesting
  static void Function()? debugBeforeOpen;

  /// Berkas cadangan DB sebelum upgrade ke v9 (tasks/spec-locimap-port.md P4). Ikut terhapus saat
  /// reset logout karena namanya diawali [databaseName].
  static String backupPath(String path) => '$path.pre-v9.bak';

  /// Berkas pendamping SQLite yang bisa memuat perubahan yang belum masuk berkas utama.
  static const _sidecars = ['-wal', '-journal'];

  /// Salin berkas DB versi lama sebelum dibuka sebagai v9. Gagal menyalin tidak menghentikan
  /// app: upgrade sendiri berjalan di transaksi, jadi gagal = DB tetap v8.
  Future<void> _backupBeforeGeometrySplit(String path) async {
    try {
      if (!await databaseExists(path)) return;
      // Koneksi terpisah: default-nya berbagi koneksi per path, sehingga
      // close() di bawah bisa menutup DB utama yang sedang dipakai.
      final old = await openReadOnlyDatabase(path, singleInstance: false);
      final version = await old.getVersion();
      await old.close();
      if (version >= 9 || version == 0) return;
      final backup = backupPath(path);
      await File(path).copy(backup);
      for (final suffix in _sidecars) {
        final side = File('$path$suffix');
        if (side.existsSync()) await side.copy('$backup$suffix');
      }
      logInfo('Database v$version copied before the geometry split', tag: 'DB');
    } catch (e) {
      logWarn('Could not copy the database before upgrading: $e', tag: 'DB');
    }
  }

  /// Hapus cadangan setelah v9 terbuka dan setiap record punya koordinat yang terbaca. Bila ada
  /// record yang tak terbaca, cadangan disimpan untuk diperiksa (dihapus saat reset logout).
  Future<void> _dropBackupWhenReadable(Database db, String path) async {
    final backup = File(backupPath(path));
    try {
      if (!backup.existsSync()) return;
      final unreadable = await GeoDataStore(db).unreadableCount();
      if (unreadable > 0) {
        logWarn('$unreadable record(s) unreadable after the upgrade; keeping ${backup.path}',
            tag: 'DB');
        return;
      }
      backup.deleteSync();
      for (final suffix in _sidecars) {
        final side = File('${backup.path}$suffix');
        if (side.existsSync()) side.deleteSync();
      }
      logInfo('Database upgrade verified; copy removed', tag: 'DB');
    } catch (e) {
      logWarn('Could not check or remove the database copy: $e', tag: 'DB');
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    // Projects Table
    await db.execute('''
      CREATE TABLE projects (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT,
        geometryType TEXT NOT NULL,
        formFields TEXT NOT NULL,
        createdAt INTEGER NOT NULL,
        updatedAt INTEGER NOT NULL,
        isSynced INTEGER DEFAULT 0,
        syncedAt INTEGER,
        createdBy TEXT,
        collectors TEXT DEFAULT '[]',
        minAccuracy REAL,
        uniqueFields TEXT DEFAULT '[]',
        formVersion INTEGER,
        accessLost TEXT
      )
    ''');

    // Record: atribut dan koordinat di dua tabel (tasks/spec-locimap-port.md P4).
    await GeoDataStore.createTables(db);

    await db.execute('''
      CREATE INDEX idx_projects_isSynced ON projects(isSynced)
    ''');

    // Notifications Table
    await db.execute('''
      CREATE TABLE notifications (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        body TEXT NOT NULL,
        data TEXT,
        receivedAt INTEGER NOT NULL,
        isRead INTEGER DEFAULT 0
      )
    ''');

    // Create index for notifications
    await db.execute('''
      CREATE INDEX idx_notifications_receivedAt ON notifications(receivedAt)
    ''');
    
    await db.execute('''
      CREATE INDEX idx_notifications_isRead ON notifications(isRead)
    ''');

    // Tracking sessions (multi-project concurrent tracking)
    await _createTrackingTables(db);

    await _createSyncConflictsTable(db);

    await GroupRequestStore.createTables(db);

    await AssignmentStore.createTables(db);
  }

  /// Versi server dari record yang KONFLIK (server menolak push dengan 409,
  /// atau pull menemukan editan server & lokal). Disimpan sampai user memilih
  /// "Keep mine" / "Use server version". Idempoten.
  Future<void> _createSyncConflictsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_conflicts (
        geoDataId TEXT PRIMARY KEY,
        projectId TEXT NOT NULL,
        serverJson TEXT NOT NULL,
        detectedAt INTEGER NOT NULL
      )
    ''');
  }

  /// Kolom [required] yang belum ada menurut `PRAGMA table_info` (tak peka
  /// kapital) — agar `ALTER TABLE ADD COLUMN` idempoten saat upgrade.
  static List<String> missingColumns(
      List<Map<String, Object?>> tableInfo, Iterable<String> required) {
    final existing = {
      for (final row in tableInfo) row['name'].toString().toLowerCase(),
    };
    return [
      for (final c in required)
        if (!existing.contains(c.toLowerCase())) c,
    ];
  }

  /// Tabel persistensi sesi tracking (recovery setelah crash/kill). Idempoten
  /// (IF NOT EXISTS) agar aman dipanggil di _onCreate maupun _onUpgrade.
  Future<void> _createTrackingTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tracking_sessions (
        projectId TEXT PRIMARY KEY,
        projectJson TEXT NOT NULL,
        startedAt INTEGER NOT NULL,
        paused INTEGER NOT NULL DEFAULT 0,
        updatedAt INTEGER NOT NULL,
        provider TEXT NOT NULL DEFAULT 'phone',
        recordedMs INTEGER
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tracking_session_points (
        projectId TEXT NOT NULL,
        seq INTEGER NOT NULL,
        point TEXT NOT NULL,
        PRIMARY KEY (projectId, seq)
      )
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_tsp_project_seq
        ON tracking_session_points(projectId, seq)
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Handle database upgrades here
    if (oldVersion < 2) {
      // Add notifications table
      await db.execute('''
        CREATE TABLE notifications (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          body TEXT NOT NULL,
          data TEXT,
          receivedAt INTEGER NOT NULL,
          isRead INTEGER DEFAULT 0
        )
      ''');

      await db.execute('''
        CREATE INDEX idx_notifications_receivedAt ON notifications(receivedAt)
      ''');

      await db.execute('''
        CREATE INDEX idx_notifications_isRead ON notifications(isRead)
      ''');
    }

    if (oldVersion < 3) {
      // Add collectors column to existing projects table
      await db.execute('''
        ALTER TABLE projects ADD COLUMN collectors TEXT DEFAULT '[]'
      ''');
    }

    if (oldVersion < 4) {
      // Tabel persistensi sesi tracking (multi-project concurrent tracking)
      await _createTrackingTables(db);
    }

    if (oldVersion < 5) {
      // Sumber GPS per sesi (phone/emlid). Tabel dari v<4 sudah dibuat dengan
      // kolom ini di atas → cek dulu agar ALTER tak gagal (idempoten).
      final info = await db.rawQuery('PRAGMA table_info(tracking_sessions)');
      if (SessionRepository.needsProviderColumn(info)) {
        await db.execute(
            "ALTER TABLE tracking_sessions ADD COLUMN provider TEXT NOT NULL DEFAULT 'phone'");
      }
    }

    if (oldVersion < 6) {
      // Versi server per record (deteksi konflik) + alasan gagal push, dan
      // tabel konflik. Hanya MENAMBAH kolom/tabel — data lama utuh.
      final info = await db.rawQuery('PRAGMA table_info(geo_data)');
      const types = {'serverUpdatedAt': 'INTEGER', 'lastSyncError': 'TEXT'};
      for (final column in missingColumns(info, types.keys)) {
        await db.execute(
            'ALTER TABLE geo_data ADD COLUMN $column ${types[column]}');
      }
      await _createSyncConflictsTable(db);
    }

    if (oldVersion < 7) {
      // Style per feature (JSON, null = ikut default Settings). Hanya MENAMBAH
      // kolom — data lama utuh (style null).
      final info = await db.rawQuery('PRAGMA table_info(geo_data)');
      if (missingColumns(info, const ['style']).isNotEmpty) {
        await db.execute('ALTER TABLE geo_data ADD COLUMN style TEXT');
      }
    }

    if (oldVersion < 8) {
      // Aturan project: batas akurasi & kombinasi unik (null / '[]' = tanpa
      // aturan). Hanya MENAMBAH kolom — data lama utuh.
      final info = await db.rawQuery('PRAGMA table_info(projects)');
      const types = {'minAccuracy': 'REAL', 'uniqueFields': "TEXT DEFAULT '[]'"};
      for (final column in missingColumns(info, types.keys)) {
        await db.execute(
            'ALTER TABLE projects ADD COLUMN $column ${types[column]}');
      }
    }

    if (oldVersion < 9) {
      // Koordinat pindah ke tabel sendiri (tasks/spec-locimap-port.md P4).
      await GeoDataStore.migrateToV9(db);
    }

    if (oldVersion < 10) {
      // Versi form project & record (tasks/spec-sync-form-version.md). Hanya
      // MENAMBAH kolom; nilai lama tetap null (= tidak diketahui).
      final projectInfo = await db.rawQuery('PRAGMA table_info(projects)');
      final missing = missingColumns(projectInfo, const ['formVersion', 'accessLost']);
      if (missing.contains('formVersion')) {
        await db.execute('ALTER TABLE projects ADD COLUMN formVersion INTEGER');
      }
      // Akses ke project hilang (tasks/spec-sync-access-lost.md).
      if (missing.contains('accessLost')) {
        await db.execute('ALTER TABLE projects ADD COLUMN accessLost TEXT');
      }
      await GeoDataStore.addMissingColumns(db);
    }

    if (oldVersion < 11) {
      // Permintaan masuk project group (gis-backend tasks/spec-project-group-requests.md).
      // Hanya tabel baru.
      await GroupRequestStore.createTables(db);
    }

    if (oldVersion < 12) {
      // Penugasan (gis-backend tasks/spec-assignments.md §9): tabel baru dan kolom `targetId`.
      await AssignmentStore.createTables(db);
      await GeoDataStore.addMissingColumns(db);
    }

    if (oldVersion < 13) {
      // Lama merekam tanpa jeda (null = sesi dari versi lama).
      final info = await db.rawQuery('PRAGMA table_info(tracking_sessions)');
      if (missingColumns(info, const ['recordedMs']).isNotEmpty) {
        await db.execute('ALTER TABLE tracking_sessions ADD COLUMN recordedMs INTEGER');
      }
    }
  }

  // ==================== PROJECT OPERATIONS ====================

  /// Baris tabel `projects` untuk [project].
  static Map<String, Object?> projectToRow(Project project) => {
        'id': project.id,
        'name': project.name,
        'description': project.description,
        'geometryType': project.geometryType.toString().split('.').last,
        'formFields':
            jsonEncode(project.formFields.map((f) => f.toJson()).toList()),
        'createdAt': project.createdAt.millisecondsSinceEpoch,
        'updatedAt': project.updatedAt.millisecondsSinceEpoch,
        'isSynced': project.isSynced ? 1 : 0,
        'syncedAt': project.syncedAt?.millisecondsSinceEpoch,
        'createdBy': project.createdBy,
        'collectors': jsonEncode(project.collectors),
        'minAccuracy': project.minAccuracy,
        'uniqueFields': jsonEncode(project.uniqueFields),
        'formVersion': project.formVersion,
        'accessLost': project.accessLost,
      };

  /// Menyimpan versi form server untuk project yang baru diunggah. Record
  /// project itu tanpa versi dikumpulkan dengan form lokal yang baru saja
  /// dikirim, jadi ikut diberi versi ini; tanpa versi, server menilainya
  /// dengan form terbaru.
  Future<void> adoptProjectFormVersion(String projectId, int version) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('projects', {'formVersion': version},
          where: 'id = ?', whereArgs: [projectId]);
      await GeoDataStore(txn).updateWhere({'formVersion': version},
          where: 'projectId = ? AND formVersion IS NULL', whereArgs: [projectId]);
    });
  }

  /// Tandai akses ke project [projectId] hilang (`not_member` / `deleted`), atau pulihkan
  /// (null). Mengembalikan true bila nilainya berubah.
  Future<bool> setProjectAccessLost(String projectId, String? accessLost) async {
    final db = await database;
    final changed = await db.update('projects', {'accessLost': accessLost},
        where: 'id = ? AND accessLost IS NOT ?', whereArgs: [projectId, accessLost]);
    return changed > 0;
  }

  Future<void> saveProject(Project project) async {
    final db = await database;
    await db.insert(
      'projects',
      projectToRow(project),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Project>> loadProjects() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'projects',
      orderBy: 'updatedAt DESC',
    );

    return _mapRows(maps, projectFromRow, 'project');
  }

  Future<Project?> getProjectById(String id) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'projects',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return projectFromRow(maps.first);
  }

  Future<void> deleteProject(String projectId) async {
    final db = await database;
    
    // Delete project (CASCADE will delete related geo_data)
    await db.delete(
      'projects',
      where: 'id = ?',
      whereArgs: [projectId],
    );
    
    // Manually delete geo_data (in case CASCADE doesn't work on some devices)
    await GeoDataStore(db).deleteProject(projectId);
    await GroupRequestStore.deleteUnsentForProject(db, projectId);
  }

  Future<void> updateProjectSyncStatus(String projectId, bool isSynced, {DateTime? syncedAt}) async {
    final db = await database;
    await db.update(
      'projects',
      {
        'isSynced': isSynced ? 1 : 0,
        'syncedAt': (syncedAt ?? DateTime.now()).millisecondsSinceEpoch,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [projectId],
    );
  }

  Future<List<Project>> getUnsyncedProjects() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'projects',
      where: 'isSynced = ?',
      whereArgs: [0],
      orderBy: 'updatedAt DESC',
    );

    return _mapRows(maps, projectFromRow, 'project');
  }

  Future<int> getUnsyncedProjectCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM projects WHERE isSynced = 0',
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  // ==================== GEO DATA OPERATIONS ====================

  Future<void> saveGeoData(GeoData geoData) async {
    await GeoDataStore(await database).put(geoData);
  }

  /// Tulis [geoData] HANYA bila record di DB masih ber-`updatedAt`
  /// [expectedUpdatedAt] (belum diedit sejak snapshot diambil). Dipakai setelah
  /// upload: edit user selama upload tidak tertimpa & tak ikut ditandai synced.
  /// Mengembalikan false bila record sudah berubah (atau terhapus).
  Future<bool> saveGeoDataIfUnchanged(
    GeoData geoData, {
    required DateTime expectedUpdatedAt,
  }) async {
    return GeoDataStore(await database)
        .putIfUnchanged(geoData, expectedUpdatedAt: expectedUpdatedAt);
  }

  /// Catat versi server record [id] saja (tanpa menyentuh isi/updatedAt) —
  /// dipakai bila record diedit selama upload: push tetap memajukan versi
  /// server, jadi versi lokal harus ikut agar push berikutnya tak konflik.
  Future<void> setGeoDataServerVersion(String id, DateTime? version) async {
    await GeoDataStore(await database)
        .update(id, {'serverUpdatedAt': version?.microsecondsSinceEpoch});
  }

  /// Alasan push terakhir gagal untuk record [id] (null = kosongkan).
  /// Hasil push terakhir record [id]: pesan gagal dan kode penolakan server ([code]); keduanya
  /// null bila berhasil.
  /// Tandai record [id] sebagai dihapus di server (edit lokalnya disimpan).
  Future<void> markGeoDataDeletedOnServer(String id) async {
    await GeoDataStore(await database).update(id, {'deletedOnServer': 1});
  }

  Future<void> setGeoDataSyncError(String id, String? message, {String? code}) async {
    await GeoDataStore(await database)
        .update(id, {'lastSyncError': message, 'lastSyncErrorCode': code});
  }

  /// Baris SQLite untuk [geoData]. `collectedBy` kosong disimpan sebagai ''
  /// karena kolomnya NOT NULL (skema lama) — data server boleh tanpa kolektor.
  static Map<String, Object?> geoDataToRow(GeoData geoData) => {
        'id': geoData.id,
        'projectId': geoData.projectId,
        'formData': jsonEncode(geoData.formData),
        'points': jsonEncode(geoData.points.map((p) => p.toJson()).toList()),
        'createdAt': geoData.createdAt.millisecondsSinceEpoch,
        'updatedAt': geoData.updatedAt.millisecondsSinceEpoch,
        'isSynced': geoData.isSynced ? 1 : 0,
        'syncedAt': geoData.syncedAt?.millisecondsSinceEpoch,
        'collectedBy': geoData.collectedBy ?? '',
        // MIKROdetik: server membandingkan versi dengan presisi mikrodetik;
        // milidetik akan membuat setiap push dianggap konflik.
        'serverUpdatedAt': geoData.serverUpdatedAt?.microsecondsSinceEpoch,
        'lastSyncError': geoData.lastSyncError,
        // JSON kontrak style (lihat feature_style.dart); null = default.
        'style': geoData.style == null
            ? null
            : jsonEncode(featureStyleToJson(geoData.style)),
        // Selalu ditulis (juga null): putIfUnchanged memakai UPDATE, jadi kolom yang tak
        // disebut tidak ikut terhapus.
        'formVersion': geoData.formVersion,
        'lastSyncErrorCode': geoData.lastSyncErrorCode,
        'verificationStatus': geoData.verificationStatus,
        'verificationNote': geoData.verificationNote,
        'verifiedBy': geoData.verifiedBy,
        'validationErrors': geoData.validationErrors.isEmpty
            ? null
            : jsonEncode(geoData.validationErrors),
        'rejectedWhileEditing': geoData.rejectedWhileEditing ? 1 : 0,
        'deletedOnServer': geoData.deletedOnServer ? 1 : 0,
        'targetId': geoData.targetId,
      };

  /// Baris record lengkap lewat [GeoDataStore.full]: kolom `points` besar
  /// (tracking panjang) dibaca bertahap agar tidak melewati batas CursorWindow
  /// Android, atomik dalam satu transaction; kolom lain dari PRAGMA.
  Future<List<Map<String, dynamic>>> _queryGeoDataRows({
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
    int? limit,
  }) async =>
      GeoDataStore(await database).full(
          where: where, whereArgs: whereArgs, orderBy: orderBy, limit: limit);

  /// Baris `sync_conflicts`: `serverJson` adalah salinan penuh record server,
  /// jadi konflik pada record tracking besar juga besar.
  Future<List<Map<String, dynamic>>> _syncConflictRows({
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
    int? limit,
  }) async =>
      readLargeColumnRows(await database,
          table: 'sync_conflicts',
          column: 'serverJson',
          keyColumn: 'geoDataId',
          where: where,
          whereArgs: whereArgs,
          orderBy: orderBy,
          limit: limit);

  /// Atribut record tanpa kolom `points` (cek duplikat, "pending sync").
  Future<List<GeoDataAttributes>> loadGeoDataAttributes(
      {String? projectId, bool unsyncedOnly = false}) async {
    final where = <String>[
      if (projectId != null) 'projectId = ?',
      if (unsyncedOnly) 'isSynced = 0',
    ];
    final rows = await GeoDataStore(await database).attributes(
      columns: const ['id', 'projectId', 'formData', 'isSynced'],
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: projectId == null ? null : [projectId],
      orderBy: 'createdAt DESC',
    );
    return _mapRows(rows, GeoDataAttributes.fromRow, 'geo data attributes');
  }

  Future<List<GeoData>> loadGeoData(String projectId) async =>
      (await loadGeoDataChecked(projectId)).records;

  /// Record project + jumlah baris yang dilewati karena tak terbaca.
  Future<GeoDataLoad> loadGeoDataChecked(String projectId) async {
    final maps = await _queryGeoDataRows(
      where: 'projectId = ?',
      whereArgs: [projectId],
      orderBy: 'createdAt DESC',
    );
    final (records, skipped) =
        _mapRowsCounted(maps, geoDataFromRow, 'geo data');
    return GeoDataLoad(records, unreadable: skipped);
  }

  /// Record project untuk daftar: tanpa koordinat, dengan statistik geometri
  /// (tasks/spec-locimap-port.md P4). Record ini tidak bisa disimpan; ambil
  /// record penuh dengan [getGeoDataById] sebelum membuka, mengedit, atau
  /// mengekspornya.
  Future<GeoDataLoad> loadGeoDataListChecked(String projectId) async {
    final rows = await GeoDataStore(await database).listRows(
      where: 'g.projectId = ?',
      whereArgs: [projectId],
      orderBy: 'g.createdAt DESC',
    );
    final (records, skipped) =
        _mapRowsCounted(rows, geoDataListFromRow, 'geo data');
    return GeoDataLoad(records, unreadable: skipped);
  }

  /// Calon daftar "Needs fixing" (tanpa koordinat): titik tersinkron yang ditolak / invalid /
  /// berform lama, dan titik belum terkirim yang ditolak server atau ditolak saat diedit.
  /// Penyaringan akhir (pemilik, kode penolakan) di `utils/needs_fixing.dart`.
  Future<List<GeoData>> loadNeedsFixingCandidates() async {
    final rows = await GeoDataStore(await database).listRows(
      where: "(g.isSynced = 1 AND g.verificationStatus IN ('rejected', 'outdated_form', 'invalid'))"
          ' OR (g.isSynced = 0 AND (g.lastSyncErrorCode IS NOT NULL OR g.rejectedWhileEditing = 1))'
          ' OR g.deletedOnServer = 1',
      orderBy: 'g.updatedAt DESC',
    );
    return _mapRowsCounted(rows, geoDataListFromRow, 'geo data').$1;
  }

  /// Baris [GeoDataStore.listRows] → [GeoData] tanpa titik. Koordinat yang tak
  /// terbaca atau tidak ada melempar, jadi baris itu dihitung "tidak terbaca"
  /// seperti pada record penuh.
  static GeoData geoDataListFromRow(Map<String, dynamic> row) {
    final count = row['pointCount'];
    if (count is! int || count < 0) {
      throw FormatException('record ${row['id']} has no readable points');
    }
    return geoDataFromRow({...row, 'points': '[]'})
        .withoutPoints(GeometryStats.fromColumns(row));
  }

  /// Record penuh untuk [ids] (peta per area layar, tasks/spec-locimap-port.md
  /// P4). Id yang tidak ada atau tak terbaca dilewati; urutan tidak dijamin.
  Future<List<GeoData>> getGeoDataByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final rows = await (await database).transaction((txn) async {
      final store = GeoDataStore(txn);
      final out = <Map<String, dynamic>>[];
      for (var start = 0; start < ids.length; start += 500) {
        final chunk = ids.sublist(
            start, start + 500 < ids.length ? start + 500 : ids.length);
        out.addAll(await store.full(
            where: 'id IN (${List.filled(chunk.length, '?').join(', ')})',
            whereArgs: chunk));
      }
      return out;
    });
    return _mapRows(rows, geoDataFromRow, 'geo data');
  }

  /// Record yang mungkin memuat titik antara [from] dan [to]: dibuat sebelum
  /// [to] + 1 hari (disimpan setelah survei) dan terakhir diubah sejak [from].
  Future<List<GeoData>> loadGeoDataBetween(DateTime from, DateTime to) async =>
      _mapRows(
          await _queryGeoDataRows(
            where: 'updatedAt >= ? AND createdAt <= ?',
            whereArgs: [
              from.millisecondsSinceEpoch,
              to.add(const Duration(days: 1)).millisecondsSinceEpoch,
            ],
            orderBy: 'createdAt',
          ),
          geoDataFromRow,
          'geo data');

  Future<GeoData?> getGeoDataById(String id) async {
    final maps = await _queryGeoDataRows(
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return geoDataFromRow(maps.first);
  }

  Future<void> deleteGeoData(String geoDataId) async {
    await GeoDataStore(await database).deleteIds([geoDataId]);
  }

  /// Hapus banyak record sekaligus dalam satu transaksi: gagal di tengah →
  /// tidak ada yang terhapus. Mengembalikan jumlah record yang terhapus.
  Future<int> deleteGeoDataBatch(List<String> geoDataIds) async {
    if (geoDataIds.isEmpty) return 0;
    final db = await database;
    return db.transaction((txn) => deleteGeoDataRows(txn, geoDataIds));
  }

  // ==================== SYNC CONFLICTS ====================

  Future<void> saveSyncConflict(SyncConflict conflict) async {
    final db = await database;
    await db.insert(
      'sync_conflicts',
      {
        'geoDataId': conflict.geoDataId,
        'projectId': conflict.projectId,
        'serverJson': jsonEncode(conflict.serverJson),
        'detectedAt': conflict.detectedAt.millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<SyncConflict?> getSyncConflict(String geoDataId) async {
    final rows = await _syncConflictRows(
        where: 'geoDataId = ?', whereArgs: [geoDataId], limit: 1);
    return rows.isEmpty ? null : _syncConflictFromRow(rows.first);
  }

  Future<List<SyncConflict>> getSyncConflicts({String? projectId}) async {
    final rows = await _syncConflictRows(
      where: projectId == null ? null : 'projectId = ?',
      whereArgs: projectId == null ? null : [projectId],
      orderBy: 'detectedAt DESC',
    );
    return _mapRows(rows, _syncConflictFromRow, 'sync conflict');
  }

  Future<int> getSyncConflictCount() async {
    final db = await database;
    final result =
        await db.rawQuery('SELECT COUNT(*) AS count FROM sync_conflicts');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<void> deleteSyncConflict(String geoDataId) async {
    final db = await database;
    await db.delete('sync_conflicts',
        where: 'geoDataId = ?', whereArgs: [geoDataId]);
  }

  static SyncConflict _syncConflictFromRow(Map<String, dynamic> row) =>
      SyncConflict(
        geoDataId: row['geoDataId'] as String,
        projectId: row['projectId'] as String,
        serverJson: Map<String, dynamic>.from(
            jsonDecode(row['serverJson'] as String) as Map),
        detectedAt:
            DateTime.fromMillisecondsSinceEpoch(row['detectedAt'] as int),
      );

  Future<void> updateGeoDataSyncStatus(String geoDataId, bool isSynced, {DateTime? syncedAt}) async {
    await GeoDataStore(await database).update(geoDataId, {
      'isSynced': isSynced ? 1 : 0,
      'syncedAt': (syncedAt ?? DateTime.now()).millisecondsSinceEpoch,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<List<GeoData>> getUnsyncedGeoData({String? projectId}) async {
    
    String whereClause = 'isSynced = ?';
    List<dynamic> whereArgs = [0];
    
    if (projectId != null) {
      whereClause += ' AND projectId = ?';
      whereArgs.add(projectId);
    }
    
    final maps = await _queryGeoDataRows(
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'createdAt DESC',
    );

    return _mapRows(maps, geoDataFromRow, 'geo data');
  }

  Future<List<GeoData>> getSyncedGeoData({String? projectId}) async {

    String whereClause = 'isSynced = ?';
    List<dynamic> whereArgs = [1];

    if (projectId != null) {
      whereClause += ' AND projectId = ?';
      whereArgs.add(projectId);
    }

    final maps = await _queryGeoDataRows(
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'createdAt DESC',
    );

    return _mapRows(maps, geoDataFromRow, 'geo data');
  }

  Future<int> getGeoDataCount(String projectId) async {
    return GeoDataStore(await database)
        .count(where: 'projectId = ?', whereArgs: [projectId]);
  }

  Future<int> getUnsyncedGeoDataCount({String? projectId}) async {
    return GeoDataStore(await database).count(
      where: projectId == null ? 'isSynced = 0' : 'isSynced = 0 AND projectId = ?',
      whereArgs: projectId == null ? null : [projectId],
    );
  }

  /// Ringkasan record semua project (jumlah, belum ter-upload, gagal push,
  /// terbaru) dalam satu query — untuk daftar project.
  Future<Map<String, ProjectDataStats>> getProjectDataStats() async {
    final rows = await GeoDataStore(await database).projectStats();
    return projectDataStatsFromRows(rows);
  }

  // ==================== EXPORT & CLEAR ====================

  Future<Map<String, dynamic>> exportProject(String projectId) async {
    final project = await getProjectById(projectId);
    final geoDataList = await loadGeoData(projectId);
    
    if (project == null) {
      throw Exception('Project not found');
    }
    
    return {
      'project': project.toJson(),
      'data': geoDataList.map((d) => d.toJson()).toList(),
    };
  }

  Future<void> clearAllData() async {
    final db = await database;
    await GeoDataStore(db).clearAll();
    await db.delete('projects');
    await GroupRequestStore.clearAll(db);
    await AssignmentStore.clearAll(db);
  }

  Future<void> closeDatabase() async {
    final db = await database;
    await db.close();
    _database = null;
  }

  // ==================== HELPER METHODS ====================

  /// Petakan baris → model satu per satu. Baris rusak DILEWATI dan dicatat di
  /// log (bukan menggagalkan seluruh daftar: dulu satu baris korup membuat
  /// daftar project/data kosong). Baris tetap ada di DB untuk diperiksa.
  static List<T> _mapRows<T>(
    List<Map<String, dynamic>> rows,
    T Function(Map<String, dynamic>) convert,
    String what,
  ) =>
      _mapRowsCounted(rows, convert, what).$1;

  /// [_mapRows] + jumlah baris yang dilewati.
  static (List<T>, int) _mapRowsCounted<T>(
    List<Map<String, dynamic>> rows,
    T Function(Map<String, dynamic>) convert,
    String what,
  ) {
    final out = <T>[];
    var skipped = 0;
    for (final row in rows) {
      try {
        out.add(convert(row));
      } catch (e, st) {
        skipped++;
        logError('Skipping unreadable $what row id=${row['id']}',
            tag: 'DB', error: e, stack: st);
      }
    }
    return (out, skipped);
  }

  /// Project dari baris tabel `projects` (juga baris lama tanpa kolom aturan).
  static Project projectFromRow(Map<String, dynamic> map) {
    final formFieldsList = jsonDecode(map['formFields']) as List;

    // Parse collectors: stored as JSON string, fallback ke empty list
    List<String> collectors = const [];
    try {
      final raw = map['collectors'];
      if (raw != null && raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          collectors = decoded.map((e) => e.toString()).toList();
        }
      }
    } catch (_) {
      collectors = const [];
    }

    return Project(
      id: map['id'],
      name: map['name'],
      description: map['description'],
      geometryType: geometryTypeFromName(map['geometryType']),
      formFields: formFieldsList
          .map((f) => FormFieldModel.fromJson(Map<String, dynamic>.from(f as Map)))
          .toList(),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['createdAt']),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updatedAt']),
      isSynced: map['isSynced'] == 1,
      syncedAt: map['syncedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['syncedAt'])
          : null,
      createdBy: map['createdBy'],
      collectors: collectors,
      minAccuracy: parseMinAccuracy(map['minAccuracy']),
      uniqueFields: parseUniqueFields(map['uniqueFields']),
      formVersion: map['formVersion'] as int?,
      accessLost: map['accessLost'] as String?,
    );
  }

  /// Baris `geo_data` → [GeoData] (kebalikan [geoDataToRow]).
  static GeoData geoDataFromRow(Map<String, dynamic> map) {
    final formData =
        jsonDecode(IosContainer.relocate(map['formData'] as String)) as Map<String, dynamic>;
    final pointsList = jsonDecode(map['points']) as List;
    final collectedBy = map['collectedBy'] as String?;

    return GeoData(
      id: map['id'],
      projectId: map['projectId'],
      formData: formData,
      points: pointsList
          .map((p) => GeoPoint.fromJson(Map<String, dynamic>.from(p as Map)))
          .toList(),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['createdAt']),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updatedAt']),
      isSynced: map['isSynced'] == 1,
      syncedAt: map['syncedAt'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['syncedAt'])
          : null,
      collectedBy:
          (collectedBy == null || collectedBy.isEmpty) ? null : collectedBy,
      serverUpdatedAt: map['serverUpdatedAt'] is int
          ? DateTime.fromMicrosecondsSinceEpoch(map['serverUpdatedAt'] as int,
              isUtc: true)
          : null,
      lastSyncError: map['lastSyncError'] as String?,
      style: _styleFromColumn(map['style']),
      formVersion: map['formVersion'] as int?,
      lastSyncErrorCode: map['lastSyncErrorCode'] as String?,
      verificationStatus: map['verificationStatus'] as String?,
      verificationNote: map['verificationNote'] as String?,
      verifiedBy: map['verifiedBy'] as String?,
      validationErrors: _validationErrorsFromColumn(map['validationErrors']),
      rejectedWhileEditing: map['rejectedWhileEditing'] == 1,
      deletedOnServer: map['deletedOnServer'] == 1,
      targetId: map['targetId'] as String?,
    );
  }

  /// Kolom `validationErrors` (JSON list) → daftar; kosong/rusak → kosong.
  static List<String> _validationErrorsFromColumn(Object? raw) {
    if (raw is! String || raw.isEmpty) return const [];
    try {
      return GeoData.parseValidationErrors(jsonDecode(raw));
    } on FormatException {
      return const [];
    }
  }

  /// Kolom `style` → style; kosong/rusak → null (ikut default) tanpa membuat
  /// record gagal dibaca.
  static LayerStyle? _styleFromColumn(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    try {
      return featureStyleFromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  // ==================== NOTIFICATION OPERATIONS ====================

  Future<void> saveNotification(NotificationModel notification) async {
    final db = await database;
    
    final notificationMap = {
      'id': notification.id,
      'title': notification.title,
      'body': notification.body,
      'data': notification.data != null ? jsonEncode(notification.data) : null,
      'receivedAt': notification.receivedAt.millisecondsSinceEpoch,
      'isRead': notification.isRead ? 1 : 0,
    };

    await db.insert(
      'notifications',
      notificationMap,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<NotificationModel>> loadNotifications() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'notifications',
      orderBy: 'receivedAt DESC',
    );

    return maps.map((map) => _notificationFromMap(map)).toList();
  }

  Future<List<NotificationModel>> loadUnreadNotifications() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'notifications',
      where: 'isRead = ?',
      whereArgs: [0],
      orderBy: 'receivedAt DESC',
    );

    return maps.map((map) => _notificationFromMap(map)).toList();
  }

  Future<int> getUnreadNotificationCount() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM notifications WHERE isRead = ?',
      [0],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<void> markNotificationAsRead(String notificationId) async {
    final db = await database;
    await db.update(
      'notifications',
      {'isRead': 1},
      where: 'id = ?',
      whereArgs: [notificationId],
    );
  }

  Future<void> markAllNotificationsAsRead() async {
    final db = await database;
    await db.update(
      'notifications',
      {'isRead': 1},
      where: 'isRead = ?',
      whereArgs: [0],
    );
  }

  Future<void> deleteNotification(String notificationId) async {
    final db = await database;
    await db.delete(
      'notifications',
      where: 'id = ?',
      whereArgs: [notificationId],
    );
  }

  Future<void> deleteAllNotifications() async {
    final db = await database;
    await db.delete('notifications');
  }

  NotificationModel _notificationFromMap(Map<String, dynamic> map) {
    return NotificationModel(
      id: map['id'],
      title: map['title'],
      body: map['body'],
      data: map['data'] != null ? jsonDecode(map['data']) as Map<String, dynamic> : null,
      receivedAt: DateTime.fromMillisecondsSinceEpoch(map['receivedAt']),
      isRead: map['isRead'] == 1,
    );
  }
}
