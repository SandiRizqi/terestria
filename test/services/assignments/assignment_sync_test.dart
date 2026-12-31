import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/assignment.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/assignments/assignment_store.dart';
import 'package:geoform_app/services/assignments/assignment_sync.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/photo_sync_service.dart';
import 'package:geoform_app/services/storage_service.dart';
import 'package:geoform_app/services/sync_service.dart';
import 'package:geoform_app/services/sync_watermark_service.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../support/geo_fixtures.dart';
import '../../support/sqlite_db.dart';

const _list = AssignmentSync.endpoint;

http.Response _json(int status, Object body) => http.Response(jsonEncode(body), status,
    headers: {'content-type': 'application/json; charset=utf-8'});

Map<String, dynamic> _assignment(String id, {String status = 'active', String projectId = 'p1'}) =>
    {'id': id, 'name': 'Tugas $id', 'projectId': projectId, 'status': status, 'codeField': 'Patok ID'};

Map<String, dynamic> _target(String id, {String status = 'todo'}) =>
    {'id': id, 'code': 'P-$id', 'status': status, 'latitude': -6.2, 'longitude': 106.8};

class _Server implements ApiService {
  final List<String> calls = [];
  final List<Map> pushed = [];
  List<Map<String, dynamic>> assignments = [_assignment('a1')];
  Map<String, List<Map<String, dynamic>>> targets = {
    'a1': [_target('t1'), _target('t2')],
  };

  /// Jawaban pengganti per alamat: Response, Exception, atau null (tidak pernah menjawab).
  final Map<String, Object?> replies = {};

  @override
  Future<http.Response> get(String endpoint,
      {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) async {
    calls.add('GET $endpoint');
    final path = endpoint.split('?').first;
    if (replies.containsKey(path)) {
      final reply = replies[path];
      if (reply == null) return Completer<http.Response>().future;
      if (reply is Exception) throw reply;
      return reply as http.Response;
    }
    if (path == _list) return _json(200, {'success': true, 'data': assignments});
    if (path.startsWith(_list)) {
      final data = targets[path.split('/')[3]]!;
      final version = 'v${jsonEncode(data).hashCode}';
      return Uri.parse(endpoint).queryParameters['version'] == version
          ? _json(200, {'success': true, 'version': version, 'unchanged': true})
          : _json(200, {'success': true, 'version': version, 'unchanged': false, 'data': data});
    }
    return _json(404, {});
  }

  @override
  Future<http.Response> post(String endpoint,
      {Map<String, String>? headers, dynamic body, Duration? timeout}) async {
    calls.add('POST $endpoint');
    if (endpoint == SyncService.geoDataPushEndpoint) pushed.add(body as Map);
    return _json(200, {
      'success': true,
      'data': {'updatedAt': '2027-01-10T03:00:00Z'},
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conn implements ConnectivityService {
  @override
  bool get isOnline => true;

  @override
  Future<bool> checkServerReachable() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Project _project(String id) => Project(
    id: id, name: 'Tugas', description: '', geometryType: GeometryType.point,
    formFields: [FormFieldModel(id: 'f', label: 'Patok ID', type: FieldType.text)],
    createdAt: DateTime(2027), updatedAt: DateTime(2027), isSynced: true);

void main() {
  final db = DatabaseService();
  late _Server server;
  late AssignmentStore store;
  late List<String> fetched;
  late DateTime now;
  var online = true;
  var username = 'budi';

  AssignmentSync build({Future<void> Function(String)? fetchProject}) => AssignmentSync(
        api: server,
        store: store,
        username: () async => username,
        hasProject: (id) async => await db.getProjectById(id) != null,
        fetchProject: fetchProject ?? (id) async => fetched.add(id),
        now: () => now,
        isOnline: () => online,
        timeout: const Duration(milliseconds: 200),
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await useTestSqlite();
    server = _Server();
    store = AssignmentStore(db);
    fetched = [];
    now = DateTime(2027, 1, 10, 10);
    online = true;
    username = 'budi';
    await db.saveProject(_project('p1'));
  });

  test('tugas dan target tersimpan; isi yang sama tidak diunduh lagi', () async {
    final sync = build();
    expect(await sync.refresh(), AssignmentRefresh.done);
    expect((await store.list('Budi')).single.name, 'Tugas a1');
    expect(await store.targets('budi', 'a1'), hasLength(2));
    expect(await store.fetchedAt('budi'), now);

    await sync.refresh();
    expect(server.calls.last, contains('?version='));
    expect(await store.targets('budi', 'a1'), hasLength(2));

    server.targets['a1'] = [_target('t1', status: 'approved')];
    await sync.refresh();
    expect((await store.targets('budi', 'a1')).single.status, TargetStatus.approved);
  });

  test('dikeluarkan dari tugas: tugas dan targetnya hilang, titiknya tetap ada', () async {
    await build().refresh();
    await db.saveGeoData(testRecord('g1').copyWith(targetId: 't1'));
    server.assignments = [];
    expect(await build().refresh(), AssignmentRefresh.done);
    expect(await store.list('budi'), isEmpty);
    expect(await store.targets('budi', 'a1'), isEmpty);
    expect((await db.getGeoDataById('g1'))!.targetId, 't1');
  });

  test('server lama: tidak didukung, dan tugas yang sudah di HP tidak dihapus', () async {
    server.replies[_list] = http.Response('<h1>Not Found</h1>', 404);
    expect(await build().refresh(), AssignmentRefresh.notSupported);
    expect(await store.fetchedAt('budi'), isNull);

    server.replies.clear();
    await build().refresh();
    server.replies[_list] = http.Response('<h1>Not Found</h1>', 404);
    await build().refresh();
    expect(await store.list('budi'), hasLength(1));
  });

  for (final (name, reply) in <(String, Object?)>[
    ('mati', http.Response('down', 502)),
    ('halaman hotspot', http.Response('<html>', 200)),
    ('tidak menjawab', null),
    ('tidak terjangkau', ApiException('x', isConnectionError: true)),
  ]) {
    test('gagal ($name) tidak menghapus apa pun', () async {
      await build().refresh();
      server.replies[_list] = reply;
      expect(await build().refresh(), AssignmentRefresh.failed);
      expect(await store.targets('budi', 'a1'), hasLength(2));
    });
  }

  test('target satu tugas gagal: tugas lain tetap diperbarui', () async {
    server.assignments = [_assignment('a1'), _assignment('a2')];
    server.targets['a2'] = [_target('t9')];
    server.replies['${_list}a1/targets/'] = http.Response('down', 502);
    expect(await build().refresh(), AssignmentRefresh.failed);
    expect(await store.list('budi'), hasLength(2));
    expect((await store.targets('budi', 'a2')).single.id, 't9');
  });

  test('project tugas yang belum ada di HP ikut diunduh', () async {
    server.assignments = [_assignment('a1'), _assignment('a2', projectId: 'p2')];
    server.targets['a2'] = [];
    await build().refresh();
    expect(fetched, ['p2']);
  });

  test('ganti akun: milik user lain tidak terlihat dan tidak tersimpan', () async {
    await build().refresh();
    username = 'siti';
    expect(await store.list('siti'), isEmpty);
    expect(await store.fetchedAt('siti'), isNull);
  });

  test('beranda: paling sering sekali per dua menit, per user, dan hanya online', () async {
    final sync = build();
    int lists() => server.calls.where((c) => c == 'GET $_list').length;
    online = false;
    await sync.refreshIfDue();
    expect(lists(), 0);
    online = true;
    await sync.refreshIfDue();
    await sync.refreshIfDue();
    expect(lists(), 1);
    username = 'siti';
    await sync.refreshIfDue();
    expect(lists(), 2);
  });

  group('bersama sync titik', () {
    late AssignmentSync sync;
    late SyncService service;

    setUp(() {
      service = SyncService.forTest(
          apiService: server,
          storageService: StorageService(),
          photoSyncService: PhotoSyncService.forTest(apiService: server),
          connectivity: _Conn(),
          watermark: SyncWatermarkService(),
          refreshAssignments: () => sync.refresh());
      sync = build();
    });

    test('target dikirim pada kiriman pertama saja, lalu status target disegarkan', () async {
      await db.saveGeoData(testRecord('g1').copyWith(targetId: 't1'));
      expect((await service.syncAllUnsyncedData()).geoDataSuccess, 1);
      expect(server.pushed.single['assignment_target_id'], 't1');
      expect(server.calls.indexOf('POST ${SyncService.geoDataPushEndpoint}'),
          lessThan(server.calls.indexOf('GET $_list')));

      // Pemeriksa mungkin sudah memindahkan targetnya: edit berikutnya tidak menimpanya.
      final sent = (await db.getGeoDataById('g1'))!;
      expect(sent.targetId, 't1');
      await db.saveGeoData(sent.copyWith(isSynced: false));
      await service.syncAllUnsyncedData();
      expect(server.pushed.last.containsKey('assignment_target_id'), isFalse);
    });

    test('tombol Sync di project ikut menyegarkan status target', () async {
      await db.saveGeoData(testRecord('g1'));
      await service.syncProjectAndData(_project('p1'));
      expect(server.calls, isNot(contains('GET $_list')));
      await db.saveGeoData(testRecord('g2').copyWith(targetId: 't1'));
      await service.syncProjectAndData(_project('p1'));
      expect(server.calls, contains('GET $_list'));
    });

    test('terkirim lalu sinyal putus: target tidak kembali menjadi To do', () async {
      await sync.refresh();
      Future<Map<String, (TargetStatus, String?)>> states() async => {
            for (final t in await store.targets('budi', 'a1')) t.id: (t.status, t.doneBy),
          };
      server.replies[_list] = ApiException('putus');
      await db.saveGeoData(testRecord('g1').copyWith(targetId: 't1'));
      await service.syncAllUnsyncedData();
      expect(await states(),
          {'t1': (TargetStatus.submitted, 'budi'), 't2': (TargetStatus.todo, null)});

      // Server tetap yang menentukan, walau isinya tidak berubah sejak terakhir diambil.
      server.replies.clear();
      await sync.refresh();
      expect((await states())['t1'], (TargetStatus.todo, null));
    });

    test('target yang sudah disetujui tidak mundur', () async {
      server.targets['a1'] = [_target('t1', status: 'approved')];
      await sync.refresh();
      await store.markSubmitted('t1', 'budi');
      expect((await store.targets('budi', 'a1')).single.status, TargetStatus.approved);
    });

    test('titik biasa tidak membawa key baru', () async {
      await db.saveGeoData(testRecord('g1'));
      await service.syncAllUnsyncedData();
      expect(server.pushed.single.containsKey('assignment_target_id'), isFalse);
    });

    test('endpoint tugas mati: titik tetap terkirim dan sync tidak gagal', () async {
      for (final reply in [http.Response('down', 502), null, ApiException('x')]) {
        server.replies[_list] = reply;
        await db.saveGeoData(testRecord('g${server.pushed.length}'));
        final result = await service.syncAllUnsyncedData();
        expect(result.geoDataSuccess, 1);
        expect(result.hasErrors, isFalse);
      }
    });

    test('unduhan project menunggu sync, dan sync menunggu tugas: tidak saling mengunci', () async {
      server.assignments = [_assignment('a1', projectId: 'baru')];
      sync = build(fetchProject: (id) => service.runExclusive(() async => fetched.add(id)));
      final fromHome = sync.refresh();
      final full = service.syncAllUnsyncedData();
      await Future.wait([fromHome, full]).timeout(const Duration(seconds: 5));
      expect(fetched, contains('baru'));
    });
  });

  group('SQLite 11 ke 12', () {
    test('data lama utuh, kolom dan tabel baru bisa dipakai', () async {
      await db.saveGeoData(testRecord('g1', points: 3));
      final raw = await db.database;
      for (final t in ['assignments', 'assignment_targets', 'assignment_lists']) {
        await raw.execute('DROP TABLE $t');
      }
      await raw.execute('DROP VIEW geo_data_full');
      await raw.execute('ALTER TABLE geo_data DROP COLUMN targetId');
      await raw.execute('CREATE VIEW geo_data_full AS SELECT g.*, m.points AS points '
          'FROM geo_data g LEFT JOIN geo_data_geometry m ON m.geoDataId = g.id');
      await raw.execute('PRAGMA user_version = 11');
      await db.close();

      final old = (await db.loadGeoData('p1')).single;
      expect((old.points.length, old.targetId), (3, null));
      expect(await (await db.database).getVersion(), DatabaseService.schemaVersion);
      await db.saveGeoData(old.copyWith(targetId: 't1'));
      expect((await db.loadGeoData('p1')).single.targetId, 't1');
      expect((await db.loadGeoDataListChecked('p1')).records.single.targetId, 't1');
      await build().refresh();
      expect(await store.list('budi'), hasLength(1));
    });

    test('kosongkan data lokal ikut menghapus tugas', () async {
      await build().refresh();
      await db.clearAllData();
      expect(await store.fetchedAt('budi'), isNull);
      expect(await store.targets('budi', 'a1'), isEmpty);
    });
  });
}
