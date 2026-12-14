import '../models/project_model.dart';
import '../models/geo_data_model.dart';
import '../models/sync_conflict.dart';
import '../utils/project_list.dart';
import 'database_service.dart';
import '../utils/unreadable_records.dart';

/// Storage Service - Now using SQLite for better performance and scalability
/// Migrated from SharedPreferences to handle large datasets efficiently
class StorageService {
  final DatabaseService _db = DatabaseService();

  // ==================== PROJECT OPERATIONS ====================

  /// Save or update a single project
  Future<void> saveProject(Project project) async {
    await _db.saveProject(project);
  }

  /// Versi form server untuk project yang baru diunggah (lihat
  /// [DatabaseService.adoptProjectFormVersion]).
  Future<void> adoptProjectFormVersion(String projectId, int version) =>
      _db.adoptProjectFormVersion(projectId, version);

  /// Calon daftar "Needs fixing" (lihat [DatabaseService.loadNeedsFixingCandidates]).
  Future<List<GeoData>> loadNeedsFixingCandidates() => _db.loadNeedsFixingCandidates();

  /// Save multiple projects (batch operation)
  Future<void> saveProjects(List<Project> projects) async {
    for (var project in projects) {
      await _db.saveProject(project);
    }
  }

  /// Load all projects
  Future<List<Project>> loadProjects() async {
    return await _db.loadProjects();
  }

  /// Get a single project by ID
  Future<Project?> getProjectById(String projectId) async {
    return await _db.getProjectById(projectId);
  }

  /// Delete a project and all its related geo data
  /// Lihat [DatabaseService.setProjectAccessLost].
  Future<bool> setProjectAccessLost(String projectId, String? accessLost) =>
      _db.setProjectAccessLost(projectId, accessLost);

  Future<void> deleteProject(String projectId) async {
    await _db.deleteProject(projectId);
  }

  /// Update project sync status
  Future<void> updateProjectSyncStatus(String projectId, bool isSynced, {DateTime? syncedAt}) async {
    await _db.updateProjectSyncStatus(projectId, isSynced, syncedAt: syncedAt);
  }

  /// Get all projects that haven't been synced to server
  Future<List<Project>> getUnsyncedProjects() async {
    return await _db.getUnsyncedProjects();
  }

  /// Jumlah project belum tersinkron (hitung SQL — ikut menghitung baris yang
  /// tak bisa di-parse, supaya tak terlewat oleh pengaman logout).
  Future<int> getUnsyncedProjectCount() => _db.getUnsyncedProjectCount();

  // ==================== GEO DATA OPERATIONS ====================

  /// Save or update a single geo data
  Future<void> saveGeoData(GeoData geoData) async {
    await _db.saveGeoData(geoData);
  }

  /// Simpan hanya bila record belum diedit sejak snapshot ([expectedUpdatedAt]).
  /// False = record berubah/terhapus selama proses (mis. upload) → tak ditimpa.
  Future<bool> saveGeoDataIfUnchanged(GeoData geoData,
      {required DateTime expectedUpdatedAt}) {
    return _db.saveGeoDataIfUnchanged(geoData,
        expectedUpdatedAt: expectedUpdatedAt);
  }

  /// Versi server record [id] (lihat DatabaseService.setGeoDataServerVersion).
  Future<void> setGeoDataServerVersion(String id, DateTime? version) =>
      _db.setGeoDataServerVersion(id, version);

  /// Alasan push terakhir gagal untuk record [id] (null = kosongkan).
  /// Lihat [DatabaseService.markGeoDataDeletedOnServer].
  Future<void> markGeoDataDeletedOnServer(String id) => _db.markGeoDataDeletedOnServer(id);

  Future<void> setGeoDataSyncError(String id, String? message, {String? code}) =>
      _db.setGeoDataSyncError(id, message, code: code);

  /// Konflik sync (versi server yang menunggu keputusan user).
  Future<void> saveSyncConflict(SyncConflict conflict) =>
      _db.saveSyncConflict(conflict);

  Future<SyncConflict?> getSyncConflict(String geoDataId) =>
      _db.getSyncConflict(geoDataId);

  Future<List<SyncConflict>> getSyncConflicts({String? projectId}) =>
      _db.getSyncConflicts(projectId: projectId);

  Future<int> getSyncConflictCount() => _db.getSyncConflictCount();

  Future<void> deleteSyncConflict(String geoDataId) =>
      _db.deleteSyncConflict(geoDataId);

  /// Load all geo data for a specific project
  Future<List<GeoData>> loadGeoData(String projectId) async {
    return await _db.loadGeoData(projectId);
  }

  /// Record project + jumlah yang dilewati karena tak terbaca (layar project).
  Future<GeoDataLoad> loadGeoDataChecked(String projectId) =>
      _db.loadGeoDataChecked(projectId);

  /// Record project untuk daftar, tanpa koordinat (lihat
  /// [DatabaseService.loadGeoDataListChecked]).
  Future<GeoDataLoad> loadGeoDataListChecked(String projectId) =>
      _db.loadGeoDataListChecked(projectId);

  /// Record penuh untuk [ids] (peta per area layar).
  Future<List<GeoData>> getGeoDataByIds(List<String> ids) =>
      _db.getGeoDataByIds(ids);

  /// Get a single geo data by ID
  Future<GeoData?> getGeoDataById(String geoDataId) async {
    return await _db.getGeoDataById(geoDataId);
  }

  /// Delete a single geo data
  Future<void> deleteGeoData(String geoDataId) async {
    await _db.deleteGeoData(geoDataId);
  }

  /// Hapus banyak record dari HP dalam satu transaksi; jumlah yang terhapus.
  Future<int> deleteGeoDataBatch(List<String> geoDataIds) =>
      _db.deleteGeoDataBatch(geoDataIds);

  /// Update geo data sync status
  Future<void> updateGeoDataSyncStatus(String geoDataId, bool isSynced, {DateTime? syncedAt}) async {
    await _db.updateGeoDataSyncStatus(geoDataId, isSynced, syncedAt: syncedAt);
  }

  /// Get all unsynced geo data (optionally filtered by project)
  Future<List<GeoData>> getUnsyncedGeoData({String? projectId}) async {
    return await _db.getUnsyncedGeoData(projectId: projectId);
  }

  /// Get all synced geo data (optionally filtered by project)
  Future<List<GeoData>> getSyncedGeoData({String? projectId}) async {
    return await _db.getSyncedGeoData(projectId: projectId);
  }

  /// Get count of geo data for a project
  Future<int> getGeoDataCount(String projectId) async {
    return await _db.getGeoDataCount(projectId);
  }

  /// Ringkasan record per project untuk daftar project (satu query).
  Future<Map<String, ProjectDataStats>> getProjectDataStats() =>
      _db.getProjectDataStats();

  /// Get count of unsynced geo data (optionally filtered by project)
  /// Atribut record tanpa titik (cek duplikat, "pending sync").
  Future<List<GeoDataAttributes>> loadGeoDataAttributes(
          {String? projectId, bool unsyncedOnly = false}) =>
      _db.loadGeoDataAttributes(projectId: projectId, unsyncedOnly: unsyncedOnly);

  Future<int> getUnsyncedGeoDataCount({String? projectId}) async {
    return await _db.getUnsyncedGeoDataCount(projectId: projectId);
  }

  // ==================== EXPORT & UTILITY ====================

  /// Export project and all its data as JSON
  Future<Map<String, dynamic>> exportProject(String projectId) async {
    return await _db.exportProject(projectId);
  }

  /// Clear all data (use with caution!)
  Future<void> clearAllData() async {
    await _db.clearAllData();
  }

  /// Close database connection
  Future<void> closeDatabase() async {
    await _db.closeDatabase();
  }
}
