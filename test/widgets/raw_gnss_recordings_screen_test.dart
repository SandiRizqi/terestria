import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/location/gnss_status_screen.dart';
import 'package:geoform_app/screens/location/raw_gnss_recordings_screen.dart';
import 'package:geoform_app/services/gps/gnss_status_model.dart';
import 'package:geoform_app/services/gps/raw_gnss_recordings.dart';
import 'package:geoform_app/services/gps/raw_gnss_reprocessor.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';
import 'package:geoform_app/widgets/gnss/reprocess_dialog.dart';

class _FakeReprocessor extends RawGnssReprocessor {
  _FakeReprocessor() : super(loadRecords: (_, __) async => const []);
  Completer<ReprocessResult> job = Completer();
  @override
  Future<double> progress() async => 0.4;
  @override
  Future<void> cancel() async {}
  @override
  Future<ReprocessResult> run(RawGnssSession session,
          {String? basePath, int averageSeconds = 30}) =>
      job.future;
}

class _CountingReprocessor extends _FakeReprocessor {
  int runs = 0;
  @override
  Future<ReprocessResult> run(RawGnssSession session,
      {String? basePath, int averageSeconds = 30}) {
    runs++;
    return super.run(session);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(RawGnssService.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory docs;
  late RawGnssRecordings rec;
  late List<String> calls;
  Map<String, Object?> status = {'recording': false};

  setUp(() {
    docs = Directory.systemTemp.createTempSync('rawgnss_ui');
    calls = [];
    status = {'recording': false};
    messenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c.method);
      if (c.method == 'recordingStatus') return status;
      if (c.method == 'startRecording') {
        status = {'recording': true, 'sessionId': 'S1', 'epochs': 3};
        return status;
      }
      return null;
    });
    rec = RawGnssRecordings(
        documentsDir: () async => docs,
        service: RawGnssService(isAndroid: true),
        now: () => DateTime(2026, 12, 8));
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    docs.deleteSync(recursive: true);
  });

  void use360(WidgetTester t) {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  /// Selang-seling pump & IO nyata sampai [done] (maks ~3 s).
  Future<void> settleIo(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 60 && !done(); i++) {
      await t.pump(const Duration(milliseconds: 50));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    await t.pumpAndSettle();
  }

  void seed(String id, DateTime started, {int epochs = 600}) {
    final dir = Directory('${docs.path}/rawgnss')..createSync(recursive: true);
    File('${dir.path}/$id.obs').writeAsStringSync('x' * 2048);
    File('${dir.path}/$id.json').writeAsStringSync(jsonEncode({
      'id': id,
      'startedAt': started.toIso8601String(),
      'endedAt': started.add(const Duration(minutes: 10)).toIso8601String(),
      'epochs': epochs,
      'systems': ['GPS', 'GAL'],
    }));
  }

  testWidgets('daftar sesi: info, share, hapus dengan konfirmasi', (t) async {
    use360(t);
    seed('S20261208_100000', DateTime(2026, 12, 8, 10));
    RawGnssSession? shared;
    await t.runAsync(() async {
      await t.pumpWidget(MaterialApp(
          home: RawGnssRecordingsScreen(
              recordings: rec, onShare: (s) async => shared = s)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    expect(find.text('S20261208_100000'), findsOneWidget);
    expect(find.textContaining('10m 00s'), findsOneWidget);
    expect(find.textContaining('600 epochs'), findsOneWidget);
    expect(find.textContaining('GPS, GAL'), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.tap(find.byTooltip('Share'));
    expect(shared?.id, 'S20261208_100000');

    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settleIo(t, () => find.textContaining('No recordings yet').evaluate().isNotEmpty);
    expect(find.textContaining('No recordings yet'), findsOneWidget);
  });

  testWidgets('olah ulang saat Phone RTK dipakai tracking: boleh dibatalkan',
      (t) async {
    use360(t);
    final fake = _CountingReprocessor();
    var allow = false;
    await t.pumpWidget(MaterialApp(
        home: ReprocessDialog(
      session: RawGnssSession(
          id: 'S1',
          obsPath: 'S1.obs',
          sizeBytes: 1,
          startedAt: DateTime(2026, 12, 8),
          basePath: 'S1.rtcm3'),
      reprocessor: fake,
      averageSeconds: 30,
      pickBase: () async => null,
      onShare: (_) async {},
      mayInterrupt: (_) async => allow,
    )));
    await t.tap(find.text('Use recorded corrections'));
    await t.pump();
    expect(fake.runs, 0);
    allow = true;
    await t.tap(find.text('Use recorded corrections'));
    await t.pump();
    expect(fake.runs, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('olah ulang: pilih sumber koreksi, alasan gagal, lalu hasil', (t) async {
    use360(t);
    seed('S20261208_100000', DateTime(2026, 12, 8, 10));
    File('${docs.path}/rawgnss/S20261208_100000.rtcm3').writeAsStringSync('b');
    final fake = _FakeReprocessor();
    await t.runAsync(() async {
      await t.pumpWidget(MaterialApp(
          home: RawGnssRecordingsScreen(recordings: rec, reprocessor: fake)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    expect(find.textContaining('Corrections recorded'), findsOneWidget);
    await t.tap(find.byTooltip('Process again'));
    await t.pumpAndSettle();
    expect(find.textContaining('records are not changed'), findsOneWidget);

    await t.tap(find.text('Use recorded corrections'));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    fake.job.completeError(const RawGnssException('REPROCESS', 'The base file could not be read'));
    await t.pumpAndSettle();
    expect(find.text('The base file could not be read'), findsOneWidget);

    fake.job = Completer();
    await t.tap(find.text('Use recorded corrections'));
    await t.pump();
    fake.job.complete(const ReprocessResult(
        epochs: 200, fix: 10, float: 150, dgps: 0, points: [], files: ['a.csv']));
    await t.pumpAndSettle();
    expect(find.text('160 positions from 200 epochs'), findsOneWidget);
    expect(find.textContaining('Fix 5% · Float 75%'), findsOneWidget);
    expect(find.text('Share result'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('bersihkan > 30 hari hanya menghapus sesi lama', (t) async {
    use360(t);
    seed('OLD', DateTime(2026, 10, 1));
    seed('NEW', DateTime(2026, 12, 7));
    await t.runAsync(() async {
      await t.pumpWidget(MaterialApp(home: RawGnssRecordingsScreen(recordings: rec)));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    await t.tap(find.byTooltip('Delete recordings older than 30 days'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settleIo(t, () => find.text('OLD').evaluate().isEmpty);
    expect(find.text('OLD'), findsNothing);
    expect(find.text('NEW'), findsOneWidget);
  });

  testWidgets('GNSS Status: tombol rekam memulai & menampilkan banner', (t) async {
    use360(t);
    await t.runAsync(() async {
      await t.pumpWidget(MaterialApp(
          home: GnssStatusScreen(
              snapshots: const Stream<GnssSnapshot>.empty(),
              onCheck: () async => throw const RawGnssException('X', 'x'),
              recordings: rec)));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.byTooltip('Record raw GNSS (RINEX)'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    expect(calls, contains('startRecording'));
    expect(find.textContaining('Recording S1 · 3 epochs'), findsOneWidget);
    expect(find.byTooltip('Stop recording'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox()); // hentikan timer poll
  });
}
