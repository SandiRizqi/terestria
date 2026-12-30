import 'dart:convert';

import '../utils/geometry_stats.dart';

import 'feature_style.dart';
import 'json_parse.dart';
import 'layer_model.dart';

class GeoPoint {
  final double latitude;
  final double longitude;
  final double? altitude;
  final double? accuracy;
  final double? speed; // km/h
  final DateTime timestamp;
  final String? fixQuality; // RTK fix quality: fix, float, autonomous, etc.
  final int? satelliteCount; // Number of satellites used

  /// Titik hasil rata-rata Phone RTK: jumlah epoch dan simpangan baku (m).
  /// Lokal dan ekspor saja; belum dikirim ke server (lihat
  /// `SyncService.buildGeoDataPayload`).
  final int? samples;
  final double? sdNorth;
  final double? sdEast;
  final double? sdUp;

  /// Flag RUNTIME (bukan data tersimpan): true = titik ini layak DIREKAM ke
  /// jalur track (lolos warm-up + akurasi + anti-outlier + bukan drift diam).
  /// false = tampilkan sebagai marker saja, JANGAN direkam. Default true agar
  /// titik dari sumber lain (Emlid RTK, data tersimpan) selalu dianggap valid.
  /// SENGAJA tidak masuk [toJson]/[fromJson] — hanya relevan saat live.
  final bool recordable;

  /// Koordinat & akurasi MENTAH (sebelum smoothing Kalman) — runtime saja,
  /// tidak disimpan. Bila ada, [forRecording] memakai nilai ini untuk titik
  /// jalur; [latitude]/[longitude] (smoothing) untuk marker di layar.
  final double? rawLatitude;
  final double? rawLongitude;
  final double? rawAccuracy;

  /// Titik memakai lokasi target penugasan, bukan hasil pengukuran. Posisi HP saat menyimpan
  /// ([phoneLatitude], [phoneLongitude], [phoneAccuracy]; null = tidak ada) dikirim terpisah
  /// supaya pemeriksa tetap tahu jaraknya.
  final bool fromTarget;
  final double? phoneLatitude;
  final double? phoneLongitude;
  final double? phoneAccuracy;

  GeoPoint({
    required this.latitude,
    required this.longitude,
    this.altitude,
    this.accuracy,
    this.speed,
    required this.timestamp,
    this.fixQuality,
    this.satelliteCount,
    this.samples,
    this.sdNorth,
    this.sdEast,
    this.sdUp,
    this.recordable = true,
    this.rawLatitude,
    this.rawLongitude,
    this.rawAccuracy,
    this.fromTarget = false,
    this.phoneLatitude,
    this.phoneLongitude,
    this.phoneAccuracy,
  });

  /// Titik untuk DIREKAM ke jalur: koordinat mentah bila tersedia (tanpa
  /// lag smoothing), tanpa field runtime.
  GeoPoint forRecording() {
    if (rawLatitude == null || rawLongitude == null) return this;
    return GeoPoint(
      latitude: rawLatitude!,
      longitude: rawLongitude!,
      altitude: altitude,
      accuracy: rawAccuracy ?? accuracy,
      speed: speed,
      timestamp: timestamp,
      fixQuality: fixQuality,
      satelliteCount: satelliteCount,
      samples: samples,
      sdNorth: sdNorth,
      sdEast: sdEast,
      sdUp: sdUp,
      recordable: recordable,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'latitude': latitude,
      'longitude': longitude,
      'altitude': altitude,
      'accuracy': accuracy,
      'speed': speed,
      // UTC eksplisit (akhiran Z) — tak bergeser bila zona waktu HP berubah.
      'timestamp': timestamp.toUtc().toIso8601String(),
      'fixQuality': fixQuality,
      'satelliteCount': satelliteCount,
      if (samples != null) 'samples': samples,
      if (sdNorth != null) 'sdNorth': sdNorth,
      if (sdEast != null) 'sdEast': sdEast,
      if (sdUp != null) 'sdUp': sdUp,
      ...targetJson,
    };
  }

  /// Bagian JSON titik target, sama di HP dan di kiriman ke server; kosong untuk titik biasa.
  Map<String, dynamic> get targetJson => {
        if (fromTarget) ...{
          'fromTarget': true,
          'phoneLatitude': phoneLatitude,
          'phoneLongitude': phoneLongitude,
          'phoneAccuracy': phoneAccuracy,
        },
      };

  /// Toleran: angka boleh int/double/string (server lama), `fixQuality` /
  /// `satelliteCount` boleh camelCase atau snake_case. Lat/lon/timestamp wajib;
  /// bila rusak melempar [FormatException] yang menyebut field-nya.
  factory GeoPoint.fromJson(Map<String, dynamic> json) {
    return GeoPoint(
      latitude: requireDouble(json['latitude'], 'latitude'),
      longitude: requireDouble(json['longitude'], 'longitude'),
      altitude: parseDouble(json['altitude']),
      accuracy: parseDouble(json['accuracy']),
      speed: parseDouble(json['speed']),
      timestamp: requireDateTime(json['timestamp'], 'timestamp'),
      fixQuality: parseString(json['fixQuality'] ?? json['fix_quality']),
      satelliteCount:
          parseInt(json['satelliteCount'] ?? json['satellite_count']),
      samples: parseInt(json['samples']),
      sdNorth: parseDouble(json['sdNorth']),
      sdEast: parseDouble(json['sdEast']),
      sdUp: parseDouble(json['sdUp']),
      fromTarget: parseBool(json['fromTarget']),
      phoneLatitude: parseDouble(json['phoneLatitude']),
      phoneLongitude: parseDouble(json['phoneLongitude']),
      phoneAccuracy: parseDouble(json['phoneAccuracy']),
    );
  }

  /// Titik manual (crosshair, mode gambar, vertex sisipan): akurasi 0, atau
  /// tanpa akurasi (data lama / edit web). Tidak dinilai aturan akurasi.
  bool get isManual => accuracy == null || accuracy! <= 0;

  GeoPoint copyWith({
    double? latitude,
    double? longitude,
    double? altitude,
    double? accuracy,
    double? speed,
    DateTime? timestamp,
    String? fixQuality,
    int? satelliteCount,
    bool? recordable,
  }) {
    return GeoPoint(
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      altitude: altitude ?? this.altitude,
      accuracy: accuracy ?? this.accuracy,
      speed: speed ?? this.speed,
      timestamp: timestamp ?? this.timestamp,
      fixQuality: fixQuality ?? this.fixQuality,
      satelliteCount: satelliteCount ?? this.satelliteCount,
      samples: samples,
      sdNorth: sdNorth,
      sdEast: sdEast,
      sdUp: sdUp,
      recordable: recordable ?? this.recordable,
      rawLatitude: rawLatitude,
      rawLongitude: rawLongitude,
      rawAccuracy: rawAccuracy,
      fromTarget: fromTarget,
      phoneLatitude: phoneLatitude,
      phoneLongitude: phoneLongitude,
      phoneAccuracy: phoneAccuracy,
    );
  }

  @override
  String toString() {
    return 'GeoPoint(lat: $latitude, lng: $longitude, speed: ${speed?.toStringAsFixed(1)} km/h, time: $timestamp)';
  }
}

class GeoData {
  final String id;
  final String projectId;
  final Map<String, dynamic> formData;

  /// Titik geometri (point, line, atau polygon). Record dari daftar ([pointsOmitted]) tidak
  /// membawanya: membacanya adalah bug (assert di debug, daftar kosong di rilis). Ambil record
  /// penuh lebih dulu (`getGeoDataById`).
  List<GeoPoint> get points {
    assert(!pointsOmitted, 'GeoData $id was loaded without its points');
    return _points;
  }

  final List<GeoPoint> _points;

  /// Dimuat untuk daftar tanpa koordinat (tasks/spec-locimap-port.md P4). Record seperti ini
  /// tidak bisa disimpan (`GeoDataStore.put` menolaknya) dan tidak boleh dikirim ke server.
  final bool pointsOmitted;

  final GeometryStats? _stats;

  /// Jumlah titik, kotak batas, panjang, dan luas. Untuk record daftar diambil dari DB; untuk
  /// record penuh dihitung dari [points].
  GeometryStats get geometryStats => _stats ?? GeometryStats.of(_points);

  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isSynced;
  final DateTime? syncedAt;
  final String? collectedBy; // username yang mengumpulkan data

  /// Versi SERVER (`updated_at` jam server) yang terakhir dilihat app untuk
  /// record ini — dari pull atau respons push. Dikirim sebagai
  /// `base_updated_at` agar server bisa mendeteksi konflik (409). Null =
  /// belum pernah ada di server / data lama.
  final DateTime? serverUpdatedAt;

  /// Alasan push terakhir gagal (ditampilkan di daftar data); null bila tak
  /// ada / sudah berhasil.
  final String? lastSyncError;

  /// Style tampilan feature ini (warna/ukuran/opacity) yang dipilih user;
  /// null = ikut default Settings. Ikut sync (lihat `feature_style.dart`).
  final LayerStyle? style;

  /// Versi form project saat record diisi/diedit (`form_version`); server
  /// menilai record dengan form versi itu. null = tidak diketahui.
  final int? formVersion;

  /// Kode penolakan server untuk [lastSyncError] (`duplicate`, `low_accuracy`, …); null = bukan
  /// penolakan (mis. koneksi) atau tidak ada.
  final String? lastSyncErrorCode;

  /// Status verifikasi server (`unverified`, `verified`, `invalid`, `outdated_form`,
  /// `rejected`); null = belum diketahui (server lama / belum pernah sync).
  final String? verificationStatus;

  /// Catatan pemeriksa (alasan saat `rejected`); null = tidak ada.
  final String? verificationNote;

  /// Username pemeriksa yang memverifikasi / menolak.
  final String? verifiedBy;

  /// Alasan `invalid` / `outdated_form` dari validasi server; kosong bila tidak ada.
  final List<String> validationErrors;

  /// Ditolak pemeriksa saat edit lokal belum terkirim: edit tidak ditimpa, penolakan tetap
  /// tampil sampai upload berikutnya berhasil.
  final bool rejectedWhileEditing;

  /// Titik ini dihapus di server sementara HP masih punya edit yang belum terkirim. User memilih
  /// buang salinan atau kirim ulang (tasks/spec-sync-server-deleted.md).
  final bool deletedOnServer;

  /// Target penugasan yang dikerjakan titik ini (`AssignmentTarget.id`); null = bukan dari tugas.
  /// Hanya di HP; server menerimanya sebagai `assignment_target_id`.
  final String? targetId;

  GeoData({
    required this.id,
    required this.projectId,
    required this.formData,
    required List<GeoPoint> points,
    required this.createdAt,
    required this.updatedAt,
    this.isSynced = false,
    this.syncedAt,
    this.collectedBy,
    this.serverUpdatedAt,
    this.lastSyncError,
    this.style,
    this.formVersion,
    this.lastSyncErrorCode,
    this.verificationStatus,
    this.verificationNote,
    this.verifiedBy,
    this.validationErrors = const [],
    this.rejectedWhileEditing = false,
    this.deletedOnServer = false,
    this.targetId,
    this.pointsOmitted = false,
    GeometryStats? geometryStats,
  })  : _points = points,
        _stats = geometryStats;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'projectId': projectId,
      'formData': formData,
      'points': points.map((p) => p.toJson()).toList(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'isSynced': isSynced,
      'syncedAt': syncedAt?.toUtc().toIso8601String(),
      'collectedBy': collectedBy, // Save as camelCase for local storage consistency
      if (serverUpdatedAt != null)
        'serverUpdatedAt': serverUpdatedAt!.toUtc().toIso8601String(),
      if (lastSyncError != null) 'lastSyncError': lastSyncError,
      if (style != null) 'style': featureStyleToJson(style),
      if (formVersion != null) 'formVersion': formVersion,
      if (lastSyncErrorCode != null) 'lastSyncErrorCode': lastSyncErrorCode,
      if (verificationStatus != null) 'verificationStatus': verificationStatus,
      if (verificationNote != null) 'verificationNote': verificationNote,
      if (verifiedBy != null) 'verifiedBy': verifiedBy,
      if (validationErrors.isNotEmpty) 'validationErrors': validationErrors,
      if (rejectedWhileEditing) 'rejectedWhileEditing': true,
      if (deletedOnServer) 'deletedOnServer': true,
      if (targetId != null) 'targetId': targetId,
    };
  }

  /// Mendukung camelCase (lokal) dan snake_case (server). Field wajib yang
  /// rusak melempar [FormatException] yang menyebut field-nya; field opsional
  /// yang rusak diperlakukan sebagai kosong.
  factory GeoData.fromJson(Map<String, dynamic> json) {
    final id = parseString(json['id']);
    final projectId = parseString(json['projectId'] ?? json['project_id']);
    if (id == null) throw const FormatException('Missing "id"');
    if (projectId == null) {
      throw FormatException('Missing "project_id" for record $id');
    }
    final rawForm = json['formData'] ?? json['form_data'];
    final rawPoints = json['points'];
    return GeoData(
      id: id,
      projectId: projectId,
      formData: rawForm is Map ? Map<String, dynamic>.from(rawForm) : {},
      points: rawPoints is List
          ? rawPoints
              .map((p) => GeoPoint.fromJson(Map<String, dynamic>.from(p as Map)))
              .toList()
          : <GeoPoint>[],
      createdAt: requireDateTime(
          json['createdAt'] ?? json['created_at'], 'created_at'),
      updatedAt: requireDateTime(
          json['updatedAt'] ?? json['updated_at'], 'updated_at'),
      isSynced: parseBool(json['isSynced'] ?? json['is_synced']),
      syncedAt: parseDateTime(json['syncedAt'] ?? json['synced_at']),
      collectedBy: parseString(json['collectedBy'] ?? json['collected_by']),
      // Hanya dari JSON lokal (backup/draft); pull mengisinya dari updatedAt.
      serverUpdatedAt: parseDateTime(json['serverUpdatedAt']),
      lastSyncError: parseString(json['lastSyncError']),
      // Lokal & server sama formatnya; rusak/tidak ada → null (default).
      style: featureStyleFromJson(json['style']),
      formVersion: parseInt(json['formVersion'] ?? json['form_version']),
      lastSyncErrorCode: parseString(json['lastSyncErrorCode']),
      verificationStatus:
          parseString(json['verificationStatus'] ?? json['verification_status']),
      verificationNote: _nonEmpty(json['verificationNote'] ?? json['verification_note']),
      verifiedBy: parseString(json['verifiedBy'] ?? json['verified_by']),
      validationErrors:
          parseValidationErrors(json['validationErrors'] ?? json['validation_errors']),
      rejectedWhileEditing: parseBool(json['rejectedWhileEditing']),
      // Hanya dari JSON lokal; tanda hapus dari server dibaca terpisah (pull).
      deletedOnServer: parseBool(json['deletedOnServer']),
      targetId: parseString(json['targetId']),
    );
  }

  static String? _nonEmpty(Object? v) {
    final s = parseString(v)?.trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  /// Daftar alasan validasi dari JSON (list string); bentuk lain → kosong.
  static List<String> parseValidationErrors(Object? v) => v is List
      ? [for (final e in v) if (e != null && e.toString().trim().isNotEmpty) e.toString()]
      : const [];

  /// Salinan tanpa titik untuk daftar ([pointsOmitted]), dengan statistik geometri dari DB.
  GeoData withoutPoints(GeometryStats stats) => GeoData(
        id: id,
        projectId: projectId,
        formData: formData,
        points: const [],
        pointsOmitted: true,
        geometryStats: stats,
        createdAt: createdAt,
        updatedAt: updatedAt,
        isSynced: isSynced,
        syncedAt: syncedAt,
        collectedBy: collectedBy,
        serverUpdatedAt: serverUpdatedAt,
        lastSyncError: lastSyncError,
        style: style,
        formVersion: formVersion,
        lastSyncErrorCode: lastSyncErrorCode,
        verificationStatus: verificationStatus,
        verificationNote: verificationNote,
        verifiedBy: verifiedBy,
        validationErrors: validationErrors,
        rejectedWhileEditing: rejectedWhileEditing,
        deletedOnServer: deletedOnServer,
        targetId: targetId,
      );

  // Method untuk membuat copy dengan update sync status
  GeoData copyWith({
    String? id,
    String? projectId,
    Map<String, dynamic>? formData,
    List<GeoPoint>? points,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isSynced,
    DateTime? syncedAt,
    String? collectedBy,
    DateTime? serverUpdatedAt,
    String? lastSyncError,
    bool clearLastSyncError = false,
    LayerStyle? style,
    bool clearStyle = false,
    int? formVersion,
    bool clearFormVersion = false,
    String? lastSyncErrorCode,
    String? verificationStatus,
    String? verificationNote,
    bool clearVerificationNote = false,
    String? verifiedBy,
    List<String>? validationErrors,
    bool? rejectedWhileEditing,
    bool? deletedOnServer,
    String? targetId,
  }) {
    return GeoData(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      formData: formData ?? this.formData,
      points: points ?? _points,
      pointsOmitted: points == null && pointsOmitted,
      geometryStats: points == null ? _stats : null,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isSynced: isSynced ?? this.isSynced,
      syncedAt: syncedAt ?? this.syncedAt,
      collectedBy: collectedBy ?? this.collectedBy,
      serverUpdatedAt: serverUpdatedAt ?? this.serverUpdatedAt,
      lastSyncError:
          clearLastSyncError ? null : (lastSyncError ?? this.lastSyncError),
      style: clearStyle ? null : (style ?? this.style),
      formVersion: clearFormVersion ? null : (formVersion ?? this.formVersion),
      // Pesan dan kodenya selalu hilang bersama.
      lastSyncErrorCode: clearLastSyncError
          ? null
          : (lastSyncErrorCode ?? this.lastSyncErrorCode),
      verificationStatus: verificationStatus ?? this.verificationStatus,
      verificationNote:
          clearVerificationNote ? null : (verificationNote ?? this.verificationNote),
      verifiedBy: verifiedBy ?? this.verifiedBy,
      validationErrors: validationErrors ?? this.validationErrors,
      rejectedWhileEditing: rejectedWhileEditing ?? this.rejectedWhileEditing,
      deletedOnServer: deletedOnServer ?? this.deletedOnServer,
      targetId: targetId ?? this.targetId,
    );
  }

  /// Salinan dengan versi form [version] persis (null = tidak diketahui). Dipakai saat record
  /// diedit: isinya kini mengikuti form project saat ini (`Project.formVersionForNewRecord`).
  GeoData withFormVersion(int? version) => version == null
      ? copyWith(clearFormVersion: true)
      : copyWith(formVersion: version);
}

/// Atribut record TANPA titik: untuk cek duplikat & "pending sync", yang
/// tidak perlu memuat kolom `points` (tracking panjang bisa beberapa MB).
/// Sengaja bukan [GeoData]: tidak bisa disimpan balik dan menimpa geometri
/// dengan kosong.
class GeoDataAttributes {
  const GeoDataAttributes({
    required this.id,
    required this.projectId,
    required this.formData,
    required this.isSynced,
  });

  final String id;
  final String projectId;
  final Map<String, dynamic> formData;
  final bool isSynced;

  factory GeoDataAttributes.of(GeoData g) => GeoDataAttributes(
      id: g.id, projectId: g.projectId, formData: g.formData, isSynced: g.isSynced);

  /// Baris `geo_data` (id, projectId, formData, isSynced).
  factory GeoDataAttributes.fromRow(Map<String, dynamic> row) => GeoDataAttributes(
        id: row['id'] as String,
        projectId: row['projectId'] as String,
        formData: Map<String, dynamic>.from(
            jsonDecode(row['formData'] as String) as Map),
        isSynced: (row['isSynced'] as num? ?? 0) == 1,
      );
}
