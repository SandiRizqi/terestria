import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/gps/daily_orbits.dart';
import 'package:geoform_app/services/gps/raw_gnss_recordings.dart';
import 'package:geoform_app/services/gps/raw_gnss_reprocessor.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';

import '../../support/sqlite_db.dart';

class _Orbits extends DailyOrbits {
  DateTime? asked;
  @override
  Future<List<String>> files({DateTime? at}) async {
    asked = at;
    return ['/cache/day.rnx'];
  }
}

const _header = 'time_utc,latitude,longitude,ellipsoid_height_m,quality,'
    'sd_north_m,sd_east_m,sd_up_m,satellites,correction_age_s,baseline_m';

GeoData _record(String id, List<GeoPoint> points, DateTime at) => GeoData(
    id: id,
    projectId: 'p1',
    formData: const {},
    points: points,
    createdAt: at,
    updatedAt: at);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(RawGnssService.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final t0 = DateTime.utc(2026, 12, 11, 3, 40);

  late Directory dir;
  late List<MethodCall> calls;
  late List<GeoData> records;
  late _Orbits orbits;
  late String? baseSeen;
  late List<String> order;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('reproc');
    calls = [];
    records = [];
    baseSeen = null;
    order = [];
    orbits = _Orbits();
    messenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      if (c.method != 'reprocess') return null;
      order.add('engine');
      final a = c.arguments as Map;
      baseSeen = File('${a['base']}').readAsStringSync();
      if (baseSeen == 'rusak') {
        throw PlatformException(
            code: 'REPROCESS', message: 'The base file could not be read');
      }
      File('${a['out']}').writeAsStringSync([
        _header,
        for (var s = 0; s < 60; s++)
          '${t0.add(Duration(seconds: s)).toIso8601String()},-6.200009,106.8,'
              '41.5,float,0.6,0.8,1.5,14,0.0,11000.0',
      ].join('\n'));
      return {'epochs': 80, 'fix': 0, 'float': 60, 'dgps': 0};
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    dir.deleteSync(recursive: true);
  });

  RawGnssSession session({bool withBase = true}) {
    final obs = File('${dir.path}/S1.obs')..writeAsStringSync('obs');
    final base = File('${dir.path}/S1.rtcm3');
    if (withBase) base.writeAsStringSync('rtcm');
    return RawGnssSession(
        id: 'S1',
        startedAt: t0,
        obsPath: obs.path,
        sizeBytes: 3,
        basePath: withBase ? base.path : null);
  }

  RawGnssReprocessor make() => RawGnssReprocessor(
        service: RawGnssService(isAndroid: true),
        orbits: orbits,
        loadRecords: (_, __) async => records,
        whileStopped: <T>(action) async {
          order.add('stop');
          final r = await action();
          order.add('resume');
          return r;
        },
      );

  GeoPoint averaged(DateTime at) => GeoPoint(
      latitude: -6.2,
      longitude: 106.8,
      timestamp: at,
      fixQuality: 'float',
      samples: 28);

  test('mesin real-time berhenti selama diolah; orbit hari rekaman dipakai',
      () async {
    final r = await make().run(session());
    expect(order, ['stop', 'engine', 'resume']);
    expect(baseSeen, 'rtcm');
    expect(orbits.asked, t0);
    expect(calls.single.arguments['orbits'], ['/cache/day.rnx']);
    expect((r.epochs, r.positions, r.float), (80, 60, 60));
    expect(r.files.single, endsWith('S1_positions.csv'));
  });

  test('titik dalam rekaman dihitung lagi; record asli tidak disentuh',
      () async {
    final inside = averaged(t0.add(const Duration(seconds: 40)));
    records = [
      _record('rec-1', [inside], t0),
      _record('rec-2', [
        GeoPoint(latitude: -6.2, longitude: 106.8, timestamp: t0) // GPS biasa
      ], t0),
      _record('rec-3', [averaged(t0.add(const Duration(hours: 2)))], t0),
    ];
    final r = await make().run(session());
    final p = r.points.single;
    expect(p.record.id, 'rec-1');
    expect(p.shift, closeTo(1.0, 0.05));
    expect(p.after.samples, 32); // 30 s sebelum s.d. 1 s sesudah
    expect(inside.latitude, -6.2);
    final csv = File(r.files.last).readAsLinesSync();
    expect(csv, hasLength(2));
    expect(csv.first.split(','), hasLength(csv.last.split(',').length));
    expect(csv.last, startsWith('rec-1,1,2026-12-11T03:40:40.000Z,-6.2,106.8,'));
  });

  test('base pilihan user, juga yang dikompres', () async {
    final gz = File('${dir.path}/CJKT.26o.gz')
      ..writeAsBytesSync(gzip.encode(utf8.encode('rinex')));
    await make().run(session(withBase: false), basePath: gz.path);
    expect(baseSeen, 'rinex');
    expect(gz.existsSync(), isTrue);
    expect(File('${calls.single.arguments['base']}').parent.existsSync(), isFalse,
        reason: 'folder sementara ikut dihapus');

    final broken = File('${dir.path}/rusak.gz')..writeAsStringSync('bukan gzip');
    Set<String> temps() => {
          for (final d in Directory.systemTemp.listSync())
            if (d.path.contains('rtkbase')) d.path
        };
    final before = temps();
    await expectLater(make().run(session(withBase: false), basePath: broken.path),
        throwsA(isA<RawGnssException>()));
    expect(temps(), before);
  });

  test('tanpa koreksi / base rusak: alasan sampai ke user', () async {
    await expectLater(
        make().run(session(withBase: false)),
        throwsA(isA<RawGnssException>()
            .having((e) => e.message, 'message', contains('Choose a base file'))));
    final bad = File('${dir.path}/x.obs')..writeAsStringSync('rusak');
    await expectLater(
        make().run(session(), basePath: bad.path),
        throwsA(isA<RawGnssException>()
            .having((e) => e.message, 'message', contains('could not be read'))));
  });

  test('menghapus rekaman juga menghapus hasilnya', () async {
    final rec = RawGnssRecordings(
        documentsDir: () async => dir, service: RawGnssService(isAndroid: true));
    final d = Directory('${dir.path}/rawgnss')..createSync();
    final files = [
      for (final s in ['.obs', '_positions.csv', '_points.csv'])
        File('${d.path}/S1$s')..writeAsStringSync('x')
    ];
    await rec.delete('S1');
    expect(files.where((f) => f.existsSync()), isEmpty);
  });

  test('record dicari menurut waktu dibuat dan diubah', () async {
    await useTestSqlite();
    final db = DatabaseService();
    await db.saveGeoData(
        _record('sebelum', const [], t0.subtract(const Duration(hours: 1))));
    await db.saveGeoData(
        _record('saat', const [], t0.add(const Duration(minutes: 5))));
    await db.saveGeoData(
        _record('lama-sesudah', const [], t0.add(const Duration(days: 3))));
    final got = await db.loadGeoDataBetween(
        t0, t0.add(const Duration(minutes: 10)));
    expect(got.map((g) => g.id), ['saat']);
  });
}
