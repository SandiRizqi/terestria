import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:geoform_app/models/record_history.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/record_history_service.dart';
import 'package:geoform_app/widgets/sync/record_history_section.dart';

import '../support/geo_fixtures.dart';

/// tasks/spec-sync-record-history.md (T17): bagian History di detail titik.
class _Api implements ApiService {
  Object? reply;
  String? endpoint;

  @override
  Future<http.Response> get(String endpoint,
      {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) async {
    this.endpoint = endpoint;
    if (reply is Exception) throw reply!;
    return reply as http.Response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _row(String action, {String source = 'web', String? name, Map? changes, String? note}) => {
      'at': '2026-12-14T03:00:00Z',
      'action': action,
      'source': source,
      'actor': name == null ? null : {'username': 'u', 'name': name},
      'statusBefore': 'unverified',
      'statusAfter': 'rejected',
      'note': note,
      'changes': changes ?? {},
    };

void main() {
  group('model', () {
    test('kalimat per kejadian', () {
      expect(RecordHistoryEntry.fromJson(_row('rejected', name: 'Budi')).sentence,
          'Rejected by Budi on the web');
      expect(RecordHistoryEntry.fromJson(_row('created', source: 'app', name: 'Ani')).sentence,
          'Collected by Ani in the app');
      expect(RecordHistoryEntry.fromJson(_row('resubmitted', source: 'app')).sentence,
          'Sent again after fixing in the app');
      expect(RecordHistoryEntry.fromJson(_row('deleted', source: 'system')).sentence,
          'Deleted automatically');
    });

    test('ringkasan perubahan', () {
      final e = RecordHistoryEntry.fromJson(_row('updated', changes: {
        'fields': {'Blok': ['A1', 'A2'], 'Kosong': [null, 'x']},
        'points_moved': true,
        'photos': {'added': 2, 'removed': 0},
        'style_changed': true,
      }));
      expect(e.changeLines, [
        'Blok: A1 → A2',
        'Kosong: (empty) → x',
        'Location moved',
        '2 photos added',
        'Style changed',
      ]);
    });
  });

  group('service', () {
    test('200: daftar riwayat', () async {
      final api = _Api()
        ..reply = http.Response(jsonEncode({'success': true, 'history': [_row('rejected')]}), 200);
      final r = await RecordHistoryService(api: api).fetch('g1');
      expect(api.endpoint, '/mobile/geodata/g1/history/');
      expect(r.state, HistoryState.loaded);
      expect(r.entries.single.action, 'rejected');
    });

    test('404 (server lama): disembunyikan', () async {
      final r = await RecordHistoryService(api: _Api()..reply = http.Response('', 404)).fetch('g1');
      expect(r.state, HistoryState.unsupported);
    });

    test('tanpa jaringan: offline', () async {
      final r = await RecordHistoryService(api: _Api()..reply = const SocketException('x'))
          .fetch('g1');
      expect(r.state, HistoryState.offline);
    });
  });

  group('widget', () {
    Future<void> pump(WidgetTester t, Widget w) =>
        t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));

    testWidgets('titik yang belum pernah terkirim: tidak tampil', (t) async {
      var called = false;
      await pump(
          t,
          RecordHistorySection(
              record: testRecord('g1'),
              load: (_) async {
                called = true;
                return const RecordHistoryResult(HistoryState.loaded);
              }));
      await t.pumpAndSettle();
      expect(find.text('History'), findsNothing);
      expect(called, isFalse);
    });

    testWidgets('offline: pesan', (t) async {
      await pump(
          t,
          RecordHistorySection(
              record: testRecord('g1', isSynced: true),
              load: (_) async => const RecordHistoryResult(HistoryState.offline)));
      await t.pumpAndSettle();
      expect(find.text('Connect to the internet to see the history.'), findsOneWidget);
    });

    testWidgets('server lama: tidak tampil', (t) async {
      await pump(
          t,
          RecordHistorySection(
              record: testRecord('g1', isSynced: true),
              load: (_) async => const RecordHistoryResult(HistoryState.unsupported)));
      await t.pumpAndSettle();
      expect(find.text('History'), findsNothing);
    });

    testWidgets('baris riwayat dengan catatan', (t) async {
      await pump(
          t,
          RecordHistorySection(
              record: testRecord('g1', isSynced: true),
              load: (_) async => RecordHistoryResult(HistoryState.loaded, [
                    RecordHistoryEntry.fromJson(_row('rejected', name: 'Budi', note: 'Foto buram')),
                  ])));
      await t.pumpAndSettle();
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Rejected by Budi on the web'), findsOneWidget);
      expect(find.textContaining('Foto buram'), findsOneWidget);
    });
  });
}
