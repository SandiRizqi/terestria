import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/raw_gnss_recordings.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(RawGnssService.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory docs;
  late List<MethodCall> calls;
  late DateTime now;
  late RawGnssRecordings rec;
  Map<String, Object?> statusReply = {'recording': false, 'epochs': 0};

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('rawgnss_test');
    calls = [];
    now = DateTime(2026, 12, 8, 10, 45, 1);
    statusReply = {'recording': false, 'epochs': 0};
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'startRecording':
          return {
            'recording': true,
            'sessionId': (call.arguments as Map)['sessionId'],
            'epochs': 0,
            'startedAt': now.millisecondsSinceEpoch,
          };
        case 'recordingStatus':
          return statusReply;
        case 'stopRecording':
          final obs = File('${docs.path}/rawgnss/S20261208_104501.obs')
            ..writeAsStringSync('HEADER\nBODY\n');
          return {
            'sessionId': 'S20261208_104501',
            'obsPath': obs.path,
            'epochs': 600,
            'systems': ['GPS', 'GAL'],
            'deviceModel': 'Google Pixel 8',
          };
        case 'finalizeOrphans':
          return null;
      }
      return null;
    });
    rec = RawGnssRecordings(
      documentsDir: () async => docs,
      service: RawGnssService(isAndroid: true),
      now: () => now,
    );
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await docs.delete(recursive: true);
  });

  test('sessionIdFor aman untuk nama file', () {
    expect(RawGnssRecordings.sessionIdFor(DateTime(2026, 1, 2, 3, 4, 5)),
        'S20260102_030405');
  });

  test('start membuat folder & mengirim dir + sessionId ke native', () async {
    final st = await rec.start();
    expect(st.recording, isTrue);
    final args = calls.single.arguments as Map;
    expect(args['sessionId'], 'S20261208_104501');
    expect(args['dir'], '${docs.path}/rawgnss');
    expect(Directory('${docs.path}/rawgnss').existsSync(), isTrue);
  });

  test('stop menulis sidecar json; list membacanya', () async {
    await rec.start();
    statusReply = {
      'recording': true,
      'sessionId': 'S20261208_104501',
      'epochs': 600,
      'startedAt': now.millisecondsSinceEpoch,
    };
    now = now.add(const Duration(minutes: 10));
    final s = await rec.stop();
    expect(s!.epochs, 600);
    expect(s.duration, const Duration(minutes: 10));
    final side = File('${docs.path}/rawgnss/S20261208_104501.json');
    expect(jsonDecode(side.readAsStringSync())['systems'], ['GPS', 'GAL']);

    final all = await rec.list();
    expect(all.single.id, 'S20261208_104501');
    expect(all.single.deviceModel, 'Google Pixel 8');
    expect(all.single.sizeBytes, 12);
    expect(calls.any((c) => c.method == 'finalizeOrphans'), isTrue);
  });

  test('obs tanpa sidecar tetap tampil; urut terbaru dulu', () async {
    final dir = Directory('${docs.path}/rawgnss')..createSync();
    File('${dir.path}/A.obs')
      ..writeAsStringSync('x')
      ..setLastModifiedSync(DateTime(2026, 1, 1));
    File('${dir.path}/B.obs')
      ..writeAsStringSync('yy')
      ..setLastModifiedSync(DateTime(2026, 6, 1));
    File('${dir.path}/C.obs.part').writeAsStringSync('z'); // belum selesai
    final all = await rec.list();
    expect(all.map((s) => s.id), ['B', 'A']);
    expect(all.first.epochs, isNull);
  });

  test('delete menghapus obs + json; deleteOlderThan memakai startedAt',
      () async {
    final dir = Directory('${docs.path}/rawgnss')..createSync();
    for (final (id, started) in [
      ('OLD', DateTime(2026, 10, 1)),
      ('NEW', DateTime(2026, 12, 1)),
    ]) {
      File('${dir.path}/$id.obs').writeAsStringSync('x');
      File('${dir.path}/$id.json').writeAsStringSync(jsonEncode(
          {'id': id, 'startedAt': started.toIso8601String()}));
    }
    expect(await rec.deleteOlderThan(const Duration(days: 30)), 1);
    expect(File('${dir.path}/OLD.obs').existsSync(), isFalse);
    expect(File('${dir.path}/OLD.json').existsSync(), isFalse);
    expect((await rec.list()).map((s) => s.id), ['NEW']);
  });

  test('koreksi ikut sesi: ukuran, berkas yang dibagikan, dan hapus', () async {
    final dir = Directory('${docs.path}/rawgnss')..createSync();
    File('${dir.path}/S20261208_104501.obs').writeAsStringSync('12345');
    final base = File('${dir.path}/S20261208_104501.rtcm3')
      ..writeAsStringSync('678');
    final s = (await rec.list()).single;
    expect(s.sizeBytes, 8);
    expect(s.paths, hasLength(2));
    expect(s.paths.last, endsWith('S20261208_104501.rtcm3'));
    expect(s.startedAt, DateTime(2026, 12, 8, 10, 45, 1),
        reason: 'tanpa sidecar: waktu mulai dari nama sesi');
    await rec.delete(s.id);
    expect(base.existsSync(), isFalse);
  });

  test('list kosong bila folder belum ada', () async {
    expect(await rec.list(), isEmpty);
  });
}
