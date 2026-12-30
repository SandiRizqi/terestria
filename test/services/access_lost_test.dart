import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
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

/// tasks/spec-sync-access-lost.md (T15): akses ke project dicabut.
class _Api implements ApiService {
  final Map<String, http.Response> responses = {};
  final List<String> endpoints = [];
  final List<dynamic> bodies = [];

  @override
  Future<http.Response> post(String endpoint,
      {Map<String, String>? headers, dynamic body, Duration? timeout}) async {
    endpoints.add(endpoint);
    bodies.add(body);
    return responses[endpoint] ?? http.Response('{}', 404);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conn implements ConnectivityService {
  @override
  Future<bool> checkServerReachable() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Project _p(String id, {bool synced = true, String? lost}) => Project(
      id: id,
      name: 'Project $id',
      description: '',
      geometryType: GeometryType.point,
      formFields: const [],
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
      isSynced: synced,
      accessLost: lost,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final db = DatabaseService();
  late _Api api;
  late SyncService sync;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await useTestSqlite();
    api = _Api();
    sync = SyncService.forTest(
        apiService: api,
        storageService: StorageService(),
        photoSyncService: PhotoSyncService.forTest(apiService: api),
        connectivity: _Conn(),
        watermark: SyncWatermarkService());
  });

  group('cek akses', () {
    test('menandai, memulihkan, dan hanya menanyakan project yang pernah ke server', () async {
      await db.saveProject(_p('keluar'));
      await db.saveProject(_p('dihapus'));
      await db.saveProject(_p('kembali', lost: 'not_member'));
      await db.saveProject(_p('asing'));
      await db.saveProject(_p('lokal', synced: false));
      api.responses[SyncService.projectAccessEndpoint] = http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'keluar': 'not_member',
              'dihapus': 'deleted',
              'kembali': 'member',
              'asing': 'unknown',
            }
          }),
          200);

      final lost = await sync.checkProjectAccess();

      final sent = Set.of((api.bodies.single as Map)['ids'] as List);
      expect(sent, {'keluar', 'dihapus', 'kembali', 'asing'});
      expect(lost.map((p) => p.id).toSet(), {'keluar', 'dihapus'});
      expect((await db.getProjectById('keluar'))!.accessLost, 'not_member');
      expect((await db.getProjectById('dihapus'))!.accessLost, 'deleted');
      expect((await db.getProjectById('kembali'))!.accessLost, isNull);
      expect((await db.getProjectById('asing'))!.accessLost, isNull);
    });

    test('project yang sudah ditandai tidak dilaporkan lagi', () async {
      await db.saveProject(_p('keluar', lost: 'not_member'));
      api.responses[SyncService.projectAccessEndpoint] = http.Response(
          jsonEncode({'success': true, 'data': {'keluar': 'not_member'}}), 200);
      expect(await sync.checkProjectAccess(), isEmpty);
    });

    test('server lama (404) tidak mengubah apa pun', () async {
      await db.saveProject(_p('a'));
      expect(await sync.checkProjectAccess(), isEmpty);
      expect((await db.getProjectById('a'))!.accessLost, isNull);
    });
  });

  group('dijalankan dari sync', () {
    test('auto-sync / sync semua menjalankan cek akses, paling sering sekali per interval', () async {
      await db.saveProject(_p('keluar'));
      api.responses[SyncService.projectAccessEndpoint] = http.Response(
          jsonEncode({'success': true, 'data': {'keluar': 'not_member'}}), 200);

      await sync.syncAllUnsyncedData();
      expect((await db.getProjectById('keluar'))!.accessLost, 'not_member');
      final calls = api.endpoints.where((e) => e == SyncService.projectAccessEndpoint).length;
      expect(calls, 1);

      await sync.syncAllUnsyncedData();
      expect(api.endpoints.where((e) => e == SyncService.projectAccessEndpoint).length, 1);
    });

    test('tarik data project juga menjalankan cek akses', () async {
      await db.saveProject(_p('keluar'));
      api.responses[SyncService.projectAccessEndpoint] = http.Response(
          jsonEncode({'success': true, 'data': {'keluar': 'deleted'}}), 200);
      await sync.maybeCheckProjectAccess();
      expect((await db.getProjectById('keluar'))!.accessLost, 'deleted');
    });
  });

  group('dikeluarkan dari tugas (`send_only`)', () {
    void reply(Map<String, String> data, List<String> sendOnly) =>
        api.responses[SyncService.projectAccessEndpoint] = http.Response(
            jsonEncode({'success': true, 'data': data, 'send_only': sendOnly}), 200);

    test('titik lama tetap terkirim, titik baru tidak bisa dibuat', () async {
      await db.saveProject(_p('p1', lost: 'not_member'));
      await db.saveGeoData(testRecord('g1'));
      reply({'p1': 'not_member'}, ['p1']);
      api.responses[SyncService.geoDataPushEndpoint] =
          http.Response(jsonEncode({'success': true, 'data': {}}), 201);

      await sync.checkProjectAccess();
      final p = (await db.getProjectById('p1'))!;
      expect((p.accessLost, p.isViewOnly, p.canSend), ('send_only', true, true));
      expect((await sync.syncProjectAndData(p)).successCount, 1);
      expect((await db.getGeoDataById('g1'))!.isSynced, isTrue);
    });

    test('project yang dihapus tetap tidak dikirim', () async {
      await db.saveProject(_p('p1'));
      reply({'p1': 'deleted'}, ['p1']);
      await sync.checkProjectAccess();
      final p = (await db.getProjectById('p1'))!;
      expect((p.accessLost, p.canSend), ('deleted', false));
    });

    test('ditugaskan lagi: akses pulih', () async {
      await db.saveProject(_p('p1', lost: 'send_only'));
      reply({'p1': 'member'}, []);
      await sync.checkProjectAccess();
      expect((await db.getProjectById('p1'))!.accessLost, isNull);
    });
  });

  group('push', () {
    test('403 not_a_member menandai project dan melewati sisa batch', () async {
      final project = _p('p1');
      await db.saveProject(project);
      await db.saveGeoData(testRecord('g1'));
      await db.saveGeoData(testRecord('g2'));
      api.responses[SyncService.geoDataPushEndpoint] = http.Response(
          jsonEncode({'error_code': 'not_a_member', 'message': 'You no longer have access to this project.'}),
          403);

      final result = await sync.syncMultipleGeoData(
          [(await db.getGeoDataById('g1'))!, (await db.getGeoDataById('g2'))!], project);

      expect(api.endpoints.length, 1);
      expect(result.failCount, 2);
      expect((await db.getProjectById('p1'))!.accessLost, 'not_member');
    });

    test('410 project_deleted menandai project', () async {
      final project = _p('p1');
      await db.saveProject(project);
      await db.saveGeoData(testRecord('g1'));
      api.responses[SyncService.geoDataPushEndpoint] = http.Response(
          jsonEncode({'error_code': 'project_deleted', 'message': 'This project was deleted on the server.'}),
          410);
      final result = await sync.syncGeoData((await db.getGeoDataById('g1'))!, project);
      expect(result.errorCode, 'project_deleted');
      expect((await db.getProjectById('p1'))!.accessLost, 'deleted');
    });

    test('project lihat-saja tidak dikirim', () async {
      final project = _p('p1', lost: 'deleted');
      await db.saveProject(project);
      await db.saveGeoData(testRecord('g1'));
      final result =
          await sync.syncMultipleGeoData([(await db.getGeoDataById('g1'))!], project);
      expect(api.endpoints, isEmpty);
      expect(result.failCount, 1);
    });
  });
}
