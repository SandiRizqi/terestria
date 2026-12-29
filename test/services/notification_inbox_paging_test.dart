import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/notification_model.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/notification_event_service.dart';
import 'package:geoform_app/services/notification_sync_service.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

// tasks/spec-locimap-131.md `inbox-cursor`: inbox memakai cursor server (`after`), mengikuti halaman, dan tidak
// memakai jam HP sebagai cursor.

Map<String, dynamic> _item(int id) => {
      'id': id,
      'model_name': 'record_verified',
      'object_id': '$id',
      'title': 'Point verified',
      'message': 'm$id',
      'created_at': '2026-11-18T10:00:00Z',
      'is_read': false,
      'company_name': 'Kebun A',
    };

http.Response _page(List<int> ids, String next, bool more) => http.Response(
    jsonEncode({
      'count': ids.length,
      'next': null,
      'previous': null,
      'results': [for (final id in ids) _item(id)],
      'next_cursor': next,
      'has_more': more,
    }),
    200);

class _Api implements ApiService {
  final List<http.Response> responses;
  final List<String> paths = [];
  _Api(this.responses);

  @override
  Future<http.Response> get(String endpoint,
      {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) async {
    paths.add(endpoint);
    if (responses.isEmpty) return http.Response('', 503);
    return responses.removeAt(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SlowApi implements ApiService {
  final Future<http.Response> reply;
  _SlowApi(this.reply);

  @override
  Future<http.Response> get(String endpoint,
          {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) =>
      reply;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Db implements DatabaseService {
  final Map<String, NotificationModel> rows = {};

  @override
  Future<void> saveNotification(NotificationModel notification) async =>
      rows[notification.id] = notification;

  @override
  Future<List<NotificationModel>> loadNotifications() async => rows.values.toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, String> _query(String path) => Uri.parse('http://x$path').queryParameters;

void main() {
  late _Db db;
  setUp(() => db = _Db());

  NotificationSyncService service(ApiService api) =>
      NotificationSyncService(api: api, db: db, events: NotificationEventService());

  test('follows pages until has_more is false and keeps the server cursor', () async {
    SharedPreferences.setMockInitialValues({'notif_cursor': 'v1.1.1'});
    final api = _Api([
      _page([1, 2], 'v1.2.2', true),
      _page([3], 'v1.3.0', false),
    ]);

    final fresh = await service(api).refresh();

    expect(fresh.map((n) => n.data!['server_id']), ['1', '2', '3']);
    expect(_query(api.paths[0])['after'], 'v1.1.1');
    expect(_query(api.paths[1])['after'], 'v1.2.2');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('notif_cursor'), 'v1.3.0');
  });

  test('repeated items from the overlap window are not counted again', () async {
    SharedPreferences.setMockInitialValues({'notif_cursor': 'v1.1.1'});
    await service(_Api([_page([5, 6], 'v1.6.0', false)])).refresh();

    final fresh = await service(_Api([_page([6, 7], 'v1.7.0', false)])).refresh();

    expect(fresh.map((n) => n.data!['server_id']), ['7']);
    expect(db.rows.length, 3);
  });

  test('a notification deleted on the phone does not come back from the overlap window', () async {
    SharedPreferences.setMockInitialValues({'notif_cursor': 'v1.1.1'});
    await service(_Api([_page([5], 'v1.1.1', false)])).refresh();
    db.rows.clear();

    expect(await service(_Api([_page([5], 'v1.5.5', false)])).refresh(), isEmpty);
    expect(db.rows, isEmpty);
  });

  test('a failed page keeps the cursor of the last saved page', () async {
    SharedPreferences.setMockInitialValues({'notif_cursor': 'v1.1.1'});
    final api = _Api([_page([1], 'v1.2.2', true), http.Response('boom', 500)]);

    final fresh = await service(api).refresh();

    expect(fresh, hasLength(1));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('notif_cursor'), 'v1.2.2');
  });

  test('the first run starts from the old device-time marker, minus a margin', () async {
    SharedPreferences.setMockInitialValues({
      'notif_last_sync': '2026-11-18T10:00:00.000Z',
      'notif_map_backfill_v1': true,
    });
    final api = _Api([_page([], 'v1.9.0', false)]);

    await service(api).refresh();

    final q = _query(api.paths.single);
    expect(q['after'], '');
    // Jam HP bisa lebih cepat dari server: mulai 10 menit lebih awal.
    expect(DateTime.parse(q['since']!), DateTime.utc(2026, 11, 18, 9, 50));
  });

  test('an old server without cursors keeps the device-time marker moving', () async {
    SharedPreferences.setMockInitialValues({
      'notif_last_sync': '2026-11-18T10:00:00.000Z',
      'notif_map_backfill_v1': true,
    });
    final api = _Api([
      http.Response(jsonEncode({'count': 1, 'next': 'x', 'previous': null, 'results': [_item(1)]}), 200),
    ]);

    expect(await service(api).refresh(), hasLength(1));

    expect(api.paths, hasLength(1));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('notif_cursor'), isNull);
    expect(DateTime.parse(prefs.getString('notif_last_sync')!).isAfter(DateTime.utc(2026, 12)), isTrue);
  });

  test('an invalid cursor is dropped so the next run starts again', () async {
    SharedPreferences.setMockInitialValues({'notif_cursor': 'broken'});
    final api = _Api([
      http.Response(jsonEncode({'error_code': 'invalid_cursor', 'message': 'x'}), 400),
    ]);

    await service(api).refresh();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('notif_cursor'), isNull);
  });

  test('a refresh still running at logout writes nothing for the next user', () async {
    SharedPreferences.setMockInitialValues({'notif_cursor': 'v1.1.1'});
    final reply = Completer<http.Response>();
    final old = service(_SlowApi(reply.future)).refresh();
    await pumpEventQueue();

    NotificationSyncService.resetForLogout();
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    // User berikutnya tidak ikut menunggu permintaan user sebelumnya.
    final next = await service(_Api([_page([9], 'v1.9.9', false)])).refresh();
    reply.complete(_page([5], 'v1.50.50', false));

    expect(await old, isEmpty);
    expect(next.map((n) => n.data!['server_id']), ['9']);
    expect(db.rows.values.map((n) => n.data!['server_id']), ['9']);
    expect(prefs.getString('notif_cursor'), 'v1.9.9');
    expect(prefs.getStringList('notif_received_ids'), ['9']);
  });

  test('two refreshes at once share one request', () async {
    SharedPreferences.setMockInitialValues({'notif_cursor': 'v1.1.1'});
    final api = _Api([_page([1], 'v1.2.0', false)]);
    final s = service(api);

    final results = await Future.wait([s.refresh(), s.refresh()]);

    expect(api.paths, hasLength(1));
    expect(results[0], same(results[1]));
  });
}
