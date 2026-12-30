import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/photo_sync_service.dart';
import 'package:geoform_app/services/push_dispatcher.dart';
import 'package:geoform_app/services/storage_service.dart';
import 'package:geoform_app/services/sync_service.dart';
import 'package:geoform_app/services/sync_watermark_service.dart';

import '../support/geo_fixtures.dart';
import '../support/sqlite_db.dart';

class _Api implements ApiService {
  final List<http.Response> gets = [];
  http.Response? postResponse;

  Object? getReply;

  @override
  Future<http.Response> get(String endpoint,
      {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) async {
    getEndpoints.add(endpoint);
    if (getReply is Exception) throw getReply!;
    return getReply as http.Response;
  }

  final List<String> getEndpoints = [];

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

/// tasks/spec-sync-notify-refresh.md (T19): notifikasi tentang titik.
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

  group('refreshRecordFromServer', () {
    test('titik baru disimpan', () async {
      api.getReply = http.Response(
          jsonEncode({'success': true, 'data': _server('g1', updatedAt: '2026-12-10T00:00:00Z', status: 'rejected', note: 'Ulangi', verifiedAt: '2026-12-10T00:00:00Z')}),
          200);
      expect(await sync.refreshRecordFromServer('g1'), RecordRefresh.updated);
      expect(api.getEndpoints.single, '/mobile/geodata/g1/');
      final g = (await db.getGeoDataById('g1'))!;
      expect((g.verificationStatus, g.verificationNote), ('rejected', 'Ulangi'));
    });

    test('penolakan untuk titik dengan edit lokal: edit tetap, ditandai', () async {
      await db.saveGeoData(testRecord('g1', formData: {'Nama': 'Edit saya'})
          .copyWith(serverUpdatedAt: DateTime.utc(2026, 12, 1)));
      api.getReply = http.Response(
          jsonEncode({'data': _server('g1', updatedAt: '2026-12-10T00:00:00Z', status: 'rejected', note: 'Ulangi', verifiedAt: '2026-12-10T00:00:00Z')}),
          200);
      await sync.refreshRecordFromServer('g1');
      final g = (await db.getGeoDataById('g1'))!;
      expect(g.formData['Nama'], 'Edit saya');
      expect(g.rejectedWhileEditing, isTrue);
    });

    test('410 deleted_on_server: aturan tanda hapus', () async {
      await db.saveGeoData(testRecord('g1', isSynced: true));
      api.getReply = http.Response(jsonEncode({'error_code': 'deleted_on_server'}), 410);
      expect(await sync.refreshRecordFromServer('g1'), RecordRefresh.deleted);
      expect(await db.getGeoDataById('g1'), isNull);
    });

    test('offline dan 404', () async {
      api.getReply = const SocketException('x');
      expect(await sync.refreshRecordFromServer('g1'), RecordRefresh.offline);
      api.getReply = http.Response('', 404);
      expect(await sync.refreshRecordFromServer('g1'), RecordRefresh.notFound);
    });
  });

  group('PushDispatcher', () {
    late List<String> calls;
    late PushDispatcher dispatcher;

    setUp(() {
      calls = [];
      dispatcher = PushDispatcher(
        refresh: (id) async {
          calls.add('refresh $id');
          return id == 'ada' ? RecordRefresh.updated : RecordRefresh.notFound;
        },
        openRecord: (projectId, id) async => calls.add('open $projectId/$id'),
        openNeedsFixing: (message) async => calls.add('fixes $message'),
        recordExists: (id) async => id == 'ada',
      );
    });

    test('jenis dikenal di foreground: unduh saja', () async {
      await dispatcher.onForeground({'type': 'record_rejected', 'project_id': 'p1', 'geodata_id': 'ada'});
      expect(calls, ['refresh ada']);
    });

    test('jenis tak dikenal / tanpa id: tidak melakukan apa pun', () async {
      await dispatcher.onForeground({'type': 'announcement'});
      await dispatcher.onOpened({'type': 'record_rejected'});
      expect(calls, isEmpty);
    });

    test('tap: titik sudah di HP dibuka tanpa menunggu unduhan', () async {
      final gate = Completer<RecordRefresh>();
      final d = PushDispatcher(
        refresh: (id) {
          calls.add('refresh $id');
          return gate.future;
        },
        openRecord: (projectId, id) async => calls.add('open $projectId/$id'),
        openNeedsFixing: (m) async => calls.add('fixes $m'),
        recordExists: (id) async => true,
      );
      await d.onOpened({'type': 'record_rejected', 'project_id': 'p1', 'geodata_id': 'ada'});
      expect(calls, ['open p1/ada', 'refresh ada']);
      gate.complete(RecordRefresh.updated);
    });

    test('tap: titik belum di HP diunduh dulu lalu dibuka', () async {
      var exists = false;
      final d = PushDispatcher(
        refresh: (id) async {
          calls.add('refresh $id');
          exists = true;
          return RecordRefresh.updated;
        },
        openRecord: (projectId, id) async => calls.add('open $projectId/$id'),
        openNeedsFixing: (m) async => calls.add('fixes $m'),
        recordExists: (id) async => exists,
      );
      await d.onOpened({'type': 'record_rejected', 'project_id': 'p1', 'geodata_id': 'baru'});
      expect(calls, ['refresh baru', 'open p1/baru']);
    });

    test('app dibuka dari notifikasi sebelum navigator siap: dibuka sesudahnya', () async {
      var ready = false, loggedIn = false;
      final d = PushDispatcher(
        refresh: (id) async {
          calls.add('refresh $id');
          return RecordRefresh.updated;
        },
        openRecord: (projectId, id) async => calls.add('open $projectId/$id'),
        openNeedsFixing: (m) async => calls.add('fixes $m'),
        recordExists: (id) async => true,
        canNavigate: () => ready,
        isLoggedIn: () async => loggedIn,
      );
      await d.onOpened({'type': 'record_rejected', 'project_id': 'p1', 'geodata_id': 'ada'});
      expect(calls, ['refresh ada']);

      ready = true;
      await d.flushPending();
      expect(calls, ['refresh ada'], reason: 'belum login: tetap ditunda');

      loggedIn = true;
      await d.flushPending();
      await d.flushPending();
      expect(calls.where((c) => c.startsWith('open')), ['open p1/ada']);
    });

    test('tap: titik tidak ada di HP → layar Needs fixing dengan pesan', () async {
      await dispatcher.onOpened({'type': 'record_rejected', 'project_id': 'p1', 'geodata_id': 'hilang'});
      expect(calls, ['refresh hilang', 'fixes This point is no longer available.']);
    });

    group('keputusan project group', () {
      const data = {
        'type': 'group_request_decided',
        'project_id': 'p1',
        'request_id': 'r1',
        'status': 'approved'
      };
      var ready = true;
      late PushDispatcher d;

      setUp(() {
        ready = true;
        d = PushDispatcher(
          refresh: (id) async => RecordRefresh.updated,
          openRecord: (projectId, id) async => calls.add('open $projectId/$id'),
          openNeedsFixing: (m) async => calls.add('fixes $m'),
          recordExists: (id) async => true,
          canNavigate: () => ready,
          isLoggedIn: () async => true,
          refreshGroupRequests: () async => calls.add('status'),
          openProject: (id) async => calls.add('project $id'),
        );
      });

      test('foreground: hanya menyegarkan status', () async {
        await d.onForeground(data);
        expect(calls, ['status']);
      });

      test('tap: menyegarkan status dan membuka project', () async {
        await d.onOpened(data);
        expect(calls, ['status', 'project p1']);
      });

      test('app mati: project dibuka sekali setelah layar siap', () async {
        ready = false;
        await d.onOpened(data);
        expect(calls, ['status']);
        ready = true;
        await d.flushPending();
        await d.flushPending();
        expect(calls, ['status', 'project p1']);
      });

      test('tanpa project_id: diabaikan', () async {
        await d.onOpened({'type': 'group_request_decided'});
        expect(calls, isEmpty);
        expect(PushDispatcher.recordId(data), isNull);
      });
    });

    group('notifikasi tugas', () {
      const data = {'type': 'assignment_changed', 'assignment_id': 'a1', 'project_id': 'p1'};
      var ready = true;
      late PushDispatcher d;

      setUp(() {
        ready = true;
        d = PushDispatcher(
          refresh: (id) async => RecordRefresh.updated,
          openRecord: (projectId, id) async => calls.add('open $id'),
          recordExists: (id) async => true,
          canNavigate: () => ready,
          isLoggedIn: () async => true,
          refreshAssignments: () async => calls.add('tugas'),
          openAssignment: (id) async => calls.add('buka $id'),
        );
      });

      test('foreground: hanya menyegarkan daftar tugas', () async {
        await d.onForeground(data);
        expect(calls, ['tugas']);
      });

      test('di-tap: membuka tugasnya', () async {
        await d.onOpened(data);
        expect(calls, ['buka a1']);
      });

      test('app mati: tugas dibuka sekali setelah layar siap', () async {
        ready = false;
        await d.onOpened(data);
        expect(calls, isEmpty);
        ready = true;
        await d.flushPending();
        await d.flushPending();
        expect(calls, ['buka a1']);
      });

      test('titik ditolak: titiknya dibuka dan target tugas ikut disegarkan', () async {
        await d.onOpened({'type': 'record_rejected', 'project_id': 'p1', 'geodata_id': 'g1'});
        expect(calls, ['tugas', 'open g1']);
      });

      test('tanpa id tugas: diabaikan', () async {
        await d.onOpened({'type': 'assignment_changed'});
        expect(calls, isEmpty);
      });
    });

    test('payload notifikasi lokal dibaca kembali', () {
      final data = {'type': 'record_rejected', 'geodata_id': 'g1'};
      expect(PushDispatcher.decodePayload(PushDispatcher.encodePayload(data)), data);
      expect(PushDispatcher.decodePayload('{type: lama}'), isNull);
      expect(PushDispatcher.decodePayload(null), isNull);
    });

    test('tanpa navigator tidak error', () async {
      await PushDispatcher(
              refresh: (_) async => RecordRefresh.offline, recordExists: (_) async => false)
          .onOpened({'type': 'record_rejected', 'geodata_id': 'x'});
    });
  });
}
