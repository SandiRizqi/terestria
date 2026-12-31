import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'api_service.dart';
import '../config/api_config.dart';
import '../models/feature_style.dart';
import '../models/geo_data_model.dart';
import '../models/project_model.dart';
import '../models/sync_conflict.dart';
import '../models/form_field_model.dart';
import '../models/json_parse.dart';
import 'storage_service.dart';
import 'photo_sync_service.dart';
import 'crashlytics_service.dart';
import 'connectivity_service.dart';
import 'sync_watermark_service.dart';
import 'pull_preflight.dart';
import 'assignments/assignment_store.dart';
import 'assignments/assignment_sync.dart';
import 'group_requests/group_request_sync.dart';

import '../utils/app_logger.dart';

/// Progres sync untuk UI: [message] siap tampil, [done]/[total] opsional.
typedef SyncProgressCallback = void Function(String message,
    {int? done, int? total});

/// Hasil menerapkan satu project dari server.
enum _Applied { saved, keptLocal, unchanged }

class SyncService {
  static final SyncService _instance = SyncService._internal();
  factory SyncService() => _instance;

  final ApiService _apiService;
  final StorageService _storageService;
  final PhotoSyncService _photoSyncService;
  final ConnectivityService _connectivity;
  final SyncWatermarkService _watermark;

  /// Null hanya di test yang tidak menyangkut project group.
  final GroupRequestSync? _groupRequests;

  /// Tarik tugas sesudah titik terkirim; null hanya di test yang tidak menyangkut tugas.
  final Future<void> Function()? _refreshAssignments;

  static const _tag = 'SYNC';

  /// Timeout push satu record berdasar ukuran body JSON: minimal
  /// [ApiConfig.requestTimeout] (90 dtk), naik mengikuti
  /// [ApiConfig.uploadTimeoutFor] (±8 KB/s, maks 10 menit). Record tracking
  /// 19 rb titik (±3,7 MB) tidak lagi diputus di 90 dtk pada sinyal lemah.
  static Duration pushTimeoutFor(int bytes) {
    final bySize = ApiConfig.uploadTimeoutFor(bytes);
    return bySize > ApiConfig.requestTimeout ? bySize : ApiConfig.requestTimeout;
  }

  /// Body push terbesar yang dikirim: 8 MB, batas yang terbukti lolos gateway
  /// apis.tap-agri.com (dicek 2026-11-16; ±43 rb titik ≈ 12 jam @1 Hz).
  /// Di atasnya tidak dikirim (kemungkinan ditolak 413 dan membuang kuota).
  static const maxPushBytes = 8 * 1024 * 1024;

  /// Pesan untuk record di atas [maxPushBytes] (dicek di HP, atau 413).
  static String tooLargeMessage(int points, int bytes) {
    final mb = (bytes / (1024 * 1024)).toStringAsFixed(1);
    return 'This record is too large to upload ($points '
        'point${points == 1 ? '' : 's'}, $mb MB; the server accepts up to '
        '${maxPushBytes ~/ (1024 * 1024)} MB). It is still saved on this '
        'phone. Export it from the project to keep a copy.';
  }

  SyncService._internal()
      : _apiService = ApiService(),
        _storageService = StorageService(),
        _photoSyncService = PhotoSyncService(),
        _connectivity = ConnectivityService(),
        _watermark = SyncWatermarkService(),
        _groupRequests = GroupRequestSync.instance,
        _refreshAssignments = (() => AssignmentSync.instance.refresh());

  /// Konstruktor untuk pengujian: memungkinkan injeksi dependency.
  /// Argumen yang tidak diberikan jatuh ke singleton default.
  SyncService.forTest({
    ApiService? apiService,
    StorageService? storageService,
    PhotoSyncService? photoSyncService,
    ConnectivityService? connectivity,
    SyncWatermarkService? watermark,
    GroupRequestSync? groupRequests,
    Future<void> Function()? refreshAssignments,
  })  : _apiService = apiService ?? ApiService(),
        _storageService = storageService ?? StorageService(),
        _photoSyncService = photoSyncService ?? PhotoSyncService(),
        _connectivity = connectivity ?? ConnectivityService(),
        _watermark = watermark ?? SyncWatermarkService(),
        _groupRequests = groupRequests,
        _refreshAssignments = refreshAssignments;

  static const String geoDataPushEndpoint = ApiConfig.syncDataEndpoint;
  static const String projectAccessEndpoint = '${ApiConfig.syncProjectEndpoint}access/';
  static const String viewOnlyMessage = 'You no longer have access to this project.';

  /// Jarak minimal antar cek akses otomatis (sesudah sync / tarik data).
  static const Duration accessCheckInterval = Duration(minutes: 10);
  DateTime? _lastAccessCheck;

  /// [checkProjectAccess] paling sering sekali per [accessCheckInterval]. Mengembalikan
  /// project yang baru kehilangan akses (kosong bila dilewati).
  Future<List<Project>> maybeCheckProjectAccess() async {
    final now = DateTime.now();
    final last = _lastAccessCheck;
    if (last != null && now.difference(last) < accessCheckInterval) return const [];
    _lastAccessCheck = now;
    return checkProjectAccess();
  }

  /// Tanyakan ke server akses user ke project di HP yang pernah ke server, lalu tandai
  /// (`not_member` / `deleted`) atau pulihkan. Mengembalikan project yang BARU kehilangan
  /// akses. Server lama / gagal jaringan: tidak mengubah apa pun.
  Future<List<Project>> checkProjectAccess() async {
    try {
      final projects = (await _storageService.loadProjects())
          .where((p) => p.isSynced || p.accessLost != null)
          .toList();
      if (projects.isEmpty) return const [];
      final response = await _apiService.post(projectAccessEndpoint,
          body: {'ids': [for (final p in projects.take(500)) p.id]});
      if (response.statusCode != 200) return const [];
      final body = _decodeObject(response.body);
      final data = body?['data'];
      if (data is! Map) return const [];
      // Server lama tidak mengirimnya.
      final sendOnly = body?['send_only'];
      final lost = <Project>[];
      for (final p in projects) {
        final status = data[p.id] == 'not_member' && sendOnly is List && sendOnly.contains(p.id)
            ? Project.sendOnlyAccess
            : data[p.id];
        if (status == 'not_member' || status == 'deleted' || status == Project.sendOnlyAccess) {
          if (await _storageService.setProjectAccessLost(p.id, status as String)) {
            lost.add(p.copyWith(accessLost: status));
          }
        } else if (status == 'member') {
          await _storageService.setProjectAccessLost(p.id, null);
        }
      }
      if (lost.isNotEmpty) logInfo('Access lost to ${lost.length} project(s)', tag: _tag);
      return lost;
    } catch (e, st) {
      logError('Project access check failed', tag: _tag, error: e, stack: st);
      return const [];
    }
  }

  /// Pesan untuk titik yang dihapus di server sementara HP masih punya edit.
  static const String deletedOnServerMessage =
      'Deleted on the server. Discard your copy or send it again.';

  /// "Send again": kirim ulang titik [geoDataId] yang dihapus di server (`restore`). Server
  /// hanya mengizinkan pengumpulnya atau pembuat project.
  Future<SyncResult> sendDeletedPointAgain(String geoDataId) => runExclusive(() async {
        final local = await _storageService.getGeoDataById(geoDataId);
        if (local == null) {
          return SyncResult(
              success: false, message: 'This point no longer exists on this phone.');
        }
        final project = await _storageService.getProjectById(local.projectId);
        if (project == null) {
          return SyncResult(
              success: false, message: 'The project of this point is not on this phone.');
        }
        final result = await _syncGeoData(local, project, restore: true);
        if (result.success) logInfo('Point $geoDataId sent again after deletion', tag: _tag);
        return result;
      });

  /// "Discard my copy": hapus titik [geoDataId] yang dihapus di server dari HP.
  Future<void> discardDeletedPoint(String geoDataId) => runExclusive(() async {
        await _storageService.deleteGeoData(geoDataId);
        logInfo('Point $geoDataId deleted on the server: discarded from this phone', tag: _tag);
      });

  /// Pesan untuk record berkonflik (server & HP sama-sama mengubahnya).
  static const String conflictMessage =
      'Changed on the server by someone else. Open the project to choose '
      'which version to keep.';

  // ==================== EKSKLUSIVITAS ====================

  /// True selama ada proses sync (manual atau otomatis) yang berjalan.
  final ValueNotifier<bool> isSyncing = ValueNotifier<bool>(false);
  Future<void>? _running;

  /// Kunci Zone berisi token eksekusi eksklusif yang sedang berjalan.
  static final Object _exclusiveZoneKey = Object();
  Object? _activeToken;

  /// Jalankan [body] setelah sync lain selesai — upload, pull, dan auto-sync
  /// tak pernah tumpang tindih, dan logout bisa menunggu semuanya.
  ///
  /// Reentrant: dipanggil dari DALAM body eksklusif yang sedang berjalan
  /// (mis. `syncProjectAndData` → `syncProject`) langsung dijalankan, bukan
  /// menunggu dirinya sendiri (deadlock). Continuation yang baru berjalan
  /// SETELAH body-nya selesai membawa token basi → menunggu seperti biasa.
  Future<T> runExclusive<T>(Future<T> Function() body) async {
    final token = Zone.current[_exclusiveZoneKey];
    if (token != null && identical(token, _activeToken)) return body();

    while (_running != null) {
      try {
        await _running;
      } catch (_) {}
    }
    final done = Completer<void>();
    final myToken = Object();
    _running = done.future;
    _activeToken = myToken;
    isSyncing.value = true;
    try {
      return await runZoned(body, zoneValues: {_exclusiveZoneKey: myToken});
    } finally {
      _activeToken = null;
      _running = null;
      isSyncing.value = false;
      done.complete();
    }
  }

  // ==================== UPLOAD TO SERVER ====================

  /// Payload push untuk [geoData]. Semua waktu dikirim UTC eksplisit (akhiran
  /// Z) — dulu waktu lokal tanpa zona, sehingga server tak bisa membedakan
  /// WIB/WITA/WIT. Titik membawa seluruh metadata (termasuk kualitas RTK).
  ///
  /// `base_updated_at` = versi server terakhir yang dilihat app (deteksi
  /// konflik di server, 409); `force` = timpa walau server berubah ("Keep
  /// mine"). Lihat docs/sync-push-contract.md.
  @visibleForTesting
  static Map<String, dynamic> buildGeoDataPayload(
    GeoData geoData,
    Project project,
    Map<String, dynamic> formData, {
    DateTime? now,
    bool force = false,
    bool restore = false,
  }) =>
      {
        'id': geoData.id,
        'project_id': geoData.projectId,
        'project_name': project.name,
        'geometry_type': project.geometryType.toString().split('.').last,
        'form_data': formData,
        'points': geoData.points
            .map((point) => {
                  'latitude': point.latitude,
                  'longitude': point.longitude,
                  'altitude': point.altitude,
                  'accuracy': point.accuracy,
                  'speed': point.speed,
                  'fixQuality': point.fixQuality,
                  'satelliteCount': point.satelliteCount,
                  'timestamp': point.timestamp.toUtc().toIso8601String(),
                  ...point.targetJson,
                })
            .toList(),
        'created_at': geoData.createdAt.toUtc().toIso8601String(),
        'updated_at': geoData.updatedAt.toUtc().toIso8601String(),
        'synced_at': (now ?? DateTime.now()).toUtc().toIso8601String(),
        if (geoData.serverUpdatedAt != null)
          'base_updated_at': geoData.serverUpdatedAt!.toUtc().toIso8601String(),
        if (force) 'force': true,
        // Kirim ulang titik yang dihapus di server (pilihan user, "Send again").
        if (restore) 'restore': true,
        // Versi form saat record diisi; server lama mengabaikannya.
        if (geoData.formVersion != null) 'form_version': geoData.formVersion,
        // Hanya kiriman pertama: sesudahnya hubungan ke target milik server, dan pemeriksa bisa
        // sudah memindahkannya.
        if (geoData.targetId != null && geoData.serverUpdatedAt == null)
          'assignment_target_id': geoData.targetId,
        // SELALU dikirim: null = kembali ke default (server menghapus style).
        // Server tanpa kolom style (versi lama) mengabaikannya.
        'style': featureStyleToJson(geoData.style),
      };

  /// Terapkan satu titik [geoData] (JSON mentah [raw]) dari server ke HP dengan aturan pull:
  /// titik baru disimpan, versi server yang lebih baru menimpa titik tanpa edit lokal, titik
  /// dengan edit lokal tidak ditimpa (penolakan ditandai, perubahan lain jadi konflik).
  Future<ServerRecordApplied> _applyServerRecord(
      GeoData geoData, Map raw, Project? project,
      {void Function(String what)? onProgress}) async {
    final existingGeoData = await _storageService.getGeoDataById(geoData.id);
    if (existingGeoData == null) {
      // New geo data from server - download photos and save
      logDebug('New geodata from server: ${geoData.id}', tag: _tag);
      onProgress?.call('Downloading photos for record');

      final processedFormData =
          await _photoSyncService.processFormDataForPull(
        geoData.formData,
        project,
      );

      await _storageService.saveGeoData(
        geoData.copyWith(
          formData: processedFormData,
          isSynced: true,
          serverUpdatedAt: geoData.updatedAt,
        ),
      );
      return ServerRecordApplied.saved;
    } else if (!existingGeoData.isSynced) {
      // Edit lokal belum ter-upload: JANGAN timpa.
      final base = existingGeoData.serverUpdatedAt;
      if (isRejectionOnly(geoData, raw) &&
          (base == null || geoData.updatedAt.isAfter(base))) {
        // Perubahan server terakhir = penolakan: bukan konflik. Edit lokal tetap,
        // penolakan ditandai supaya tampil di "Needs fixing", dan versi dasar maju
        // agar upload perbaikan tidak ditolak sebagai konflik.
        await _storageService.saveGeoDataIfUnchanged(
          existingGeoData.copyWith(
            verificationStatus: geoData.verificationStatus,
            verificationNote: geoData.verificationNote,
            clearVerificationNote: geoData.verificationNote == null,
            verifiedBy: geoData.verifiedBy,
            validationErrors: geoData.validationErrors,
            rejectedWhileEditing: true,
            serverUpdatedAt: geoData.updatedAt,
          ),
          expectedUpdatedAt: existingGeoData.updatedAt,
        );
      } else if (base != null && geoData.updatedAt.isAfter(base)) {
        // Server JUGA berubah sejak versi yang dilihat app → konflik
        // (user memilih). Tanpa base (record sebelum DB v6) tak bisa
        // dibedakan dari upload kita sendiri → perilaku lama.
        await _storageService.saveSyncConflict(SyncConflict(
          geoDataId: geoData.id,
          projectId: geoData.projectId,
          serverJson: Map<String, dynamic>.from(raw),
          detectedAt: DateTime.now(),
        ));
        await _recordSyncError(geoData.id, conflictMessage);
      }
      logWarn(
          'Record ${geoData.id} has unsynced local changes; '
          'server version not applied',
          tag: _tag);
      return ServerRecordApplied.keptLocal;
    } else if (geoData.updatedAt.isAfter(existingGeoData.updatedAt)) {
      // Server version is newer - download photos and update local
      logDebug('Updating geodata from server: ${geoData.id}', tag: _tag);
      onProgress?.call('Updating record');

      final processedFormData =
          await _photoSyncService.processFormDataForPull(
        geoData.formData,
        project,
      );

      await _storageService.saveGeoData(
        applyServerStyle(geoData, raw, existingGeoData).copyWith(
          targetId: existingGeoData.targetId,
          formData: processedFormData,
          isSynced: true,
          serverUpdatedAt: geoData.updatedAt,
        ),
      );
      return ServerRecordApplied.updated;
    }
    return ServerRecordApplied.unchanged;
  }

  /// Unduh satu titik [id] dan terapkan dengan aturan pull (dipakai notifikasi,
  /// tasks/spec-sync-notify-refresh.md). Dihapus di server → aturan tanda hapus.
  Future<RecordRefresh> refreshRecordFromServer(String id) => runExclusive(() async {
        try {
          final response = await _apiService.get('${ApiConfig.syncDataEndpoint}$id/');
          if (response.statusCode == 410 &&
              _decodeObject(response.body)?['error_code'] == 'deleted_on_server') {
            await _applyTombstone(id);
            return RecordRefresh.deleted;
          }
          if (response.statusCode == 404) return RecordRefresh.notFound;
          if (response.statusCode != 200) return RecordRefresh.failed;
          final data = _decodeObject(response.body)?['data'];
          if (data is! Map) return RecordRefresh.failed;
          final geoData = GeoData.fromJson(Map<String, dynamic>.from(data));
          final project = await _storageService.getProjectById(geoData.projectId);
          await _applyServerRecord(geoData, data, project);
          return RecordRefresh.updated;
        } on SocketException {
          return RecordRefresh.offline;
        } on TimeoutException {
          return RecordRefresh.offline;
        } catch (e, st) {
          logError('Could not refresh record $id', tag: _tag, error: e, stack: st);
          return RecordRefresh.failed;
        }
      });

  /// Terapkan tanda hapus server untuk [id]: titik tanpa edit lokal dihapus dari HP (true);
  /// titik dengan edit lokal disimpan dan ditandai `deletedOnServer`; titik yang tidak ada
  /// diabaikan.
  Future<bool> _applyTombstone(String? id) async {
    if (id == null) return false;
    final local = await _storageService.getGeoDataById(id);
    if (local == null) return false;
    if (local.isSynced) {
      await _storageService.deleteGeoData(id);
      await _storageService.deleteSyncConflict(id);
      return true;
    }
    await _storageService.markGeoDataDeletedOnServer(id);
    return false;
  }

  /// Kalimat hasil sync untuk [n] titik yang dihapus dari HP karena dihapus di server.
  static String removedMessage(int n) => n == 1
      ? '1 point deleted on the server was removed from this phone.'
      : '$n points deleted on the server were removed from this phone.';

  /// Perubahan server terakhir pada record [server] adalah penolakan: reject mengisi
  /// `verified_at` dan `updated_at` dengan jam yang sama. Perubahan isi oleh orang lain
  /// sebelum penolakan tidak terlihat dari sini (jarang; edit lokal menang).
  @visibleForTesting
  static bool isRejectionOnly(GeoData server, Map<dynamic, dynamic> raw) {
    if (server.verificationStatus != 'rejected') return false;
    final verifiedAt = parseDateTime(raw['verifiedAt'] ?? raw['verified_at']);
    return verifiedAt != null && verifiedAt.isAtSameMomentAs(server.updatedAt);
  }

  /// Versi server yang akan disimpan lokal, dengan aturan style (SPEC §3):
  /// key `style` tidak ada di JSON server (backend versi lama) → style lokal
  /// dipertahankan; `null` → dihapus; objek → dipakai.
  static GeoData applyServerStyle(
          GeoData server, Map<dynamic, dynamic> rawServerJson, GeoData? local) =>
      rawServerJson.containsKey('style') || local?.style == null
          ? server
          : server.copyWith(style: local!.style);

  /// Sync single GeoData to backend (eksklusif, lihat [runExclusive]).
  Future<SyncResult> syncGeoData(GeoData geoData, Project project) =>
      runExclusive(() => _syncGeoData(geoData, project));

  /// Push satu record + catat hasilnya per record (`lastSyncError`: pesan
  /// gagal, atau kosong bila berhasil) untuk ditampilkan di daftar data.
  Future<SyncResult> _syncGeoData(GeoData geoData, Project project,
      {bool force = false, bool restore = false}) async {
    final result = await _pushGeoData(geoData, project, force: force, restore: restore);
    await _recordSyncError(geoData.id, result.success ? null : result.message,
        code: result.success ? null : result.errorCode);
    if (result.success && geoData.targetId != null) {
      // Tidak menunggu daftar tugas disegarkan: sinyal bisa putus tepat sesudah ini.
      try {
        await AssignmentStore.instance.markSubmitted(geoData.targetId!, geoData.collectedBy);
      } catch (e) {
        logWarn('Could not update the target of record ${geoData.id}: $e', tag: _tag);
      }
    }
    return result;
  }

  /// [code] = kode penolakan server (`error_code`); null untuk gangguan koneksi.
  Future<void> _recordSyncError(String id, String? message, {String? code}) async {
    try {
      await _storageService.setGeoDataSyncError(id, message, code: code);
    } catch (e) {
      logWarn('Could not store sync status of record $id: $e', tag: _tag);
    }
  }

  /// Simpan key OSS foto hasil upload ([processed]) ke record lokal tanpa
  /// mengubah status sync/updatedAt. Bila record diedit selama upload, key
  /// digabung ke versi terbaru (mergeUploadedPhotoKeys) agar foto yang sama
  /// tidak di-upload ulang. Tidak ada yang berubah → tidak menyimpan apa pun.
  Future<void> _persistUploadedPhotoKeys(
      GeoData geoData, Map<String, dynamic> processed, Project project) async {
    if (jsonEncode(processed) == jsonEncode(geoData.formData)) return;
    try {
      final kept = await _storageService.saveGeoDataIfUnchanged(
        geoData.copyWith(formData: processed),
        expectedUpdatedAt: geoData.updatedAt,
      );
      if (kept) return;
      final latest = await _storageService.getGeoDataById(geoData.id);
      if (latest == null) return;
      final merged =
          PhotoSyncService.mergeUploadedPhotoKeys(latest.formData, processed, project);
      final saved = await _storageService.saveGeoDataIfUnchanged(
        latest.copyWith(formData: merged),
        expectedUpdatedAt: latest.updatedAt,
      );
      if (!saved) {
        logWarn(
            'Record ${geoData.id} keeps changing during photo upload; '
            'uploaded photo keys not saved (photos may be re-sent)',
            tag: _tag);
      }
    } catch (e) {
      logWarn('Could not save uploaded photo keys of ${geoData.id}: $e', tag: _tag);
    }
  }

  Future<SyncResult> _pushGeoData(GeoData geoData, Project project,
      {bool force = false, bool restore = false}) async {
    try {
      // Step 1: Upload photos to OSS and get URLs
      logDebug('Processing photos for geodata ${geoData.id}...', tag: _tag);
      final processedFormData = await _photoSyncService.processFormDataForPush(
        geoData.formData,
        project,
      );

      // Step 1a: Simpan key OSS foto yang BARU ter-upload ke DB lokal sekarang,
      // apa pun hasil kirim record nanti. Dulu key hanya tersimpan bila kirim
      // record sukses; kirim yang gagal (timeout sinyal lemah, 5xx, konflik,
      // sesi habis) membuat semua foto di-upload ulang saat retry dan salinan
      // lamanya tertinggal yatim di OSS.
      await _persistUploadedPhotoKeys(geoData, processedFormData, project);

      // Step 1b: Guard integritas — jangan tandai synced kalau masih ada foto
      // yang belum ter-upload (serverKey null). Progres parsial sudah disimpan
      // di Step 1a; batalkan sync agar record tetap unsynced & dicoba lagi.
      final pendingPhotos =
          _photoSyncService.pendingPhotoUploads(processedFormData, project);
      if (pendingPhotos.isNotEmpty) {
        final missing = pendingPhotos.where((p) => !p.fileExists).length;
        crashlytics.recordError(
          Exception('Incomplete photo upload'),
          StackTrace.current,
          reason: 'Sync: photos not fully uploaded, record kept unsynced',
          information: [
            'geodata_id: ${geoData.id}',
            'project_id: ${geoData.projectId}',
            'pending_count: ${pendingPhotos.length}',
            'missing_files: $missing',
            'pending_photos: ${pendingPhotos.map((p) => p.name).join(", ")}',
          ],
        );
        return SyncResult(
          success: false,
          message: missing > 0
              ? '$missing photo file(s) are missing on this device; '
                  'the record cannot be uploaded completely'
              : '${pendingPhotos.length} photo(s) not uploaded yet; '
                  'the record will be retried',
        );
      }

      // Step 2: Prepare data untuk dikirim (dengan OSS URLs)
      final payload = buildGeoDataPayload(geoData, project, processedFormData,
          force: force, restore: restore);

      // Gunakan ApiService yang sudah include token
      // Satu line tracking menyimpan semua titiknya dalam satu record
      // (±194 B/titik): ukur dulu, jangan kirim yang pasti ditolak.
      final payloadBytes = utf8.encode(jsonEncode(payload)).length;
      if (payloadBytes > maxPushBytes) {
        logWarn(
            'Record ${geoData.id} not uploaded: $payloadBytes bytes, '
            '${geoData.points.length} points (limit $maxPushBytes)',
            tag: _tag);
        return SyncResult(
          success: false,
          message: tooLargeMessage(geoData.points.length, payloadBytes),
          errorCode: 'too_large',
        );
      }

      final response = await _apiService.post(
        ApiConfig.syncDataEndpoint,
        body: payload,
        timeout: pushTimeoutFor(payloadBytes),
      );

      if (response.statusCode == 413) {
        logWarn(
            'Record ${geoData.id} rejected as too large: $payloadBytes bytes, '
            '${geoData.points.length} points',
            tag: _tag);
        return SyncResult(
          success: false,
          message: tooLargeMessage(geoData.points.length, payloadBytes),
          errorCode: 'too_large',
        );
      }

      if (response.statusCode == 401) {
        return SyncResult(
          success: false,
          message: 'Your session has expired. Sign in again to continue.',
          isAuthError: true,
        );
      }

      final accessCode = (response.statusCode == 403 || response.statusCode == 410)
          ? (_decodeObject(response.body)?['error_code'])
          : null;
      if (accessCode == 'not_a_member' || accessCode == 'project_deleted') {
        // Akses ke project hilang: project jadi lihat-saja (tasks/spec-sync-access-lost.md).
        await _storageService.setProjectAccessLost(
            project.id, accessCode == 'project_deleted' ? 'deleted' : 'not_member');
        return SyncResult(
          success: false,
          message: _serverErrorMessage(response.statusCode, response.body),
          errorCode: accessCode as String,
        );
      }

      if (response.statusCode == 409 &&
          _decodeObject(response.body)?['error_code'] == 'deleted_on_server') {
        // Dihapus di server: edit lokal disimpan, user memilih buang atau kirim ulang.
        await _storageService.markGeoDataDeletedOnServer(geoData.id);
        logWarn('Record ${geoData.id} was deleted on the server', tag: _tag);
        return SyncResult(
          success: false,
          message: deletedOnServerMessage,
          errorCode: 'deleted_on_server',
        );
      }

      if (response.statusCode == 409) {
        // Server berubah sejak versi yang terakhir dilihat app: simpan versi
        // server, jangan unggah ulang otomatis — user yang memilih.
        final body = _decodeObject(response.body);
        final serverJson = body?['data'];
        await _storageService.saveSyncConflict(SyncConflict(
          geoDataId: geoData.id,
          projectId: geoData.projectId,
          serverJson: serverJson is Map
              ? Map<String, dynamic>.from(serverJson)
              : <String, dynamic>{'id': geoData.id},
          detectedAt: DateTime.now(),
        ));
        logWarn(
            'Record ${geoData.id} was changed on the server — kept as a '
            'conflict for the user to resolve',
            tag: _tag);
        return SyncResult(
          success: false,
          message: conflictMessage,
          errorCode: 'conflict',
        );
      }

      if (response.statusCode == 200 || response.statusCode == 201) {
        final responseData = _decodeObject(response.body);
        if (responseData == null) {
          // 2xx tapi bukan JSON: biasanya halaman login hotspot/proxy, bukan
          // server kita → JANGAN tandai synced.
          logWarn(
              'Upload of ${geoData.id}: 2xx with non-JSON body — treating as '
              'connection problem (captive portal?)',
              tag: _tag);
          return SyncResult(
            success: false,
            message: 'Unexpected response from the server. If you are on a '
                'hotspot or office Wi-Fi, sign in to the network first.',
            isConnectionError: true,
          );
        }

        // Versi server baru (updated_at jam server) → base push berikutnya.
        final data = responseData['data'];
        final serverVersion = data is Map
            ? parseDateTime(data['updatedAt'] ?? data['updated_at'])
            : null;

        // Status verifikasi hasil penilaian server (mis. rejected → unverified setelah
        // diperbaiki): daftar "Needs fixing" langsung benar.
        final serverRecord = data is Map ? data : null;
        final serverStatus = parseString(serverRecord?['verificationStatus']);

        // Tandai synced HANYA bila record belum diedit selama upload.
        var updatedGeoData = geoData.copyWith(
          formData: processedFormData,
          isSynced: true,
          syncedAt: DateTime.now(),
          serverUpdatedAt: serverVersion,
          clearLastSyncError: true,
          rejectedWhileEditing: false,
          deletedOnServer: false,
        );
        if (serverStatus != null) {
          final server = GeoData.fromJson({
            ...Map<String, dynamic>.from(serverRecord!),
            // Hanya kolom verifikasi yang dipakai; isi record tetap versi lokal.
            'id': geoData.id,
            'project_id': geoData.projectId,
            'created_at': geoData.createdAt.toIso8601String(),
            'updated_at': geoData.updatedAt.toIso8601String(),
          });
          updatedGeoData = updatedGeoData.copyWith(
            verificationStatus: server.verificationStatus,
            verificationNote: server.verificationNote,
            clearVerificationNote: server.verificationNote == null,
            verifiedBy: server.verifiedBy,
            validationErrors: server.validationErrors,
          );
        }
        final marked = await _storageService.saveGeoDataIfUnchanged(
          updatedGeoData,
          expectedUpdatedAt: geoData.updatedAt,
        );
        if (!marked) {
          logWarn(
              'Record ${geoData.id} changed during upload; keeping local '
              'edits unsynced so they are uploaded next time',
              tag: _tag);
          // Push ini tetap memajukan versi server → catat, agar push editan
          // berikutnya tak dianggap konflik.
          if (serverVersion != null) {
            try {
              await _storageService.setGeoDataServerVersion(
                  geoData.id, serverVersion);
            } catch (e) {
              // Upload sudah sukses; jangan laporkan gagal karena ini.
              logWarn('Could not store server version of ${geoData.id}: $e',
                  tag: _tag);
            }
          }
        }

        return SyncResult(
          success: true,
          message: responseData['message']?.toString() ??
              'Data synced successfully',
          data: responseData,
        );
      } else {
        logWarn(
            'Upload of ${geoData.id} rejected: HTTP ${response.statusCode} '
            '${_snippet(response.body)}',
            tag: _tag);
        return SyncResult(
          success: false,
          message: _serverErrorMessage(response.statusCode, response.body),
          errorCode: _decodeObject(response.body)?['error_code']?.toString(),
        );
      }
    } on SocketException catch (e, stack) {
      crashlytics.recordError(e, stack,
          reason: 'Sync: No internet connection (syncGeoData)',
          information: ['geodata_id: ${geoData.id}', 'project_id: ${geoData.projectId}']);
      return SyncResult(
          success: false,
          message: 'No connection to the server',
          isConnectionError: true);
    } on TimeoutException catch (e, stack) {
      crashlytics.recordError(e, stack,
          reason: 'Sync: Connection timeout (syncGeoData)',
          information: ['geodata_id: ${geoData.id}']);
      return SyncResult(
          success: false,
          message: 'Connection timed out',
          isConnectionError: true);
    } on ApiException catch (e, stack) {
      crashlytics.recordError(e, stack,
          reason: 'Sync: API error (syncGeoData)',
          information: ['message: ${e.message}', 'geodata_id: ${geoData.id}']);
      return SyncResult(
          success: false,
          message: e.isConnectionError
              ? 'No connection to the server'
              : 'Upload failed. Please try again.',
          isConnectionError: e.isConnectionError);
    } catch (e, stack) {
      crashlytics.recordError(e, stack,
          reason: 'Sync: syncGeoData failed',
          information: ['geodata_id: ${geoData.id}', 'project_id: ${geoData.projectId}']);
      return SyncResult(
          success: false,
          message: 'Upload failed unexpectedly. Details were saved to the '
              'diagnostic log.');
    }
  }

  /// Sync Project to backend (eksklusif, lihat [runExclusive]).
  Future<SyncResult> syncProject(Project project) =>
      runExclusive(() => _syncProject(project));

  /// Kirim antrean permintaan project group sekarang, tanpa menunggu auto-sync. Project yang
  /// belum terkirim didahulukan. Offline: antrean menunggu sync berikutnya.
  Future<void> sendGroupRequests(String projectId) async {
    if (!_connectivity.isOnline) return;
    final project = await _storageService.getProjectById(projectId);
    if (project != null && !project.isSynced) await syncProject(project);
    await _groupRequests?.run();
  }

  /// Payload push project (`POST /projects/`, snake_case).
  @visibleForTesting
  static Map<String, dynamic> projectPayload(Project project) => {
        'id': project.id,
        'name': project.name,
        'description': project.description,
        'geometry_type': project.geometryType.toString().split('.').last,
        // Tipe asli (termasuk yang tak dikenal app ini), default, min/maks,
        // dan satuan ikut terkirim.
        'form_fields': [for (final field in project.formFields) field.toSyncJson()],
        // Versi form yang menjadi dasar: server yang formnya sudah lebih baru
        // menggabungkan perubahan HP, bukan mengembalikan form lama.
        if (project.formVersion != null) 'form_version': project.formVersion,
        // Aturan project (SPEC §3.5); null / [] = tanpa aturan.
        'min_accuracy': project.minAccuracy,
        'unique_fields': project.uniqueFields,
        'created_at': project.createdAt.toUtc().toIso8601String(),
        'updated_at': project.updatedAt.toUtc().toIso8601String(),
        'synced_at': DateTime.now().toUtc().toIso8601String(),
      };

  Future<SyncResult> _syncProject(Project project) async {
    try {
      final Map<String, dynamic> payload = projectPayload(project);
      final before = await _localProject(project.id);

      // Gunakan ApiService yang sudah include token
      final response = await _apiService.post(
        ApiConfig.syncProjectEndpoint,
        body: payload,
      );

      if (response.statusCode == 401) {
        return SyncResult(
          success: false,
          message: 'Your session has expired. Sign in again to continue.',
          isAuthError: true,
        );
      }

      if (response.statusCode == 200 || response.statusCode == 201) {
        final responseData = _decodeObject(response.body);
        if (responseData == null) {
          logWarn('Project ${project.id}: 2xx with non-JSON body', tag: _tag);
          return SyncResult(
            success: false,
            message: 'Unexpected response from the server. If you are on a '
                'hotspot or office Wi-Fi, sign in to the network first.',
            isConnectionError: true,
          );
        }

        final local = await _localProject(project.id);
        if (local?.updatedAt != before?.updatedAt) {
          // Diedit lagi selama diunggah: tetap menunggu dikirim, dengan versi form dasarnya.
          logInfo('Project ${project.id} was edited during its upload', tag: _tag);
        } else {
          // Update sync status in local database
          await _storageService.updateProjectSyncStatus(
            project.id,
            true,
            syncedAt: DateTime.now(),
          );
          final data = responseData['data'];
          final formVersion =
              data is Map ? parseInt(data['formVersion'] ?? data['form_version']) : null;
          if (formVersion != null) {
            await _storageService.adoptProjectFormVersion(project.id, formVersion);
          }
          if (data is Map && local != null) await _keepServerForm(project, local, data);
        }
        logInfo('Project "${project.name}" synced', tag: _tag);

        return SyncResult(
          success: true,
          message: responseData['message']?.toString() ??
              'Project synced successfully',
          data: responseData,
        );
      } else {
        logWarn(
            'Project ${project.id} rejected: HTTP ${response.statusCode} '
            '${_snippet(response.body)}',
            tag: _tag);
        return SyncResult(
          success: false,
          message: _serverErrorMessage(response.statusCode, response.body),
        );
      }
    } on SocketException catch (e, stack) {
      crashlytics.recordError(e, stack,
          reason: 'Sync: No internet connection (syncProject)',
          information: ['project_id: ${project.id}']);
      return SyncResult(
          success: false,
          message: 'No connection to the server',
          isConnectionError: true);
    } on TimeoutException catch (e, stack) {
      crashlytics.recordError(e, stack,
          reason: 'Sync: Connection timeout (syncProject)');
      return SyncResult(
          success: false,
          message: 'Connection timed out',
          isConnectionError: true);
    } on ApiException catch (e, stack) {
      crashlytics.recordError(e, stack,
          reason: 'Sync: API error (syncProject)',
          information: ['project_id: ${project.id}', 'message: ${e.message}']);
      return SyncResult(
          success: false,
          message: e.isConnectionError
              ? 'No connection to the server'
              : 'Project upload failed. Please try again.',
          isConnectionError: e.isConnectionError);
    } catch (e, stack) {
      crashlytics.recordError(e, stack,
          reason: 'Sync: syncProject failed',
          information: ['project_id: ${project.id}']);
      return SyncResult(
          success: false,
          message: 'Project upload failed unexpectedly. Details were saved '
              'to the diagnostic log.');
    }
  }

  Future<Project?> _localProject(String id) async {
    try {
      return await _storageService.getProjectById(id);
    } catch (e) {
      logWarn('Project $id could not be read: $e', tag: _tag);
      return null;
    }
  }

  /// Server bisa menyimpan form yang berbeda dari kiriman HP (digabung dengan perubahan dashboard,
  /// atau kiriman non-pembuat diabaikan). Tanpa ini HP memegang form lama dengan nomor versi baru,
  /// dan edit berikutnya mengembalikan form lama itu.
  Future<void> _keepServerForm(Project sent, Project local, Map data) async {
    if ((data['formFields'] ?? data['form_fields']) is! List) return;
    try {
      final server = parseProjectFromServer(Map<String, dynamic>.from(data));
      String form(Project p) => jsonEncode([for (final f in p.formFields) f.toSyncJson()]);
      if (form(server) == form(sent)) return;
      await _storageService.saveProject(
          data.containsKey('collectors') ? server : server.copyWith(collectors: local.collectors));
    } catch (e, st) {
      logError('Server form of project ${sent.id} could not be stored',
          tag: _tag, error: e, stack: st);
    }
  }

  /// Sync multiple GeoData (eksklusif, lihat [runExclusive]).
  Future<BatchSyncResult> syncMultipleGeoData(
    List<GeoData> geoDataList,
    Project project, {
    SyncProgressCallback? onProgress,
  }) =>
      runExclusive(() =>
          _syncMultipleGeoData(geoDataList, project, onProgress: onProgress));

  Future<BatchSyncResult> _syncMultipleGeoData(
    List<GeoData> geoDataList,
    Project project, {
    SyncProgressCallback? onProgress,
  }) async {
    int successCount = 0;
    int failCount = 0;
    final errors = <String>[];
    final failedIds = <String>[];

    // Pre-flight: pastikan host server bisa di-resolve sebelum loop.
    final reachable = await _connectivity.checkServerReachable();
    if (!reachable) {
      return BatchSyncResult(
        total: geoDataList.length,
        successCount: 0,
        failCount: geoDataList.length,
        errors: ['No connection to the server'],
        abortedDueToConnection: true,
        failedIds: geoDataList.map((g) => g.id).toList(),
      );
    }

    // Project lihat-saja (akses hilang): tidak ada yang dikirim.
    String? inactiveMessage = project.canSend ? null : viewOnlyMessage;
    for (var i = 0; i < geoDataList.length; i++) {
      final geoData = geoDataList[i];
      if (inactiveMessage != null) {
        failCount++;
        failedIds.add(geoData.id);
        errors.add(inactiveMessage);
        await _recordSyncError(geoData.id, inactiveMessage, code: 'project_inactive');
        continue;
      }
      if (geoData.deletedOnServer) {
        // Menunggu pilihan user (Discard / Send again): push biasa hanya dapat 409 lagi.
        failCount++;
        failedIds.add(geoData.id);
        errors.add(deletedOnServerMessage);
        continue;
      }
      onProgress?.call('Uploading record ${i + 1} of ${geoDataList.length}…',
          done: i, total: geoDataList.length);
      final result = await syncGeoData(geoData, project);
      if (result.errorCode == 'project_inactive' ||
          result.errorCode == 'not_a_member' ||
          result.errorCode == 'project_deleted') {
        inactiveMessage = result.message;
      }
      if (result.success) {
        successCount++;
      } else {
        // Early-abort: koneksi putus / sesi habis → hentikan; sisa item
        // dibiarkan belum tersync (offline-first) dan bisa dicoba lagi nanti.
        if (result.isConnectionError || result.isAuthError) {
          final remaining = geoDataList.sublist(i).map((g) => g.id);
          return BatchSyncResult(
            total: geoDataList.length,
            successCount: successCount,
            failCount: geoDataList.length - successCount,
            errors: [...errors, result.message],
            abortedDueToConnection: result.isConnectionError,
            abortedDueToAuth: result.isAuthError,
            failedIds: [...failedIds, ...remaining],
          );
        }
        failCount++;
        failedIds.add(geoData.id);
        errors.add(result.message);
      }
    }

    logInfo(
        'Upload "${project.name}": $successCount/${geoDataList.length} ok'
        '${failCount > 0 ? ', $failCount failed' : ''}',
        tag: _tag);
    return BatchSyncResult(
      total: geoDataList.length,
      successCount: successCount,
      failCount: failCount,
      errors: errors,
      failedIds: failedIds,
    );
  }

  /// Satu tombol "Sync" per project: project (bila belum tersinkron) → data
  /// yang belum tersinkron (foto ikut terunggah per record). [onlyIds]
  /// membatasi ke record tertentu (dipakai "Retry failed").
  Future<BatchSyncResult> syncProjectAndData(
    Project project, {
    SyncProgressCallback? onProgress,
    Set<String>? onlyIds,
  }) {
    return runExclusive(() async {
      final reachable = await _connectivity.checkServerReachable();
      if (!reachable) {
        final pending =
            await _storageService.getUnsyncedGeoData(projectId: project.id);
        return BatchSyncResult(
          total: pending.length,
          successCount: 0,
          failCount: pending.length,
          errors: ['No connection to the server'],
          abortedDueToConnection: true,
          failedIds: pending.map((g) => g.id).toList(),
        );
      }

      // Project harus ada di server dulu (server menolak data tanpa project).
      final current = await _storageService.getProjectById(project.id) ?? project;
      if (!current.isSynced) {
        onProgress?.call('Uploading project…');
        final pr = await syncProject(current);
        if (!pr.success) {
          final pending =
              await _storageService.getUnsyncedGeoData(projectId: project.id);
          return BatchSyncResult(
            total: pending.length,
            successCount: 0,
            failCount: pending.length,
            errors: ['Project: ${pr.message}'],
            abortedDueToConnection: pr.isConnectionError,
            abortedDueToAuth: pr.isAuthError,
            failedIds: pending.map((g) => g.id).toList(),
            projectFailed: true,
          );
        }
      }

      var pending =
          await _storageService.getUnsyncedGeoData(projectId: project.id);
      if (onlyIds != null) {
        pending = pending.where((g) => onlyIds.contains(g.id)).toList();
      }
      // Record berkonflik menunggu keputusan user → tak diunggah otomatis.
      final conflicted = {
        for (final c
            in await _storageService.getSyncConflicts(projectId: project.id))
          c.geoDataId,
      };
      final skipped = pending.where((g) => conflicted.contains(g.id)).toList();
      pending = pending.where((g) => !conflicted.contains(g.id)).toList();
      final uploaded = pending.isEmpty
          ? BatchSyncResult(
              total: 0, successCount: 0, failCount: 0, errors: const [])
          : await syncMultipleGeoData(pending, current, onProgress: onProgress);
      if (uploaded.successCount > 0 && pending.any((g) => g.targetId != null)) {
        await _refreshAssignments?.call();
      }
      return skipped.isEmpty
          ? uploaded
          : _withSkippedConflicts(uploaded, skipped);
    });
  }

  /// Gabungkan record berkonflik yang dilewati ke hasil batch.
  static BatchSyncResult _withSkippedConflicts(
          BatchSyncResult r, List<GeoData> skipped) =>
      BatchSyncResult(
        total: r.total + skipped.length,
        successCount: r.successCount,
        failCount: r.failCount + skipped.length,
        errors: [...r.errors, for (final _ in skipped) conflictMessage],
        abortedDueToConnection: r.abortedDueToConnection,
        abortedDueToAuth: r.abortedDueToAuth,
        projectFailed: r.projectFailed,
        failedIds: [...r.failedIds, for (final g in skipped) g.id],
      );

  /// Sync all unsynced data to server (Upload)
  Future<FullSyncResult> syncAllUnsyncedData({
    SyncProgressCallback? onProgress,
  }) {
    return runExclusive(() async {
      final result = await _syncAllUnsyncedData(onProgress: onProgress);
      if (!result.abortedDueToConnection) {
        // Sesudah titik terkirim, supaya status target langsung benar.
        if (!result.abortedDueToAuth) await _refreshAssignments?.call();
        await maybeCheckProjectAccess();
      }
      return result;
    });
  }

  Future<FullSyncResult> _syncAllUnsyncedData({
    SyncProgressCallback? onProgress,
  }) async {
    int projectsSuccess = 0;
    int projectsFail = 0;
    int geoDataSuccess = 0;
    int geoDataFail = 0;
    final errors = <String>[];

    try {
      // Pre-flight: pastikan host server bisa di-resolve sebelum sync apa pun.
      final reachable = await _connectivity.checkServerReachable();
      if (!reachable) {
        return FullSyncResult(
          projectsTotal: 0,
          projectsSuccess: 0,
          projectsFail: 0,
          geoDataTotal: 0,
          geoDataSuccess: 0,
          geoDataFail: 0,
          errors: ['No connection to the server'],
          abortedDueToConnection: true,
        );
      }

      // 1. Sync unsynced projects first
      final unsyncedProjects = await _storageService.getUnsyncedProjects();
      final failedProjectIds = <String>{};

      for (var i = 0; i < unsyncedProjects.length; i++) {
        final project = unsyncedProjects[i];
        onProgress?.call('Uploading project ${i + 1} of '
            '${unsyncedProjects.length}…');
        final result = await syncProject(project);
        if (result.success) {
          projectsSuccess++;
        } else {
          if (result.isConnectionError || result.isAuthError) {
            return FullSyncResult(
              projectsTotal: unsyncedProjects.length,
              projectsSuccess: projectsSuccess,
              projectsFail: unsyncedProjects.length - projectsSuccess,
              geoDataTotal: 0,
              geoDataSuccess: 0,
              geoDataFail: 0,
              errors: [...errors, result.message],
              abortedDueToConnection: result.isConnectionError,
              abortedDueToAuth: result.isAuthError,
            );
          }
          projectsFail++;
          failedProjectIds.add(project.id);
          errors.add('Project ${project.name}: ${result.message}');
        }
      }

      // Permintaan project group: sesudah project supaya server menilai form terbaru. Gagal di
      // sini tidak memengaruhi titik maupun hasil sync.
      await _groupRequests?.run();

      // 2. Sync unsynced geo data
      final unsyncedGeoData = await _storageService.getUnsyncedGeoData();
      final projectCache = <String, Project?>{};
      // Project yang menolak data (nonaktif) → record berikutnya dilewati.
      final inactiveProjects = <String, String>{};
      // Record berkonflik menunggu keputusan user → tak diunggah otomatis.
      final conflicted = {
        for (final c in await _storageService.getSyncConflicts()) c.geoDataId,
      };

      for (var i = 0; i < unsyncedGeoData.length; i++) {
        final geoData = unsyncedGeoData[i];
        onProgress?.call(
            'Uploading record ${i + 1} of ${unsyncedGeoData.length}…',
            done: i,
            total: unsyncedGeoData.length);
        // Get project info
        final project = projectCache.containsKey(geoData.projectId)
            ? projectCache[geoData.projectId]
            : (projectCache[geoData.projectId] =
                await _storageService.getProjectById(geoData.projectId));
        if (project == null) {
          geoDataFail++;
          errors.add('Record ${geoData.id}: project not found on this device');
          continue;
        }
        // Server menolak data tanpa project → jangan unggah foto sia-sia.
        if (failedProjectIds.contains(project.id) || !project.isSynced) {
          geoDataFail++;
          errors.add('Project ${project.name}: not uploaded yet');
          continue;
        }
        if (conflicted.contains(geoData.id)) {
          geoDataFail++;
          errors.add('${project.name}: $conflictMessage');
          continue;
        }
        final inactive = inactiveProjects[project.id];
        if (inactive != null) {
          geoDataFail++;
          errors.add('${project.name}: $inactive');
          await _recordSyncError(geoData.id, inactive, code: 'project_inactive');
          continue;
        }
        final result = await syncGeoData(geoData, project);
        if (result.errorCode == 'project_inactive') {
          inactiveProjects[project.id] = result.message;
        }
        if (result.success) {
          geoDataSuccess++;
        } else {
          // Early-abort saat koneksi putus — sisa data dibiarkan unsynced.
          if (result.isConnectionError || result.isAuthError) {
            return FullSyncResult(
              projectsTotal: unsyncedProjects.length,
              projectsSuccess: projectsSuccess,
              projectsFail: projectsFail,
              geoDataTotal: unsyncedGeoData.length,
              geoDataSuccess: geoDataSuccess,
              geoDataFail: unsyncedGeoData.length - geoDataSuccess,
              errors: [...errors, result.message],
              abortedDueToConnection: result.isConnectionError,
              abortedDueToAuth: result.isAuthError,
            );
          }
          geoDataFail++;
          errors.add('${project.name}: ${result.message}');
        }
      }

      logInfo(
          'Upload all: projects $projectsSuccess/${unsyncedProjects.length}, '
          'records $geoDataSuccess/${unsyncedGeoData.length}',
          tag: _tag);
      return FullSyncResult(
        projectsTotal: unsyncedProjects.length,
        projectsSuccess: projectsSuccess,
        projectsFail: projectsFail,
        geoDataTotal: unsyncedGeoData.length,
        geoDataSuccess: geoDataSuccess,
        geoDataFail: geoDataFail,
        errors: errors,
      );
    } catch (e, st) {
      logError('Full upload failed', tag: _tag, error: e, stack: st);
      return FullSyncResult(
        projectsTotal: 0,
        projectsSuccess: projectsSuccess,
        projectsFail: projectsFail,
        geoDataTotal: 0,
        geoDataSuccess: geoDataSuccess,
        geoDataFail: geoDataFail,
        errors: [
          ...errors,
          'Upload stopped unexpectedly. Details were saved to the diagnostic log.'
        ],
      );
    }
  }

  // ==================== DOWNLOAD FROM SERVER ====================

  /// Simpan project dari server bila lebih baru. Perubahan lokal yang belum terkirim tidak pernah
  /// ditimpa.
  Future<_Applied> _applyServerProject(Map projectJson) async {
    final serverProject =
        parseProjectFromServer(Map<String, dynamic>.from(projectJson));
    final existing = await _storageService.getProjectById(serverProject.id);
    if (existing == null) {
      await _storageService.saveProject(serverProject);
      return _Applied.saved;
    }
    if (!existing.isSynced) {
      logWarn(
          'Project ${serverProject.id} has unsynced local changes; '
          'server version not applied',
          tag: _tag);
      return _Applied.keptLocal;
    }
    if (!serverProject.updatedAt.isAfter(existing.updatedAt)) return _Applied.unchanged;
    // Kolaborator dari server hanya dipakai bila server memang mengirimnya.
    await _storageService.saveProject(projectJson.containsKey('collectors')
        ? serverProject
        : serverProject.copyWith(collectors: existing.collectors));
    return _Applied.saved;
  }

  /// Ambil satu project dari server (mis. formnya baru diubah di WebGIS). Mengembalikan project
  /// di HP sesudahnya, atau null bila tidak bisa diambil.
  Future<Project?> refreshProjectFromServer(String projectId) => runExclusive(() async {
        try {
          final response =
              await _apiService.get('${ApiConfig.syncProjectEndpoint}$projectId/');
          final body = _decodeObject(response.body);
          final data = body?['data'] ?? body;
          if (response.statusCode != 200 || data is! Map || data['id'] != projectId) return null;
          await _applyServerProject(data);
          return _storageService.getProjectById(projectId);
        } catch (e) {
          logWarn('Project $projectId could not be refreshed: $e', tag: _tag);
          return null;
        }
      });

  /// Perubahan server untuk data yang SUDAH ada di HP: form project yang diubah di WebGIS dan
  /// titik yang ditolak pemeriksa. Tidak mengunduh titik orang lain, jadi ringan untuk
  /// dijalankan berkala. Mengembalikan jumlah project dan titik yang berubah di HP.
  Future<int> pullServerChanges() => runExclusive(() async {
        var changed = 0;
        final projects = (await _storageService.loadProjects())
            .where((p) => p.isSynced && p.accessLost == null)
            .toList();
        for (final project in projects) {
          final rejected = await _pullRejections(project.id);
          if (rejected == null) break; // server tidak terjangkau: lanjut di putaran berikutnya
          changed += rejected;
          final after = await refreshProjectFromServer(project.id);
          if (after != null && after.updatedAt.isAfter(project.updatedAt)) changed++;
        }
        await _groupRequests?.refreshMine(force: true);
        await _refreshAssignments?.call();
        return changed;
      });

  /// Terapkan penolakan baru di [projectId] pada titik yang ada di HP. Null bila server tidak
  /// terjangkau atau sesi berakhir.
  Future<int?> _pullRejections(String projectId) async {
    final key = 'rejected_$projectId';
    final since = await _watermark.getLastPull(key);
    final after = since == null
        ? ''
        : '&updated_after=${Uri.encodeQueryComponent(since.toIso8601String())}';
    var applied = 0;
    var failed = false;
    DateTime? newest;
    try {
      final project = await _storageService.getProjectById(projectId);
      var pages = 1;
      for (var page = 1; page <= pages; page++) {
        final response = await _apiService.get('${ApiConfig.syncDataEndpoint}by-project/'
            '?project_id=$projectId&status=rejected&page=$page&page_size=100$after');
        if (response.statusCode == 401) return null;
        final body = response.statusCode == 200 ? _decodeObject(response.body) : null;
        if (body == null) return applied;
        pages = parseInt(body['total_pages']) ?? 1;
        for (final raw in body['data'] as List? ?? const []) {
          if (raw is! Map || raw['isDeleted'] == true) continue;
          try {
            final record = GeoData.fromJson(Map<String, dynamic>.from(raw));
            // Server lama yang belum mengenal status ini mengabaikan filternya.
            if (record.verificationStatus != 'rejected') continue;
            if (newest == null || record.updatedAt.isAfter(newest)) newest = record.updatedAt;
            final local = await _storageService.getGeoDataById(record.id);
            if (local == null || (local.serverUpdatedAt?.isAtSameMomentAs(record.updatedAt) ?? false)) {
              continue;
            }
            final result = await _applyServerRecord(record, raw, project);
            if (result != ServerRecordApplied.unchanged) applied++;
          } catch (e, st) {
            failed = true;
            logError('Could not apply the rejection of ${raw['id']}',
                tag: _tag, error: e, stack: st);
          }
        }
      }
      if (!failed && newest != null) await _watermark.setLastPull(key, newest);
      return applied;
    } catch (e) {
      logWarn('Rejections of $projectId could not be checked: $e', tag: _tag);
      return null;
    }
  }

  /// Pull projects from server and save to local database (eksklusif).
  Future<SyncResult> pullProjectsFromServer() =>
      runExclusive(_pullProjectsFromServer);

  Future<SyncResult> _pullProjectsFromServer() async {
    try {
      final response = await _apiService.get(ApiConfig.syncProjectEndpoint);

      if (response.statusCode == 401) {
        return SyncResult(
          success: false,
          message: 'Your session has expired. Sign in again to continue.',
          isAuthError: true,
        );
      }

      if (response.statusCode == 200) {
        final responseData = _decodeObject(response.body);
        if (responseData == null) {
          return SyncResult(
            success: false,
            message: 'Unexpected response from the server.',
            isConnectionError: true,
          );
        }
        final projectsList = responseData['data'] as List? ?? [];

        int savedCount = 0;
        int conflictCount = 0;
        int failedCount = 0;
        for (var projectJson in projectsList) {
          try {
            switch (await _applyServerProject(projectJson as Map)) {
              case _Applied.saved:
                savedCount++;
              case _Applied.keptLocal:
                conflictCount++;
              case _Applied.unchanged:
                break;
            }
          } catch (e, st) {
            failedCount++;
            logError(
                'Skipping unreadable project from server '
                '(id=${projectJson is Map ? projectJson['id'] : '?'})',
                tag: _tag,
                error: e,
                stack: st);
          }
        }

        // Project yang aksesnya dicabut jadi lihat-saja (tasks/spec-sync-access-lost.md).
        final lost = await checkProjectAccess();

        return SyncResult(
          success: true,
          message: 'Downloaded $savedCount projects from server'
              '${conflictCount > 0 ? '; $conflictCount kept your unsynced changes' : ''}'
              '${failedCount > 0 ? '; $failedCount could not be read' : ''}'
              '${lost.isNotEmpty ? '; you no longer have access to ${lost.length} project(s)' : ''}',
          data: {
            'accessLost': [for (final p in lost) p.id],
            'count': savedCount,
            'conflicts': conflictCount,
            'failed': failedCount,
          },
        );
      } else {
        logWarn('Pull projects: HTTP ${response.statusCode}', tag: _tag);
        return SyncResult(
          success: false,
          message: _serverErrorMessage(response.statusCode, response.body),
        );
      }
    } on SocketException {
      return SyncResult(
        success: false,
        message: 'No internet connection',
        isConnectionError: true,
      );
    } on TimeoutException {
      return SyncResult(
        success: false,
        message: 'Connection timed out',
        isConnectionError: true,
      );
    } on ApiException catch (e) {
      return SyncResult(
        success: false,
        message: e.isConnectionError
            ? 'No connection to the server'
            : 'Downloading projects failed. Please try again.',
        isConnectionError: e.isConnectionError,
      );
    } catch (e, st) {
      logError('Pull projects failed', tag: _tag, error: e, stack: st);
      return SyncResult(
        success: false,
        message: 'Downloading projects failed. Details were saved to the '
            'diagnostic log.',
      );
    }
  }

  /// Pull geo data for a specific project from server (with pagination support)
  /// Bangun rangkaian query `&f=key:value` untuk filter dinamis form_data
  /// (JSONB) di backend. Key & value di-encode; separator `:` tetap literal
  /// agar backend bisa `split(':', 1)`. Map kosong/null → string kosong.
  String _buildFormDataFilterParam(Map<String, String>? filters) {
    if (filters == null || filters.isEmpty) return '';
    final sb = StringBuffer();
    filters.forEach((k, v) {
      sb.write('&f=${Uri.encodeQueryComponent(k)}:${Uri.encodeQueryComponent(v)}');
    });
    return sb.toString();
  }

  /// Ambang jumlah record yang memicu peringatan ekstra di dialog konfirmasi.
  static const int pullWarnThreshold = 1000;

  /// Preflight sebelum pull: (1) pastikan server reachable (online), (2) tanya
  /// berapa record yang akan dikirim untuk [projectId] + [formDataFilters].
  /// Tidak menampilkan UI — mengembalikan keputusan; caller (UI) yang
  /// menampilkan pesan/konfirmasi lalu memanggil [pullGeoDataFromServer].
  Future<PullPreflightResult> preflightPull(
    String projectId, {
    Map<String, String>? formDataFilters,
  }) async {
    final reachable = await _connectivity.checkServerReachable();
    if (!reachable) {
      return const PullPreflightResult(
        PullPreflightStatus.offline,
        message: 'Cannot reach the server. Make sure you are online and try again.',
      );
    }
    try {
      final count = await countGeoDataOnServer(
        projectId,
        formDataFilters: formDataFilters,
      );
      if (count <= 0) {
        return const PullPreflightResult(PullPreflightStatus.empty, count: 0);
      }
      return PullPreflightResult(
        PullPreflightStatus.ready,
        count: count,
        warnLarge: count > pullWarnThreshold,
      );
    } catch (e, st) {
      logWarn('Pull preflight failed: $e', tag: _tag);
      logDebug('$st', tag: _tag);
      return const PullPreflightResult(
        PullPreflightStatus.error,
        message: 'Could not check how much data is on the server. '
            'Please try again.',
      );
    }
  }

  /// Preflight: tanya server berapa record yang akan di-pull untuk project +
  /// filter ini (mode `count_only=true`, tanpa serialisasi record). Melempar
  /// [Exception] bila server tidak membalas 200.
  Future<int> countGeoDataOnServer(
    String projectId, {
    Map<String, String>? formDataFilters,
  }) async {
    final filterParam = _buildFormDataFilterParam(formDataFilters);
    final response = await _apiService.get(
      '${ApiConfig.syncDataEndpoint}by-project/?project_id=$projectId&count_only=true$filterParam',
    );
    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return (body['total_count'] as num?)?.toInt() ?? 0;
    }
    throw Exception('Count failed: HTTP ${response.statusCode}');
  }

  /// Pull geodata satu project (eksklusif: tak tumpang tindih dengan upload,
  /// dan logout menunggunya — pull menulis record server ke DB lokal).
  Future<SyncResult> pullGeoDataFromServer(
    String projectId, {
    void Function(String message)? onProgress,
    bool forceFull = false,
    DateTime? updatedAfter,
    Map<String, String>? formDataFilters,
  }) =>
      runExclusive(() async {
        final result = await _pullGeoDataFromServer(
            projectId,
            onProgress: onProgress,
            forceFull: forceFull,
            updatedAfter: updatedAfter,
            formDataFilters: formDataFilters);
        // Project yang aksesnya dicabut jadi lihat-saja (tasks/spec-sync-access-lost.md).
        if (result.success) await maybeCheckProjectAccess();
        return result;
      });

  Future<SyncResult> _pullGeoDataFromServer(
    String projectId, {
    void Function(String message)? onProgress,
    bool forceFull = false,
    DateTime? updatedAfter,
    Map<String, String>? formDataFilters,
  }) async {
    try {
      // Get project for photo field identification (once, outside the loop)
      final project = await _storageService.getProjectById(projectId);

      // Delta sync: hanya tarik record yang berubah sejak pull sukses terakhir.
      // Null → full pull (sync pertama, atau [forceFull] untuk pull-to-refresh
      // manual/pemulihan). Watermark tetap dimajukan setelah seluruh halaman
      // project sukses (lihat akhir metode).
      // Pull manual "sejak tanggal" (updatedAfter): pakai tanggal itu sebagai
      // filter TAPI berdiri sendiri — TIDAK membaca/menulis watermark, agar delta
      // sync otomatis tidak terganggu (mencegah gap record yang lebih lama).
      final bool manualDate = updatedAfter != null;
      final watermark = manualDate
          ? null
          : (forceFull ? null : await _watermark.getLastPull(projectId));
      final DateTime? effectiveAfter = manualDate ? updatedAfter : watermark;
      final deltaParam = effectiveAfter != null
          ? '&updated_after=${effectiveAfter.toUtc().toIso8601String()}'
          : '';
      final filterParam = _buildFormDataFilterParam(formDataFilters);

      // Watermark hanya boleh maju sejauh record yang TUNTAS (disimpan atau
      // sengaja dilewati). Record gagal menahan watermark tepat SEBELUM
      // updatedAt-nya, sehingga record itu ditarik lagi lain kali — baik server
      // memfilter `>` maupun `>=`. Dulu watermark maju melewati record gagal →
      // record hilang permanen.
      final tracker = PullWatermarkTracker();

      int savedCount = 0;
      int updatedCount = 0;
      int conflictCount = 0;
      int removedCount = 0;
      int currentPage = 1;
      int totalPages = 1;

      do {
        onProgress?.call(
          'Fetching page $currentPage${totalPages > 1 ? "/$totalPages" : ""}...',
        );

        final response = await _apiService.get(
          '${ApiConfig.syncDataEndpoint}by-project/?project_id=$projectId&page=$currentPage$deltaParam$filterParam',
        );

        if (response.statusCode == 401) {
          return SyncResult(
            success: false,
            message: 'Your session has expired. Sign in again to continue.',
            isAuthError: true,
          );
        }
        if (response.statusCode != 200) {
          logWarn(
              'Pull $projectId page $currentPage: HTTP ${response.statusCode}',
              tag: _tag);
          return SyncResult(
            success: false,
            message: _serverErrorMessage(response.statusCode, response.body),
          );
        }

        final responseData = _decodeObject(response.body);
        if (responseData == null) {
          return SyncResult(
            success: false,
            message: 'Unexpected response from the server.',
            isConnectionError: true,
          );
        }
        totalPages = parseInt(responseData['total_pages']) ?? 1;
        final geoDataList = responseData['data'] as List? ?? [];

        onProgress?.call(
          'Processing ${geoDataList.length} records (page $currentPage/$totalPages)...',
        );

        for (var i = 0; i < geoDataList.length; i++) {
          final raw = geoDataList[i];
          if (raw is Map && raw['isDeleted'] == true) {
            // Tanda hapus (server ber-header, tasks/spec-sync-server-deleted.md).
            final updatedAt = parseDateTime(raw['updatedAt'] ?? raw['updated_at']);
            try {
              final removed = await _applyTombstone(parseString(raw['id']));
              if (removed) removedCount++;
              if (updatedAt != null) tracker.handled(updatedAt);
            } catch (e, st) {
              tracker.failed(updatedAt);
              logError('Could not apply deletion of ${raw['id']}',
                  tag: _tag, error: e, stack: st);
            }
            continue;
          }
          GeoData geoData;
          try {
            geoData = GeoData.fromJson(Map<String, dynamic>.from(raw as Map));
          } catch (e, st) {
            final rawMap = raw is Map ? raw : const {};
            tracker.failed(
                parseDateTime(rawMap['updated_at'] ?? rawMap['updatedAt']));
            logError(
                'Skipping unreadable record from server (id=${rawMap['id']})',
                tag: _tag,
                error: e,
                stack: st);
            continue;
          }

          try {
            final applied = await _applyServerRecord(geoData, raw, project,
                onProgress: (what) => onProgress?.call(
                    '$what ${i + 1}/${geoDataList.length} (page $currentPage/$totalPages)...'));
            switch (applied) {
              case ServerRecordApplied.saved:
                savedCount++;
              case ServerRecordApplied.updated:
                updatedCount++;
              case ServerRecordApplied.keptLocal:
                conflictCount++;
              case ServerRecordApplied.unchanged:
                break;
            }
            tracker.handled(geoData.updatedAt);
          } catch (e, st) {
            tracker.failed(geoData.updatedAt);
            logError('Failed to store record ${geoData.id} from server',
                tag: _tag, error: e, stack: st);
          }
        }

        currentPage++;
      } while (currentPage <= totalPages);

      // Semua halaman sukses → majukan watermark (tak pernah mundur, tak
      // melewati record gagal). Pull manual by-tanggal tak menyentuh watermark.
      if (!manualDate) {
        final newWatermark = tracker.nextWatermark(watermark);
        if (newWatermark != null && newWatermark != watermark) {
          await _watermark.setLastPull(projectId, newWatermark);
        }
      }

      if (tracker.failedCount > 0) {
        logWarn(
            'Pull $projectId: ${tracker.failedCount} record(s) failed; '
            'they will be retried on the next pull',
            tag: _tag);
      }
      logInfo(
          'Pull $projectId: $savedCount new, $updatedCount updated'
          '${conflictCount > 0 ? ', $conflictCount kept local' : ''}',
          tag: _tag);

      return SyncResult(
        success: true,
        message: 'Downloaded $savedCount new, $updatedCount updated records'
            '${conflictCount > 0 ? '; $conflictCount kept your unsynced changes' : ''}'
            '${tracker.failedCount > 0 ? '; ${tracker.failedCount} failed and will be retried' : ''}'
            '${removedCount > 0 ? '. ${removedMessage(removedCount)}' : ''}',
        data: {
          'removed': removedCount,
          'saved': savedCount,
          'updated': updatedCount,
          'count': savedCount + updatedCount,
          'conflicts': conflictCount,
          'failed': tracker.failedCount,
        },
      );
    } on SocketException {
      return SyncResult(
        success: false,
        message: 'No internet connection',
        isConnectionError: true,
      );
    } on TimeoutException {
      return SyncResult(
        success: false,
        message: 'Connection timed out',
        isConnectionError: true,
      );
    } on ApiException catch (e) {
      return SyncResult(
        success: false,
        message: e.isConnectionError
            ? 'No connection to the server'
            : 'Downloading data failed. Please try again.',
        isConnectionError: e.isConnectionError,
      );
    } catch (e, st) {
      logError('Pull $projectId failed', tag: _tag, error: e, stack: st);
      return SyncResult(
        success: false,
        message: 'Downloading data failed. Details were saved to the '
            'diagnostic log.',
      );
    }
  }

  // ==================== KONFLIK ====================

  /// "Keep mine": unggah versi di HP menimpa versi server (`force`).
  /// Berhasil → konflik selesai; gagal → konflik tetap (dicoba lagi nanti).
  Future<SyncResult> resolveKeepMine(String geoDataId) =>
      runExclusive(() async {
        final local = await _storageService.getGeoDataById(geoDataId);
        if (local == null) {
          await _storageService.deleteSyncConflict(geoDataId);
          return SyncResult(
              success: false,
              message: 'This record no longer exists on this phone.');
        }
        final project = await _storageService.getProjectById(local.projectId);
        if (project == null) {
          return SyncResult(
              success: false,
              message: 'The project of this record is not on this phone.');
        }
        final result = await _syncGeoData(local, project, force: true);
        if (result.success) {
          await _storageService.deleteSyncConflict(geoDataId);
          logInfo('Conflict $geoDataId resolved: kept the phone version',
              tag: _tag);
        }
        return result;
      });

  /// "Use server version": ganti versi di HP dengan versi server (tersinkron).
  Future<SyncResult> resolveUseServer(String geoDataId) =>
      runExclusive(() async {
        final conflict = await _storageService.getSyncConflict(geoDataId);
        final server = conflict?.serverVersion;
        if (conflict == null || server == null) {
          return SyncResult(
              success: false,
              message: 'The server version of this record is not available. '
                  'Sync again to download it.');
        }
        try {
          final project =
              await _storageService.getProjectById(conflict.projectId);
          final formData = await _photoSyncService.processFormDataForPull(
              server.formData, project);
          final local = await _storageService.getGeoDataById(geoDataId);
          await _storageService.saveGeoData(
              applyServerStyle(server, conflict.serverJson, local).copyWith(
            targetId: local?.targetId,
            formData: formData,
            isSynced: true,
            syncedAt: DateTime.now(),
            serverUpdatedAt: server.updatedAt,
            clearLastSyncError: true,
          ));
        } catch (e, st) {
          logError('Could not apply the server version of $geoDataId',
              tag: _tag, error: e, stack: st);
          return SyncResult(
              success: false,
              message: 'Could not download the server version. Check the '
                  'connection and try again.');
        }
        await _storageService.deleteSyncConflict(geoDataId);
        logInfo('Conflict $geoDataId resolved: used the server version',
            tag: _tag);
        return SyncResult(
            success: true, message: 'Replaced with the server version.');
      });

  /// Two-way sync: Upload local changes and download server changes
  /// (eksklusif; langkah di dalamnya berjalan reentrant).
  Future<TwoWaySyncResult> performTwoWaySync() =>
      runExclusive(_performTwoWaySync);

  Future<TwoWaySyncResult> _performTwoWaySync() async {
    try {
      // Step 1: Upload local unsynced data to server
      final uploadResult = await syncAllUnsyncedData();

      // Step 2: Download projects from server
      final projectsDownloadResult = await pullProjectsFromServer();

      // Step 3: Download geo data for all projects
      final projects = await _storageService.loadProjects();
      int totalGeoDataDownloaded = 0;

      for (var project in projects) {
        final geoDataDownloadResult = await pullGeoDataFromServer(project.id);
        if (geoDataDownloadResult.success && geoDataDownloadResult.data != null) {
          totalGeoDataDownloaded += geoDataDownloadResult.data!['count'] as int? ?? 0;
        }
      }

      return TwoWaySyncResult(
        success: true,
        uploadResult: uploadResult,
        projectsDownloaded: projectsDownloadResult.data?['count'] as int? ?? 0,
        geoDataDownloaded: totalGeoDataDownloaded,
        message: 'Two-way sync completed successfully',
      );
    } catch (e, st) {
      logError('Two-way sync failed', tag: _tag, error: e, stack: st);
      return TwoWaySyncResult(
        success: false,
        uploadResult: FullSyncResult(
          projectsTotal: 0,
          projectsSuccess: 0,
          projectsFail: 0,
          geoDataTotal: 0,
          geoDataSuccess: 0,
          geoDataFail: 0,
          errors: [],
        ),
        projectsDownloaded: 0,
        geoDataDownloaded: 0,
        message: 'Two-way sync failed. Details were saved to the diagnostic log.',
      );
    }
  }

  // ==================== HELPER METHODS ====================

  /// Project dari format server. Memakai parser field yang sama dengan data
  /// lokal (tipe `decimal`, `defaultValue`, snake/camelCase) — dulu tipe
  /// `decimal` berubah jadi `text` saat pull.
  @visibleForTesting
  static Project parseProjectFromServer(Map<String, dynamic> json) {
    final formFieldsList = json['form_fields'] ?? json['formFields'];
    final formFields = formFieldsList is List
        ? formFieldsList
            .map((f) =>
                FormFieldModel.fromJson(Map<String, dynamic>.from(f as Map)))
            .toList()
        : <FormFieldModel>[];
    final collectors = json['collectors'];

    final id = parseString(json['id']);
    if (id == null) throw const FormatException('Project without "id"');
    return Project(
      id: id,
      name: parseString(json['name']) ?? 'Untitled project',
      description: json['description']?.toString() ?? '',
      geometryType:
          geometryTypeFromName(json['geometry_type'] ?? json['geometryType']),
      formFields: formFields,
      createdAt: requireDateTime(
          json['created_at'] ?? json['createdAt'], 'created_at'),
      updatedAt: requireDateTime(
          json['updated_at'] ?? json['updatedAt'], 'updated_at'),
      isSynced: true,
      syncedAt: parseDateTime(json['synced_at'] ?? json['syncedAt']) ??
          DateTime.now(),
      createdBy: parseString(json['created_by'] ?? json['createdBy']),
      collectors: collectors is List
          ? collectors.map((e) => e.toString()).toList()
          : const [],
      minAccuracy: parseMinAccuracy(json['min_accuracy'] ?? json['minAccuracy']),
      uniqueFields:
          parseUniqueFields(json['unique_fields'] ?? json['uniqueFields']),
      formVersion: parseInt(json['formVersion'] ?? json['form_version']),
    );
  }

  static Map<String, dynamic>? _decodeObject(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static String _snippet(String body) =>
      body.length > 200 ? '${body.substring(0, 200)}…' : body;

  /// Pesan ramah untuk respons server non-2xx (detail teknis → log).
  static String _serverErrorMessage(int status, String body) {
    final data = _decodeObject(body);
    final serverMsg = data?['message'] ?? data?['detail'] ?? data?['error'];
    // Error yang dikenali (mis. project_inactive) → pesan server apa adanya,
    // bukan pesan generik per status.
    if (data?['error_code'] != null && serverMsg != null) {
      return serverMsg.toString();
    }
    if (status == 403) {
      return 'You do not have permission for this project on the server.';
    }
    if (status >= 400 && status < 500 && serverMsg != null) {
      return 'Rejected by the server: $serverMsg';
    }
    if (status >= 500) {
      return 'The server had a problem (error $status). Please try again later.';
    }
    return 'Request failed (error $status).';
  }

  /// Process form data for pull (wrapper for PhotoSyncService)
  Future<Map<String, dynamic>> processFormDataForPull(
    Map<String, dynamic> formData,
    Project? project,
  ) async {
    return await _photoSyncService.processFormDataForPull(formData, project);
  }

  /// Process form data for push (wrapper for PhotoSyncService)
  Future<Map<String, dynamic>> processFormDataForPush(
    Map<String, dynamic> formData,
    Project project,
  ) async {
    return await _photoSyncService.processFormDataForPush(formData, project);
  }

  /// Gabungkan pesan error yang identik menjadi satu baris dengan hitungan,
  /// mis. ["A","A","B"] → ["A (2×)", "B"]. Mencegah dialog jadi tembok teks.
  static List<String> groupErrors(List<String> errors) {
    final counts = <String, int>{};
    final order = <String>[];
    for (final e in errors) {
      if (!counts.containsKey(e)) order.add(e);
      counts[e] = (counts[e] ?? 0) + 1;
    }
    return order
        .map((e) => counts[e]! > 1 ? '$e (${counts[e]}×)' : e)
        .toList();
  }

  /// Test connection to backend
  Future<bool> testConnection() async {
    try {
      // Root router /mobile/: 200 (atau 401 tanpa token) = server menjawab.
      final response = await _apiService.get(ApiConfig.connectionCheckEndpoint)
          .timeout(const Duration(seconds: 10));

      return response.statusCode == 200 ||
             response.statusCode == 404 ||
             response.statusCode == 401; // Server responds
    } catch (_) {
      return false;
    }
  }
}

/// Pelacak watermark delta-pull: maju hanya sejauh record yang tuntas, dan
/// tertahan 1 µs SEBELUM record gagal paling awal — server lama memfilter
/// `updated_at > watermark` (kontrak: `>=`), jadi watermark = waktu record
/// gagal akan membuang record itu sendiri. Record gagal tanpa waktu yang bisa
/// dibaca menahan watermark sepenuhnya (lebih baik mengunduh ulang daripada
/// kehilangan data).
class PullWatermarkTracker {
  DateTime? _maxHandled;
  DateTime? _earliestFailed;
  bool _blocked = false;
  int failedCount = 0;

  void handled(DateTime updatedAt) {
    if (_maxHandled == null || updatedAt.isAfter(_maxHandled!)) {
      _maxHandled = updatedAt;
    }
  }

  void failed(DateTime? updatedAt) {
    failedCount++;
    if (updatedAt == null) {
      _blocked = true;
      return;
    }
    if (_earliestFailed == null || updatedAt.isBefore(_earliestFailed!)) {
      _earliestFailed = updatedAt;
    }
  }

  /// Watermark baru (tak pernah mundur dari [previous]).
  DateTime? nextWatermark(DateTime? previous) {
    if (_blocked) return previous;
    DateTime? candidate = _maxHandled;
    final failedAt = _earliestFailed;
    if (failedAt != null) {
      final holdAt = failedAt.subtract(const Duration(microseconds: 1));
      if (candidate == null || holdAt.isBefore(candidate)) candidate = holdAt;
    }
    if (candidate == null) return previous;
    if (previous != null && !candidate.isAfter(previous)) return previous;
    return candidate;
  }
}

// ==================== RESULT CLASSES ====================

class SyncResult {
  final bool success;
  final String message;
  final Map<String, dynamic>? data;

  /// True bila kegagalan karena masalah koneksi/DNS/timeout (bukan error
  /// data atau server). Dipakai untuk early-abort & pesan ramah.
  final bool isConnectionError;

  /// True bila server menolak sesi (HTTP 401) → user perlu login ulang.
  final bool isAuthError;

  /// Kode error dari server (`project_inactive`, `conflict`, …) bila ada.
  final String? errorCode;

  /// Record berubah di server sejak versi yang dilihat app (409).
  bool get isConflict => errorCode == 'conflict';

  SyncResult({
    required this.success,
    required this.message,
    this.data,
    this.isConnectionError = false,
    this.isAuthError = false,
    this.errorCode,
  });
}

class BatchSyncResult {
  final int total;
  final int successCount;
  final int failCount;
  final List<String> errors;

  /// True bila sync dihentikan karena koneksi/server tidak terjangkau.
  final bool abortedDueToConnection;

  /// True bila sync dihentikan karena sesi login kedaluwarsa (401).
  final bool abortedDueToAuth;

  /// True bila project gagal di-upload (data project tak dikirim).
  final bool projectFailed;

  /// Record yang belum ter-upload (gagal atau tak sempat) → "Retry failed".
  final List<String> failedIds;

  BatchSyncResult({
    required this.total,
    required this.successCount,
    required this.failCount,
    required this.errors,
    this.abortedDueToConnection = false,
    this.abortedDueToAuth = false,
    this.projectFailed = false,
    this.failedIds = const [],
  });

  bool get hasErrors => failCount > 0;

  /// Record gagal yang bisa berhasil bila dikirim lagi. Yang menunggu keputusan user (konflik di
  /// [waiting], terhapus di server) dan project yang aksesnya hilang akan ditolak lagi.
  Set<String> retryableIds(Project project, Set<String> waiting) =>
      project.canSend ? failedIds.toSet().difference(waiting) : const {};
  bool get allSuccess => successCount == total;

  String get summary {
    if (total == 0) return 'Everything is already synced';
    if (allSuccess) {
      return 'All $total records synced successfully';
    } else if (successCount > 0) {
      return '$successCount of $total records synced. $failCount failed.';
    } else {
      return 'No records could be synced';
    }
  }
}

class FullSyncResult {
  final int projectsTotal;
  final int projectsSuccess;
  final int projectsFail;
  final int geoDataTotal;
  final int geoDataSuccess;
  final int geoDataFail;
  final List<String> errors;

  /// True bila sync dihentikan karena koneksi/server tidak terjangkau.
  final bool abortedDueToConnection;

  /// True bila sync dihentikan karena sesi login kedaluwarsa (401).
  final bool abortedDueToAuth;

  FullSyncResult({
    required this.projectsTotal,
    required this.projectsSuccess,
    required this.projectsFail,
    required this.geoDataTotal,
    required this.geoDataSuccess,
    required this.geoDataFail,
    required this.errors,
    this.abortedDueToConnection = false,
    this.abortedDueToAuth = false,
  });

  bool get hasErrors => projectsFail > 0 || geoDataFail > 0 || errors.isNotEmpty;
  bool get allSuccess => projectsSuccess == projectsTotal && geoDataSuccess == geoDataTotal;

  String get summary {
    final List<String> parts = [];

    if (projectsTotal > 0) {
      parts.add('Projects: $projectsSuccess/$projectsTotal synced');
    }

    if (geoDataTotal > 0) {
      parts.add('Data: $geoDataSuccess/$geoDataTotal synced');
    }

    if (parts.isEmpty) {
      return 'No data to sync';
    }

    return parts.join(', ');
  }
}

class TwoWaySyncResult {
  final bool success;
  final FullSyncResult uploadResult;
  final int projectsDownloaded;
  final int geoDataDownloaded;
  final String message;

  TwoWaySyncResult({
    required this.success,
    required this.uploadResult,
    required this.projectsDownloaded,
    required this.geoDataDownloaded,
    required this.message,
  });

  String get summary {
    final List<String> parts = [];

    // Upload summary
    if (uploadResult.projectsTotal > 0 || uploadResult.geoDataTotal > 0) {
      parts.add('Uploaded: ${uploadResult.summary}');
    }

    // Download summary
    if (projectsDownloaded > 0 || geoDataDownloaded > 0) {
      parts.add('Downloaded: $projectsDownloaded projects, $geoDataDownloaded data');
    }

    if (parts.isEmpty) {
      return 'Already in sync';
    }

    return parts.join(' | ');
  }
}

/// Hasil menerapkan satu titik dari server (lihat `_applyServerRecord`).
enum ServerRecordApplied { saved, updated, keptLocal, unchanged }

/// Hasil [SyncService.refreshRecordFromServer].
enum RecordRefresh { updated, deleted, notFound, offline, failed }
