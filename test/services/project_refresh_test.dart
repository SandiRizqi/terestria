import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/photo_sync_service.dart';
import 'package:geoform_app/services/storage_service.dart';
import 'package:geoform_app/services/sync_service.dart';
import 'package:geoform_app/services/sync_watermark_service.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/sqlite_db.dart';

/// Mengambil ulang satu project setelah formnya diubah di WebGIS.

class _Api implements ApiService {
  Object? reply;
  final endpoints = <String>[];

  @override
  Future<http.Response> get(String endpoint,
      {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) async {
    endpoints.add(endpoint);
    if (reply is Exception) throw reply!;
    return reply as http.Response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conn implements ConnectivityService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Project _local({bool synced = true}) => Project(
      id: 'p1',
      name: 'Kebun',
      description: '',
      geometryType: GeometryType.point,
      formFields: [FormFieldModel(id: 'f', label: 'Blok', type: FieldType.text)],
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
      isSynced: synced,
      createdBy: 'budi',
      collectors: const ['siti'],
    );

/// Bentuk `ProjectSerializer` backend untuk satu project (tanpa pembungkus `data`).
http.Response _server({String id = 'p1', String updatedAt = '2026-12-10T00:00:00Z'}) =>
    http.Response(
        jsonEncode({
          'id': id,
          'name': 'Kebun',
          'description': '',
          'geometryType': 'point',
          'formFields': [
            {'id': 'f', 'label': 'BLOK', 'type': 'text', 'required': false}
          ],
          'createdBy': 'budi',
          'createdAt': '2026-12-01T00:00:00Z',
          'updatedAt': updatedAt,
        }),
        200);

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

  test('form lebih baru dari server disimpan; kolaborator tetap', () async {
    await db.saveProject(_local());
    api.reply = _server();
    final p = await sync.refreshProjectFromServer('p1');
    expect(api.endpoints, ['/mobile/projects/p1/']);
    expect(p!.formFields.single.label, 'BLOK');
    expect((await db.getProjectById('p1'))!.formFields.single.label, 'BLOK');
    expect(p.collectors, ['siti']);
  });

  test('perubahan lokal yang belum terkirim tidak ditimpa', () async {
    await db.saveProject(_local(synced: false));
    api.reply = _server();
    expect((await sync.refreshProjectFromServer('p1'))!.formFields.single.label, 'Blok');
  });

  test('versi server yang tidak lebih baru diabaikan', () async {
    await db.saveProject(_local());
    api.reply = _server(updatedAt: '2026-11-01T00:00:00Z');
    expect((await sync.refreshProjectFromServer('p1'))!.formFields.single.label, 'Blok');
  });

  test('project yang belum ada di HP disimpan', () async {
    api.reply = _server();
    expect((await sync.refreshProjectFromServer('p1'))!.id, 'p1');
  });

  test('offline, 404, dan jawaban project lain: null, data HP tetap', () async {
    await db.saveProject(_local());
    for (final reply in [const SocketException('x'), http.Response('{}', 404), _server(id: 'p2')]) {
      api.reply = reply;
      expect(await sync.refreshProjectFromServer('p1'), isNull);
    }
    expect((await db.getProjectById('p1'))!.formFields.single.label, 'Blok');
    expect(await db.getProjectById('p2'), isNull);
  });
}
