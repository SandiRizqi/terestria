import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/photo_sync_service.dart';
import 'package:geoform_app/services/storage_service.dart';
import 'package:geoform_app/services/sync_service.dart';
import 'package:geoform_app/services/sync_watermark_service.dart';

import '../support/geo_fixtures.dart';
import '../support/sqlite_db.dart';

class _Api implements ApiService {
  final List<http.Response> gets = [];
  http.Response? postResponse;

  @override
  Future<http.Response> get(String endpoint,
          {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) async =>
      gets.removeAt(0);

  final List<dynamic> postedBodies = [];

  @override
  Future<http.Response> post(String endpoint,
      {Map<String, String>? headers, dynamic body, Duration? timeout}) async {
    postedBodies.add(body);
    return postResponse!;
  }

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

class _Conn implements ConnectivityService {
  @override
  Future<bool> checkServerReachable() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// tasks/spec-sync-server-deleted.md (T13): titik yang dihapus di server.
Map<String, dynamic> _tombstone(String id, String updatedAt) =>
    {'id': id, 'projectId': 'p1', 'isDeleted': true, 'updatedAt': updatedAt};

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
        connectivity: _Conn(),
        watermark: SyncWatermarkService());
  });

  group('pull', () {
    test('titik tanpa edit lokal dihapus dari HP dan disebut di hasil', () async {
      await db.saveGeoData(testRecord('g1', isSynced: true));
      await db.saveGeoData(testRecord('g2', isSynced: true));
      api.gets.add(_page([_tombstone('g1', '2026-12-10T00:00:00Z')]));
      final result = await sync.pullGeoDataFromServer('p1');
      expect(result.success, isTrue);
      expect(await db.getGeoDataById('g1'), isNull);
      expect(await db.getGeoDataById('g2'), isNotNull);
      expect(result.data!['removed'], 1);
      expect(result.message, contains('1 point deleted on the server was removed from this phone'));
    });

    test('titik dengan edit lokal disimpan dan ditandai', () async {
      await db.saveGeoData(testRecord('g1', formData: {'Nama': 'Edit saya'}));
      api.gets.add(_page([_tombstone('g1', '2026-12-10T00:00:00Z')]));
      await sync.pullGeoDataFromServer('p1');
      final g = (await db.getGeoDataById('g1'))!;
      expect(g.deletedOnServer, isTrue);
      expect(g.formData['Nama'], 'Edit saya');
      expect(g.isSynced, isFalse);
    });

    test('tanda hapus untuk titik yang tidak ada di HP diabaikan', () async {
      api.gets.add(_page([_tombstone('zz', '2026-12-10T00:00:00Z')]));
      final result = await sync.pullGeoDataFromServer('p1');
      expect(result.success, isTrue);
      expect(result.data!['failed'], 0);
      expect(result.data!['removed'], 0);
    });
  });

  group('push dan pilihan user', () {
    http.Response deleted409() => http.Response(
        jsonEncode({'error_code': 'deleted_on_server', 'message': 'This point was deleted on the server.'}),
        409);

    test('409 deleted_on_server menandai titik, bukan konflik', () async {
      await db.saveGeoData(testRecord('g1'));
      api.postResponse = deleted409();
      final result = await sync.syncGeoData((await db.getGeoDataById('g1'))!, _project);
      expect(result.success, isFalse);
      expect(result.errorCode, 'deleted_on_server');
      expect((await db.getGeoDataById('g1'))!.deletedOnServer, isTrue);
      expect(await db.getSyncConflicts(), isEmpty);
    });

    test('Send again mengirim restore dan menghapus tandanya', () async {
      await db.saveGeoData(testRecord('g1').copyWith(deletedOnServer: true));
      api.postResponse = http.Response(
          jsonEncode({'data': _server('g1', updatedAt: '2026-12-11T00:00:00Z')}), 200);
      final result = await sync.sendDeletedPointAgain('g1');
      expect(result.success, isTrue);
      expect((api.postedBodies.single as Map)['restore'], isTrue);
      final g = (await db.getGeoDataById('g1'))!;
      expect(g.deletedOnServer, isFalse);
      expect(g.isSynced, isTrue);
    });

    test('Send again ditolak: pesan server, tanda tetap', () async {
      await db.saveGeoData(testRecord('g1').copyWith(deletedOnServer: true));
      api.postResponse = http.Response(
          jsonEncode({'error_code': 'restore_not_allowed', 'message': 'Only the collector can send it again.'}),
          403);
      final result = await sync.sendDeletedPointAgain('g1');
      expect(result.success, isFalse);
      expect(result.errorCode, 'restore_not_allowed');
      expect(result.message, 'Only the collector can send it again.');
      expect((await db.getGeoDataById('g1'))!.deletedOnServer, isTrue);
    });

    test('sync massal tidak mengirim titik yang dihapus di server', () async {
      await db.saveGeoData(testRecord('g1').copyWith(deletedOnServer: true));
      final result =
          await sync.syncMultipleGeoData([(await db.getGeoDataById('g1'))!], _project);
      expect(api.postedBodies, isEmpty);
      expect(result.failCount, 1);
      expect(result.errors.single, SyncService.deletedOnServerMessage);
    });

    test('Discard menghapus salinan di HP', () async {
      await db.saveGeoData(testRecord('g1').copyWith(deletedOnServer: true));
      await sync.discardDeletedPoint('g1');
      expect(await db.getGeoDataById('g1'), isNull);
    });
  });
}
