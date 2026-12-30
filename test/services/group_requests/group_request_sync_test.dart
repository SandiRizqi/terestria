import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/group_request.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/group_requests/group_request_store.dart';
import 'package:geoform_app/services/group_requests/group_request_sync.dart';
import 'package:geoform_app/services/photo_sync_service.dart';
import 'package:geoform_app/services/storage_service.dart';
import 'package:geoform_app/services/sync_service.dart';
import 'package:geoform_app/services/sync_watermark_service.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../support/geo_fixtures.dart';
import '../../support/sqlite_db.dart';

const _requests = GroupRequestSync.requestsEndpoint;
const _open = GroupRequestSync.openGroupsEndpoint;

http.Response _json(int status, Object body) => http.Response(jsonEncode(body), status,
    headers: {'content-type': 'application/json; charset=utf-8'});

http.Response _error(int status, String code, [Map<String, Object?> extra = const {}]) =>
    _json(status, {'success': false, 'error_code': code, 'message': 'Message for $code', ...extra});

/// Server tiruan dengan aturan `POST group-requests/` yang sama: `id` sama = satu permintaan.
class _Server implements ApiService {
  final List<String> calls = [];
  final Map<String, Map<String, Object?>> requests = {};
  List<Map<String, Object?>> groups = [
    {'id': 7, 'name': 'Sensus', 'geometryType': 'point', 'formFields': []},
  ];
  bool supported = true;

  /// Jawaban pengganti per endpoint: Response, Exception, atau null (tidak pernah menjawab).
  final Map<String, List<Object?>> replies = {};

  /// Server menerima, tetapi responsnya hilang di jalan.
  bool loseReply = false;

  Future<http.Response> _answer(String key, http.Response Function() normal) async {
    calls.add(key);
    final queue = replies[key];
    if (queue != null && queue.isNotEmpty) {
      final next = queue.removeAt(0);
      if (next == null) return Completer<http.Response>().future;
      if (next is Exception) throw next;
      return next as http.Response;
    }
    final response = normal();
    if (loseReply && key.startsWith('POST $_requests')) {
      loseReply = false;
      throw ApiException('timeout', isConnectionError: true);
    }
    return response;
  }

  @override
  Future<http.Response> get(String endpoint,
          {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) =>
      _answer('GET $endpoint', () {
        if (!supported) return http.Response('<h1>Not Found</h1>', 404);
        return endpoint == _open
            ? _json(200, {'success': true, 'data': groups})
            : _json(200, {'success': true, 'data': requests.values.toList()});
      });

  @override
  Future<http.Response> post(String endpoint,
          {Map<String, String>? headers, dynamic body, Duration? timeout}) =>
      _answer('POST $endpoint', () {
        if (endpoint == '/mobile/geodata/') {
          return _json(200, {
            'success': true,
            'data': {'id': body['id'], 'updatedAt': '2026-12-21T00:00:00Z'},
          });
        }
        if (!endpoint.startsWith(_requests)) return _json(200, {'success': true, 'data': {}});
        if (!supported) return http.Response('<h1>Not Found</h1>', 404);
        if (endpoint.endsWith('/cancel/')) {
          final r = requests[endpoint.split('/')[3]];
          if (r == null) return _error(404, 'not_found');
          if (r['status'] != 'pending') return _error(409, 'already_decided', {'data': r});
          r['status'] = 'cancelled';
          return _json(200, {'success': true, 'data': r});
        }
        final known = requests.containsKey(body['id']);
        final r = requests.putIfAbsent(
            body['id'], () => serverRequest(body['id'], projectId: body['projectId']));
        return _json(known ? 200 : 201, {'success': true, 'data': r});
      });

  static Map<String, Object?> serverRequest(String id,
          {String projectId = 'p1', String status = 'pending', bool inGroup = false}) =>
      {
        'id': id, 'projectId': projectId, 'groupId': 7, 'groupName': 'Sensus',
        'status': status, 'note': '', 'requestedBy': 'budi',
        'requestedAt': '2026-12-21T01:00:00Z', 'decidedBy': null, 'decidedAt': null,
        'decisionNote': '', 'inGroup': inGroup,
      };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Conn implements ConnectivityService {
  @override
  Future<bool> checkServerReachable() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Project _project(String id, {bool synced = true}) => Project(
      id: id,
      name: 'Project $id',
      description: '',
      geometryType: GeometryType.point,
      formFields: const [],
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
      isSynced: synced,
      createdBy: 'budi',
    );

const _group =
    OpenGroup(id: 7, name: 'Sensus', description: '', geometryType: 'point', formFields: []);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final db = DatabaseService();
  late _Server server;
  late GroupRequestStore store;
  late GroupRequestSync sync;
  var username = 'budi';
  var online = true;
  var now = DateTime(2026, 12, 21, 8);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await useTestSqlite();
    username = 'budi';
    online = true;
    now = DateTime(2026, 12, 21, 8);
    server = _Server();
    store = GroupRequestStore(db);
    sync = GroupRequestSync(
      api: server,
      store: store,
      projectById: db.getProjectById,
      username: () async => username,
      now: () => now,
      isOnline: () => online,
      timeout: const Duration(milliseconds: 60),
    );
    await db.saveProject(_project('p1'));
  });

  Future<GroupRequest> only([String project = 'p1']) async =>
      (await store.forProject(username, project)).single;

  int count(String call) => server.calls.where((c) => c == call).length;

  test('antrean offline terkirim saat sync dan menunggu persetujuan', () async {
    await sync.queue(_project('p1'), _group, note: ' tolong ');
    expect((await only()).state, GroupRequestState.waitingToSend);
    expect(await store.queuedCount('Budi '), 1);

    await sync.run();

    expect((await only()).state, GroupRequestState.waitingForApproval);
    expect(await store.queuedCount('budi'), 0);
  });

  test('respons hilang: kirim ulang memakai id yang sama', () async {
    await sync.queue(_project('p1'), _group);
    server.loseReply = true;
    await sync.run();
    expect((await only()).state, GroupRequestState.waitingToSend);

    for (var i = 0; i < 3; i++) {
      await sync.run();
    }

    expect(server.requests, hasLength(1));
    expect((await only()).state, GroupRequestState.waitingForApproval);
  });

  test('project belum terkirim: tetap antre tanpa memanggil server', () async {
    await db.saveProject(_project('p1', synced: false));
    await sync.queue(_project('p1'), _group);
    await sync.run();
    expect(count('POST $_requests'), 0);
    expect((await only()).state, GroupRequestState.waitingToSend);
  });

  test('404 project_not_on_server dan error server tetap antre', () async {
    await sync.queue(_project('p1'), _group);
    for (final reply in [
      _error(404, 'project_not_on_server'),
      http.Response('oops', 503),
      http.Response('<html>login wifi</html>', 200),
      http.Response('gateway', 403),
    ]) {
      server.replies['POST $_requests'] = [reply];
      await sync.run();
      expect((await only()).state, GroupRequestState.waitingToSend);
    }
  });

  test('422: tidak dikirim lagi, field yang salah disimpan, daftar group disegarkan', () async {
    await sync.run();
    await sync.queue(_project('p1'), _group);
    server.replies['POST $_requests'] = [
      _error(422, 'incompatible', {
        'errors': [
          {'code': 'field_missing', 'label': 'A', 'message': 'Add a Text field named "A".'}
        ]
      })
    ];
    final before = count('GET $_open');
    await sync.run();

    final r = await only();
    expect(r.state, GroupRequestState.notSent);
    expect(r.errorIssues.single.message, 'Add a Text field named "A".');
    expect(r.errorMessage, 'Message for incompatible');
    expect(count('GET $_open'), before + 1);
    expect(await store.queuedCount('budi'), 0, reason: 'must not trigger auto-sync again');
    await sync.run();
    expect(count('POST $_requests'), 1);
  });

  test('409 already_in_group dianggap sudah di group', () async {
    await sync.queue(_project('p1'), _group);
    server.replies['POST $_requests'] = [_error(409, 'already_in_group')];
    await sync.run();
    expect((await only()).isActive, isTrue);
  });

  test('sudah diajukan dari HP lain: permintaan server yang dipakai', () async {
    server.requests['other'] = _Server.serverRequest('other');
    await sync.queue(_project('p1'), _group);
    server.replies['POST $_requests'] = [
      _json(200, {'success': true, 'data': server.requests['other']})
    ];
    await sync.run();
    expect((await only()).id, 'other');
  });

  test('batal sebelum terkirim: hilang dari HP tanpa memanggil server', () async {
    final r = await sync.queue(_project('p1'), _group);
    await sync.cancel(r!);
    await sync.run();
    expect(await store.forProject('budi', 'p1'), isEmpty);
    expect(count('POST $_requests'), 0);
  });

  test('batal setelah respons hilang tetap dibatalkan di server', () async {
    final r = await sync.queue(_project('p1'), _group);
    server.loseReply = true;
    await sync.run();
    await sync.cancel(r!);
    expect((await only()).state, GroupRequestState.cancelling);
    await sync.run();
    expect(server.requests.values.single['status'], 'cancelled');
    expect((await only()).state, GroupRequestState.cancelled);
  });

  test('batal untuk kiriman yang tidak pernah sampai: baris dihapus', () async {
    final r = await sync.queue(_project('p1'), _group);
    server.replies['POST $_requests'] = [ApiException('x', isConnectionError: true)];
    await sync.run();
    await sync.cancel(r!);
    await sync.run();
    expect(await store.forProject('budi', 'p1'), isEmpty);
  });

  test('batal offline tetapi sudah diputuskan: keputusan server berlaku', () async {
    final r = await sync.queue(_project('p1'), _group);
    await sync.run();
    await sync.cancel(r!);
    server.requests[r.id]!.addAll({'status': 'approved', 'inGroup': true});
    await sync.run();
    expect((await only()).state, GroupRequestState.approved);
  });

  test('dibatalkan selagi dikirim: pembatalan tidak hilang', () async {
    final r = await sync.queue(_project('p1'), _group);
    await store.save(r!.copyWith(sendAttempted: true));
    final slow = _SlowPost(server, () => sync.cancel(r));
    sync = GroupRequestSync(
        api: slow, store: store, projectById: db.getProjectById, username: () async => username);
    await sync.run();
    expect((await only()).state, GroupRequestState.cancelling);
    await sync.run();
    expect((await only()).state, GroupRequestState.cancelled);
  });

  test('keputusan, alasan, dan keluar dari group ditarik dari server', () async {
    final r = await sync.queue(_project('p1'), _group);
    await sync.run();
    server.requests[r!.id]!.addAll({
      'status': 'rejected', 'decisionNote': 'Salah group', 'decidedAt': '2026-12-21T03:00:00Z',
    });
    await sync.refreshMine(force: true);
    expect((await only()).state, GroupRequestState.rejected);
    expect((await only()).decisionNote, 'Salah group');

    server.requests[r.id]!.addAll({'status': 'approved', 'inGroup': false});
    await sync.refreshMine(force: true);
    expect((await only()).state, GroupRequestState.removedFromGroup);

    server.requests.clear();
    await sync.refreshMine(force: true);
    expect(await store.forProject('budi', 'p1'), isEmpty);
  });

  test('status paling sering diambil sekali per menit', () async {
    await sync.refreshMine();
    await sync.refreshMine();
    expect(count('GET $_requests'), 1);
    now = now.add(const Duration(minutes: 2));
    await sync.refreshMine();
    expect(count('GET $_requests'), 2);
  });

  test('offline: membuka detail project tidak memanggil server', () async {
    online = false;
    await sync.refreshGroups();
    await sync.refreshMine();
    expect(server.calls, isEmpty);
  });

  test('ganti akun: milik user lain tidak dikirim, ditampilkan, atau dihapus', () async {
    await sync.queue(_project('p1'), _group);
    username = 'siti';
    await sync.run();
    expect(server.requests, isEmpty);
    expect(await store.forProject('siti', 'p1'), isEmpty);
    expect(await store.forProject('budi', 'p1'), hasLength(1));
  });

  test('server lama: daftar group dihapus dan hanya ditanya sesekali', () async {
    await store.saveOpenGroups(OpenGroupList(const [_group], DateTime(2026)));
    server.supported = false;
    await sync.run();
    await sync.run();
    expect(await store.openGroups(), isNull);
    expect(server.calls, ['GET $_open']);
  });

  test('gagal jaringan tidak menghapus daftar group yang tersimpan', () async {
    await sync.refreshGroups(force: true);
    server.replies['GET $_open'] = [ApiException('x', isConnectionError: true)];
    await sync.refreshGroups(force: true);
    expect((await store.openGroups())!.groups.single.name, 'Sensus');
  });

  test('project dihapus dari HP: kiriman antre ikut dihapus, yang di server tidak', () async {
    await sync.queue(_project('p1'), _group);
    await sync.run();
    await sync.queue(_project('p1'), _group);
    await db.deleteProject('p1');
    expect((await only()).state, GroupRequestState.waitingForApproval);
  });

  group('bersama sync titik', () {
    SyncService service() => SyncService.forTest(
        apiService: server,
        storageService: StorageService(),
        photoSyncService: PhotoSyncService.forTest(apiService: server),
        connectivity: _Conn(),
        watermark: SyncWatermarkService(),
        groupRequests: sync);

    test('urutan: project, permintaan, status, lalu titik', () async {
      await db.saveProject(_project('p1', synced: false));
      await db.saveGeoData(testRecord('g1'));
      await sync.queue(_project('p1'), _group);
      final result = await service().syncAllUnsyncedData();
      expect(result.hasErrors, isFalse);
      expect(server.calls.take(5), [
        'POST /mobile/projects/', 'GET $_open', 'POST $_requests', 'GET $_requests',
        'POST /mobile/geodata/',
      ]);
    });

    for (final (name, reply) in <(String, Object? Function())>[
      ('mati', () => http.Response('down', 502)),
      ('tidak menjawab', () => null),
      ('tidak terjangkau', () => ApiException('x', isConnectionError: true)),
    ]) {
      test('endpoint permintaan $name: titik tetap terkirim dan sync tidak gagal', () async {
        await db.saveGeoData(testRecord('g1'));
        await sync.queue(_project('p1'), _group);
        for (final key in ['GET $_open', 'POST $_requests', 'GET $_requests']) {
          server.replies[key] = [reply(), reply(), reply()];
        }
        final result = await service().syncAllUnsyncedData();
        expect(result.geoDataSuccess, 1);
        expect(result.hasErrors, isFalse);
        expect((await only()).state, GroupRequestState.waitingToSend);
      });
    }
  });

  group('SQLite 10 ke 11', () {
    Future<void> backToV10() async {
      final raw = await db.database;
      await raw.execute('DROP TABLE group_requests');
      await raw.execute('DROP TABLE open_groups');
      await raw.execute('PRAGMA user_version = 10');
      await db.close();
    }

    test('data lama utuh dan tabel baru bisa dipakai', () async {
      await db.saveGeoData(testRecord('g1', points: 3));
      await backToV10();

      expect((await db.loadProjects()).single.id, 'p1');
      expect((await db.loadGeoData('p1')).single.points, hasLength(3));
      expect(await (await db.database).getVersion(), DatabaseService.schemaVersion);
      await sync.queue(_project('p1'), _group);
      expect(await store.queuedCount('budi'), 1);
    });

    test('dijalankan ulang tidak menghapus antrean', () async {
      await sync.queue(_project('p1'), _group);
      await (await db.database).execute('PRAGMA user_version = 10');
      await db.close();
      expect(await store.queuedCount('budi'), 1);
    });
  });
}

/// Menjalankan [during] saat permintaan sedang dikirim, sekali.
class _SlowPost implements ApiService {
  _SlowPost(this.inner, this.during);

  final _Server inner;
  Future<void> Function()? during;

  @override
  Future<http.Response> get(String endpoint,
          {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) =>
      inner.get(endpoint);

  @override
  Future<http.Response> post(String endpoint,
      {Map<String, String>? headers, dynamic body, Duration? timeout}) async {
    final response = await inner.post(endpoint, body: body);
    final action = during;
    during = null;
    await action?.call();
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
