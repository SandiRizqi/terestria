import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/location/gnss_status_screen.dart';
import 'package:geoform_app/screens/location/raw_gnss_recordings_screen.dart';
import 'package:geoform_app/services/gps/gnss_status_model.dart';
import 'package:geoform_app/services/gps/raw_gnss_recordings.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';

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
