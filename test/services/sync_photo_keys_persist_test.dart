import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/sync_conflict.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/photo_sync_service.dart';
import 'package:geoform_app/services/storage_service.dart';
import 'package:geoform_app/services/sync_service.dart';
import 'package:geoform_app/services/sync_watermark_service.dart';

/// Key OSS foto yang sudah ter-upload harus tersimpan di HP SEGERA setelah
/// upload — bukan hanya bila kirim record sukses. Tanpa ini, kirim record yang
/// gagal (timeout sinyal lemah, 5xx, konflik, sesi habis) membuat foto
/// di-upload ulang saat retry → salinan yatim di OSS (±52 GB di produksi).

const _localPath = '/data/user/0/app/photos/originals/IMG_1.jpg';
const _key = 'Production/abc_IMG_1.jpg';

class _Api implements ApiService {
  final http.Response response;
  _Api(this.response);

  @override
  Future<http.Response> post(String endpoint,
          {Map<String, String>? headers, dynamic body, Duration? timeout}) async =>
      response;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Storage implements StorageService {
  /// Hasil saveGeoDataIfUnchanged berurutan (default true).
  final List<bool> results;
  final List<GeoData> saves = [];
  GeoData? latest;
  _Storage({this.results = const [], this.latest});
  int _call = 0;

  @override
  Future<bool> saveGeoDataIfUnchanged(GeoData geoData,
      {required DateTime expectedUpdatedAt}) async {
    final ok = _call < results.length ? results[_call] : true;
    _call++;
    if (ok) saves.add(geoData);
    return ok;
  }

  @override
  Future<GeoData?> getGeoDataById(String geoDataId) async => latest;

  @override
  Future<void> setGeoDataSyncError(String id, String? message, {String? code}) async {}

  @override
  Future<void> setGeoDataServerVersion(String id, DateTime? version) async {}

  @override
  Future<void> saveSyncConflict(SyncConflict conflict) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Upload "berhasil": foto mendapat serverKey.
class _PhotoSync implements PhotoSyncService {
  final bool uploads;
  _PhotoSync({this.uploads = true});

  @override
  Future<Map<String, dynamic>> processFormDataForPush(
      Map<String, dynamic> formData, Project project) async {
    if (!uploads) return formData;
    return {
      ...formData,
      'Foto': [
        {
          'name': 'IMG_1.jpg',
          'localPath': _localPath,
          'serverKey': _key,
          'serverUrl': 'https://oss/$_key',
        }
      ],
    };
  }

  @override
  List<PendingPhoto> pendingPhotoUploads(
          Map<String, dynamic> formData, Project project) =>
      const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Connectivity implements ConnectivityService {
  @override
  Future<bool> checkServerReachable() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _project = Project(
  id: 'p1',
  name: 'Blok A',
  description: '',
  geometryType: GeometryType.point,
  formFields: [FormFieldModel(id: 'f1', label: 'Foto', type: FieldType.photo)],
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  isSynced: true,
);

GeoData _geo({Map<String, dynamic>? formData, DateTime? updatedAt}) => GeoData(
      id: 'g1',
      projectId: 'p1',
      formData: formData ??
          {
            'Foto': [
              {'name': 'IMG_1.jpg', 'localPath': _localPath}
            ],
          },
      points: [
        GeoPoint(latitude: -6.2, longitude: 106.8, timestamp: DateTime.utc(2026)),
      ],
      createdAt: DateTime.utc(2026, 9, 30),
      updatedAt: updatedAt ?? DateTime.utc(2026, 9, 30, 1),
    );

SyncService _sync(_Api api, _Storage storage, _PhotoSync photos) => SyncService.forTest(
      apiService: api,
      storageService: storage,
      photoSyncService: photos,
      connectivity: _Connectivity(),
      watermark: SyncWatermarkService(),
    );

String? _savedKey(GeoData g) {
  final list = g.formData['Foto'] as List;
  return (list.first as Map)['serverKey'] as String?;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('kirim record gagal (5xx): key foto tetap tersimpan, record belum synced',
      () async {
    final storage = _Storage();
    final result = await _sync(
            _Api(http.Response(jsonEncode({'success': false}), 502)), storage, _PhotoSync())
        .syncGeoData(_geo(), _project);

    expect(result.success, isFalse);
    expect(storage.saves, isNotEmpty);
    expect(_savedKey(storage.saves.first), _key);
    expect(storage.saves.first.isSynced, isFalse);
  });

  test('record diedit selama upload: key digabung ke versi terbaru', () async {
    final latest = _geo(
      updatedAt: DateTime.utc(2026, 9, 30, 2),
      formData: {
        'Foto': [
          {'name': 'IMG_1.jpg', 'localPath': _localPath}
        ],
        'Catatan': 'diedit user',
      },
    );
    // Simpan pertama (versi lama) ditolak karena record berubah → gabung ke latest.
    final storage = _Storage(results: [false, true], latest: latest);
    await _sync(_Api(http.Response(jsonEncode({'success': false}), 500)), storage, _PhotoSync())
        .syncGeoData(_geo(), _project);

    final merged = storage.saves.first;
    expect(_savedKey(merged), _key);
    expect(merged.formData['Catatan'], 'diedit user');
  });

  test('tidak ada foto baru ter-upload: tidak ada simpan tambahan', () async {
    final storage = _Storage();
    await _sync(_Api(http.Response(jsonEncode({'success': false}), 500)), storage,
            _PhotoSync(uploads: false))
        .syncGeoData(_geo(), _project);

    expect(storage.saves, isEmpty);
  });
}
