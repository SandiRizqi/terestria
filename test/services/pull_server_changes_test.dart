import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/geo_data_model.dart';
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

/// Penolakan dan perubahan form dari WebGIS sampai ke HP tanpa notifikasi push (UAT B1, B2).

class _Api implements ApiService {
  String projectUpdatedAt = '2026-12-01T00:00:00Z';
  List<Map<String, dynamic>> rejected = [];
  bool offline = false;
  final endpoints = <String>[];

  @override
  Future<http.Response> get(String endpoint,
      {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) async {
    endpoints.add(endpoint);
    if (offline) throw const SocketException('offline');
    if (endpoint.contains('by-project')) {
      return http.Response(jsonEncode({'total_pages': 1, 'data': rejected}), 200);
    }
    return http.Response(
        jsonEncode({
          'id': 'p1',
          'name': 'Kebun',
          'description': '',
          'geometryType': 'point',
          'formFields': [
            {'id': 'f', 'label': 'Blok', 'type': 'text', 'required': true}
          ],
          'createdBy': 'budi',
          'createdAt': '2026-12-01T00:00:00Z',
          'updatedAt': projectUpdatedAt,
        }),
        200);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conn implements ConnectivityService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _rejection(String id, {String at = '2026-12-30T03:00:00Z'}) => {
      'id': id,
      'projectId': 'p1',
      'formData': {'Blok': 'A'},
      'points': [
        {'latitude': -1.0, 'longitude': 112.0, 'timestamp': '2026-12-01T00:00:00Z'}
      ],
      'createdAt': '2026-12-01T00:00:00Z',
      'updatedAt': at,
      'verifiedAt': at,
      'collectedBy': 'siti',
      'verificationStatus': 'rejected',
      'verificationNote': 'Foto buram',
    };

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
    await db.saveProject(Project(
      id: 'p1',
      name: 'Kebun',
      description: '',
      geometryType: GeometryType.point,
      formFields: const [],
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
      isSynced: true,
      createdBy: 'budi',
    ));
    await db.saveGeoData(GeoData(
      id: 'g1',
      projectId: 'p1',
      formData: const {'Blok': 'A'},
      points: const [],
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
      isSynced: true,
      collectedBy: 'siti',
      serverUpdatedAt: DateTime.utc(2026, 12, 1),
    ));
  });

  test('penolakan sampai ke titik di HP; titik orang lain tidak diunduh', () async {
    api.rejected = [_rejection('g1'), _rejection('lain')];
    expect(await sync.pullServerChanges(), 1);
    final local = await db.getGeoDataById('g1');
    expect(local?.verificationStatus, 'rejected');
    expect(local?.verificationNote, 'Foto buram');
    expect(await db.getGeoDataById('lain'), isNull);

    // Putaran berikutnya hanya meminta yang baru, dan yang sama tidak dihitung lagi.
    expect(await sync.pullServerChanges(), 0);
    expect(api.endpoints.where((e) => e.contains('by-project')).last,
        contains('updated_after=2026-12-30T03%3A00%3A00.000Z'));
  });

  test('form yang diubah di WebGIS sampai ke HP', () async {
    api.projectUpdatedAt = '2026-12-31T00:00:00Z';
    expect(await sync.pullServerChanges(), 1);
    expect((await db.getProjectById('p1'))?.formFields.single.label, 'Blok');
    expect(await sync.pullServerChanges(), 0);
  });

  test('edit yang belum terkirim tidak tertimpa', () async {
    final g = (await db.getGeoDataById('g1'))!;
    await db.saveGeoData(g.copyWith(formData: {'Blok': 'B'}, isSynced: false));
    api.rejected = [_rejection('g1')];
    await sync.pullServerChanges();
    final local = await db.getGeoDataById('g1');
    expect(local?.formData['Blok'], 'B');
    expect(local?.isSynced, isFalse);
    expect(local?.verificationNote, 'Foto buram');
  });

  test('server tidak terjangkau: berhenti di project pertama, tanpa galat', () async {
    api.offline = true;
    expect(await sync.pullServerChanges(), 0);
    expect(api.endpoints, hasLength(1));
  });
}
