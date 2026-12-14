import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/photo_sync_service.dart';
import 'package:geoform_app/services/storage_service.dart';
import 'package:geoform_app/services/sync_service.dart';
import 'package:geoform_app/services/sync_watermark_service.dart';

import '../support/geo_fixtures.dart';
import '../support/sqlite_db.dart';

/// tasks/spec-sync-needs-fixing.md (T10): HP menyimpan status verifikasi,
/// catatan pemeriksa, alasan validasi, dan kode penolakan upload.
class _Api implements ApiService {
  final List<http.Response> gets = [];
  http.Response? postResponse;

  @override
  Future<http.Response> get(String endpoint,
          {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) async =>
      gets.removeAt(0);

  @override
  Future<http.Response> post(String endpoint,
          {Map<String, String>? headers, dynamic body, Duration? timeout}) async =>
      postResponse!;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _project = Project(
  id: 'p1',
  name: 'Kebun',
  description: '',
  geometryType: GeometryType.point,
  formFields: const [],
  createdAt: DateTime.utc(2026, 12, 1),
  updatedAt: DateTime.utc(2026, 12, 1),
  isSynced: true,
);

Map<String, dynamic> _server(String id,
        {required String updatedAt,
        String status = 'unverified',
        String note = '',
        String? verifiedAt,
        List<String> errors = const [],
        Map<String, dynamic>? formData}) =>
    {
      'id': id,
      'project_id': 'p1',
      'form_data': formData ?? {'Nama': 'Titik $id'},
      'points': [
        {'latitude': -6.6, 'longitude': 106.8, 'timestamp': '2026-11-18T08:00:00Z'}
      ],
      'created_at': '2026-11-18T08:00:00Z',
      'updated_at': updatedAt,
      'verificationStatus': status,
      'verificationNote': note,
      'validationErrors': errors,
      'verifiedBy': status == 'rejected' ? 'pemilik' : null,
      'verifiedAt': verifiedAt,
    };

http.Response _page(List<Map<String, dynamic>> data) =>
    http.Response(jsonEncode({'data': data, 'total_pages': 1}), 200);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final db = DatabaseService();
  late _Api api;
  late SyncService sync;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await useTestSqlite();
    await db.saveProject(_project);
    api = _Api();
    sync = SyncService.forTest(
        apiService: api,
        storageService: StorageService(),
        photoSyncService: PhotoSyncService.forTest(apiService: api),
        watermark: SyncWatermarkService());
  });

  Future<GeoData> load(String id) async => (await db.getGeoDataById(id))!;

  group('model dan DB', () {
    test('status, catatan, alasan, dan kode dibaca dari server dan disimpan', () async {
      final g = GeoData.fromJson(_server('g1',
          updatedAt: '2026-12-10T00:00:00Z',
          status: 'rejected',
          note: 'Foto buram',
          errors: ['A wajib']));
      expect(g.verificationStatus, 'rejected');
      expect(g.verificationNote, 'Foto buram');
      expect(g.verifiedBy, 'pemilik');
      expect(g.validationErrors, ['A wajib']);
      final local = g.copyWith(
          lastSyncError: 'Duplikat', lastSyncErrorCode: 'duplicate', rejectedWhileEditing: true);
      await db.saveGeoData(local);
      final back = await load('g1');
      expect(back.verificationStatus, 'rejected');
      expect(back.verificationNote, 'Foto buram');
      expect(back.verifiedBy, 'pemilik');
      expect(back.validationErrors, ['A wajib']);
      expect(back.lastSyncErrorCode, 'duplicate');
      expect(back.rejectedWhileEditing, isTrue);
      expect(GeoData.fromJson(back.toJson()).rejectedWhileEditing, isTrue);
    });

    test('catatan kosong dari server = tidak ada catatan', () {
      final g = GeoData.fromJson(_server('g1', updatedAt: '2026-12-10T00:00:00Z'));
      expect(g.verificationNote, isNull);
      expect(g.validationErrors, isEmpty);
    });
  });

  test('kandidat Needs fixing: hanya status/penolakan yang relevan, tanpa koordinat', () async {
    await db.saveGeoData(testRecord('rej', isSynced: true).copyWith(verificationStatus: 'rejected'));
    await db.saveGeoData(testRecord('old', isSynced: true).copyWith(verificationStatus: 'outdated_form'));
    await db.saveGeoData(testRecord('inv', isSynced: true).copyWith(verificationStatus: 'invalid'));
    await db.saveGeoData(testRecord('ok', isSynced: true).copyWith(verificationStatus: 'verified'));
    await db.saveGeoData(testRecord('dup').copyWith(lastSyncError: 'x', lastSyncErrorCode: 'duplicate'));
    await db.saveGeoData(testRecord('edit').copyWith(rejectedWhileEditing: true));
    await db.saveGeoData(testRecord('koneksi').copyWith(lastSyncError: 'No connection'));
    final ids = (await db.loadNeedsFixingCandidates()).map((g) => g.id).toSet();
    expect(ids, {'rej', 'old', 'inv', 'dup', 'edit'});
    expect((await db.loadNeedsFixingCandidates()).first.pointsOmitted, isTrue);
  });

  group('push', () {
    test('sukses: status dari server disimpan, kode dan tanda penolakan dihapus', () async {
      await db.saveGeoData(testRecord('g1').copyWith(
          verificationStatus: 'rejected',
          verificationNote: 'Foto buram',
          lastSyncError: 'x',
          lastSyncErrorCode: 'duplicate',
          rejectedWhileEditing: true));
      api.postResponse = http.Response(
          jsonEncode({'data': _server('g1', updatedAt: '2026-12-11T00:00:00Z', status: 'invalid', errors: ['A wajib'])}),
          201);
      final result = await sync.syncGeoData(await load('g1'), _project);
      expect(result.success, isTrue);
      final g = await load('g1');
      expect(g.isSynced, isTrue);
      expect(g.verificationStatus, 'invalid');
      expect(g.verificationNote, isNull);
      expect(g.validationErrors, ['A wajib']);
      expect(g.lastSyncErrorCode, isNull);
      expect(g.rejectedWhileEditing, isFalse);
    });

    test('ditolak: pesan dan kode penolakan disimpan', () async {
      await db.saveGeoData(testRecord('g1'));
      api.postResponse = http.Response(
          jsonEncode({'error_code': 'duplicate', 'message': 'Duplicate point'}), 400);
      final result = await sync.syncGeoData(await load('g1'), _project);
      expect(result.success, isFalse);
      final g = await load('g1');
      expect(g.lastSyncErrorCode, 'duplicate');
      expect(g.lastSyncError, isNotEmpty);
    });
  });

  group('pull', () {
    test('record tersinkron menerima penolakan dari server', () async {
      await db.saveGeoData(testRecord('g1', isSynced: true)
          .copyWith(serverUpdatedAt: DateTime.utc(2026, 11, 18, 9)));
      api.gets.add(_page([
        _server('g1',
            updatedAt: '2026-12-10T00:00:00Z',
            status: 'rejected',
            note: 'Foto buram',
            verifiedAt: '2026-12-10T00:00:00Z')
      ]));
      await sync.pullGeoDataFromServer('p1');
      final g = await load('g1');
      expect(g.verificationStatus, 'rejected');
      expect(g.verificationNote, 'Foto buram');
      expect(g.rejectedWhileEditing, isFalse);
    });

    test('penolakan saat ada edit lokal: edit tetap, penolakan ditandai, bukan konflik', () async {
      final edited = testRecord('g1', formData: {'Nama': 'Diperbaiki'})
          .copyWith(serverUpdatedAt: DateTime.utc(2026, 11, 18, 9));
      await db.saveGeoData(edited);
      api.gets.add(_page([
        _server('g1',
            updatedAt: '2026-12-10T00:00:00Z',
            status: 'rejected',
            note: 'Foto buram',
            verifiedAt: '2026-12-10T00:00:00Z')
      ]));
      await sync.pullGeoDataFromServer('p1');
      final g = await load('g1');
      expect(g.isSynced, isFalse);
      expect(g.formData['Nama'], 'Diperbaiki');
      expect(g.verificationStatus, 'rejected');
      expect(g.verificationNote, 'Foto buram');
      expect(g.rejectedWhileEditing, isTrue);
      // Versi dasar maju: upload perbaikan berikutnya tidak dianggap konflik.
      expect(g.serverUpdatedAt!.isAtSameMomentAs(DateTime.utc(2026, 12, 10)), isTrue);
      expect(await db.getSyncConflicts(), isEmpty);
    });

    test('perubahan server selain penolakan saat ada edit lokal tetap konflik', () async {
      await db.saveGeoData(testRecord('g1')
          .copyWith(serverUpdatedAt: DateTime.utc(2026, 11, 18, 9)));
      api.gets.add(_page([
        _server('g1', updatedAt: '2026-12-10T00:00:00Z', formData: {'Nama': 'Diubah orang lain'})
      ]));
      await sync.pullGeoDataFromServer('p1');
      expect((await db.getSyncConflicts()).single.geoDataId, 'g1');
      expect((await load('g1')).rejectedWhileEditing, isFalse);
    });
  });
}
