import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/storage_service.dart';
import 'package:geoform_app/services/tracking/session_to_geodata.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/geo_fixtures.dart';
import '../support/sqlite_db.dart';

/// tasks/spec-sync-form-version.md: record mencatat versi form project saat
/// diisi; server menilainya dengan form itu.
Project _project({int? formVersion, bool isSynced = true}) => Project(
      id: 'p1',
      name: 'Kebun',
      description: '',
      geometryType: GeometryType.point,
      formFields: const [],
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
      isSynced: isSynced,
      formVersion: formVersion,
    );

class _Api implements ApiService {
  _Api(this.response, {this.whileUploading});
  final Map<String, dynamic> response;
  final Future<void> Function()? whileUploading;

  @override
  Future<http.Response> post(String endpoint,
          {Map<String, String>? headers, dynamic body, Duration? timeout}) async {
    await whileUploading?.call();
    return http.Response(jsonEncode(response), 200);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('model', () {
    test('project membaca formVersion dari server dan menyimpannya', () {
      final p = SyncService.parseProjectFromServer({
        'id': 'p1', 'name': 'Kebun', 'geometryType': 'point', 'formFields': [],
        'createdAt': '2026-12-01T00:00:00Z', 'updatedAt': '2026-12-01T00:00:00Z',
        'formVersion': 3,
      });
      expect(p.formVersion, 3);
      expect(Project.fromJson(p.toJson()).formVersion, 3);
      expect(p.copyWith(name: 'x').formVersion, 3);
    });

    test('record baru: versi project bila form tersinkron, null bila form diubah di HP', () {
      expect(_project(formVersion: 3).formVersionForNewRecord, 3);
      expect(_project(formVersion: 3, isSynced: false).formVersionForNewRecord, isNull);
      expect(_project().formVersionForNewRecord, isNull);
    });

    test('record dari tracking mencatat versi form project', () {
      GeoData build(Project p) => buildGeoData(
          id: 't1', project: p, points: [testPoint(0)], formData: const {});
      expect(build(_project(formVersion: 3)).formVersion, 3);
      expect(build(_project(formVersion: 3, isSynced: false)).formVersion, isNull);
    });

    test('edit record memakai versi form project saat ini', () {
      final g = testRecord('g1').copyWith(formVersion: 1);
      expect(g.withFormVersion(_project(formVersion: 3).formVersionForNewRecord).formVersion, 3);
      expect(g.withFormVersion(_project(formVersion: 3, isSynced: false).formVersionForNewRecord).formVersion,
          isNull);
    });

    test('record membawa formVersion lewat JSON, copyWith, dan payload push', () {
      final g = GeoData.fromJson({...testRecord('g1').toJson(), 'formVersion': 2});
      expect(g.formVersion, 2);
      expect(GeoData.fromJson(g.toJson()).formVersion, 2);
      expect(g.copyWith(formData: {}).formVersion, 2);
      expect(g.copyWith(formVersion: 5).formVersion, 5);
      final payload = SyncService.buildGeoDataPayload(g, _project(formVersion: 3), {});
      expect(payload['form_version'], 2);
      final none = SyncService.buildGeoDataPayload(testRecord('g2'), _project(), {});
      expect(none.containsKey('form_version'), isFalse);
    });
  });

  group('database', () {
    final service = DatabaseService();
    setUp(useTestSqlite);

    test('upgrade ke v10 menambah kolom tanpa mengubah record', () async {
      await createV8Database((db) async {
        await db.insert('geo_data', v8GeoDataRow(testRecord('lama')));
      });
      final db = await service.database;
      expect(await db.getVersion(), DatabaseService.schemaVersion);
      Future<List<String>> cols(String t) async =>
          [for (final c in await db.rawQuery('PRAGMA table_info($t)')) c['name'] as String];
      expect(await cols('projects'), contains('formVersion'));
      expect(await cols('geo_data'), contains('formVersion'));
      expect((await service.loadGeoData('p1')).single.formVersion, isNull);
    });

    test('project dan record menyimpan formVersion', () async {
      await service.saveProject(_project(formVersion: 4));
      expect((await service.getProjectById('p1'))!.formVersion, 4);
      await service.saveGeoData(testRecord('g1').copyWith(formVersion: 4));
      expect((await service.loadGeoData('p1')).single.formVersion, 4);
    });

    test('upload project menyimpan versi form dari respons server', () async {
      await service.saveProject(_project(isSynced: false));
      await service.saveGeoData(testRecord('tanpa'));
      final sync = SyncService.forTest(
          apiService: _Api({'message': 'ok', 'data': {'id': 'p1', 'formVersion': 3}}),
          storageService: StorageService());
      final result = await sync.syncProject(_project(isSynced: false));
      expect(result.success, isTrue);
      expect((await service.getProjectById('p1'))!.formVersion, 3);
      expect((await service.loadGeoData('p1')).single.formVersion, 3);
    });

    group('form server berbeda dari kiriman HP', () {
      Map<String, dynamic> server() => {
            ..._project(formVersion: 3).toJson(),
            'name': 'Nama baru',
            'updatedAt': '2026-12-31T00:00:00Z',
            'formFields': [
              {'id': 'w', 'label': 'Dari web', 'type': 'text'}
            ],
          };

      test('payload menyebut versi form yang menjadi dasar', () {
        expect(SyncService.projectPayload(_project(formVersion: 2))['form_version'], 2);
        expect(SyncService.projectPayload(_project()).containsKey('form_version'), isFalse);
      });

      test('HP memakai form gabungan dari server', () async {
        final sent = _project(formVersion: 2, isSynced: false);
        await service.saveProject(sent);
        await SyncService.forTest(
                apiService: _Api({'message': 'ok', 'data': server()}),
                storageService: StorageService())
            .syncProject(sent);
        final stored = (await service.getProjectById('p1'))!;
        expect(stored.formFields.single.label, 'Dari web');
        expect(stored.formVersion, 3);
        expect(stored.isSynced, isTrue);
      });

      test('project yang diedit lagi selama diunggah tidak ditimpa', () async {
        final sent = _project(formVersion: 2, isSynced: false);
        await service.saveProject(sent);
        await SyncService.forTest(
                apiService: _Api({'message': 'ok', 'data': server()},
                    whileUploading: () => service.saveProject(sent.copyWith(
                        name: 'Edit susulan',
                        updatedAt: sent.updatedAt.add(const Duration(minutes: 1))))),
                storageService: StorageService())
            .syncProject(sent);
        final stored = (await service.getProjectById('p1'))!;
        expect((stored.name, stored.isSynced, stored.formVersion), ('Edit susulan', false, 2));
      });
    });

    test('versi dari server dipakai project dan record tanpa versi', () async {
      await service.saveProject(_project(isSynced: false));
      await service.saveGeoData(testRecord('tanpa'));
      await service.saveGeoData(testRecord('lama').copyWith(formVersion: 1));
      await service.adoptProjectFormVersion('p1', 2);
      expect((await service.getProjectById('p1'))!.formVersion, 2);
      final byId = {for (final g in await service.loadGeoData('p1')) g.id: g.formVersion};
      expect(byId, {'tanpa': 2, 'lama': 1});
    });
  });
}
