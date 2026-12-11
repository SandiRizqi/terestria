import 'dart:async';

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/services/gps/ntrip_caster.dart';
import 'package:geoform_app/services/gps/daily_orbits.dart';
import 'package:geoform_app/services/gps/phone_agreement.dart';
import 'package:geoform_app/services/gps/phone_rtk_controller.dart';
import 'package:geoform_app/services/gps/raw_gnss_recordings.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';
import 'package:geoform_app/services/gps/rtk_solution.dart';
import 'package:geoform_app/services/location_service_v2.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemorySecrets implements SecretStore {
  final map = <String, String>{};
  @override
  Future<void> delete(String name) async => map.remove(name);
  @override
  Future<String?> read(String name) async => map[name];
  @override
  Future<void> write(String name, String value) async => map[name] = value;
  @override
  Future<void> deleteAll(String prefix, {String? except}) async =>
      map.removeWhere((k, _) => k.startsWith(prefix) && k != except);
}

RtkSolution sol(int q, {double lat = -6.2, double lon = 106.8, double sd = 0.01}) =>
    RtkSolution(
        time: DateTime(2026, 12, 8),
        q: q,
        lat: lat,
        lon: lon,
        h: 50,
        sdn: sd,
        sde: sd,
        ns: 18);

GeoPoint pt(double lat, double lon, String q, {double acc = 0.02, bool rec = true}) =>
    GeoPoint(
        latitude: lat,
        longitude: lon,
        altitude: 10,
        accuracy: acc,
        timestamp: DateTime(2026),
        fixQuality: q,
        satelliteCount: 15,
        recordable: rec);

/// Caster yang sourcetable-nya tidak terjangkau (sinyal buruk).
class _OfflineStore extends NtripCasterStore {
  _OfflineStore(NtripCasterStore s) : super(secrets: s.secrets);
  @override
  Future<CachedSourcetable> refreshSourcetable(NtripCasterProfile p,
          {Duration timeout = const Duration(seconds: 15), DateTime? now, String? typedPassword}) async =>
      throw const NtripException('network', 'offline');
}

/// Sudah masuk, mountpoint terkunci (tidak perlu jaringan).
class _AccountStore extends NtripCasterStore {
  _AccountStore() : super(secrets: MemorySecrets());
  @override
  Future<NtripCasterProfile> loadProfile() async =>
      const NtripCasterProfile(user: 'u', lockedMountpoint: 'CJKT');
  @override
  Future<String?> password(NtripCasterProfile p) async => 'p';
}

/// Sourcetable baru datang setelah [gate] dibuka (jaringan lambat).
class _SlowStore extends NtripCasterStore {
  _SlowStore() : super(secrets: MemorySecrets());
  final gate = Completer<void>();
  @override
  Future<CachedSourcetable> refreshSourcetable(NtripCasterProfile p,
      {Duration timeout = const Duration(seconds: 15), DateTime? now, String? typedPassword}) async {
    await gate.future;
    return CachedSourcetable(p.host, p.port, DateTime.now(),
        const [NtripCasterProfile.inacorsNearest]);
  }
}

class _FakeOrbits extends DailyOrbits {
  @override
  Future<List<String>> files({DateTime? at}) async => ['/cache/2026345.rnx'];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('geoPointFromRtk', () {
    test('8 desimal, kualitas dan recordable sesuai syarat', () {
      final p = geoPointFromRtk(
          sol(1, lat: -6.123456789123, lon: 106.987654321987), FixQuality.fix);
      expect(p.latitude, -6.12345679);
      expect(p.longitude, 106.98765432);
      expect(p.fixQuality, 'fix');
      expect(p.recordable, isTrue);
      expect(p.altitude, 50);
      expect(p.accuracy, closeTo(0.01414, 1e-4));
    });

    test('corrected: DGPS/Float hanya bila akurasinya di bawah batas', () {
      GeoPoint p(int q, double sd) =>
          geoPointFromRtk(sol(q, sd: sd), FixQuality.corrected);
      expect(p(2, 0.5).recordable, isTrue);
      expect(p(4, 1.0).recordable, isTrue);
      expect(p(2, 3.0).recordable, isFalse, reason: 'baru mulai konvergen');
      expect(p(4, 3.0).recordable, isFalse);
    });

    test('float saat syarat fix → tetap dikirim tapi tidak recordable', () {
      final p = geoPointFromRtk(sol(2), FixQuality.fix);
      expect(p.fixQuality, 'float');
      expect(p.recordable, isFalse);
    });
  });

  group('correctionProblem', () {
    RtkSolution n(String state, String msg, {int bytes = 0}) => RtkSolution(
        time: DateTime(2026), q: 0, lat: 0, lon: 0, h: 0,
        ntrip: NtripStatus(state, bytes, msg));
    test('akun ditolak, mountpoint salah, timeout, tanpa ephemeris', () {
      expect(correctionProblem(n('waiting', 'HTTP/1.0 401 Unauthorized')),
          contains('rejected'));
      expect(correctionProblem(n('waiting', 'no mountp. reconnect...'), mountpoint: 'A'),
          contains('A does not exist'));
      expect(correctionProblem(n('waiting', 'timeout'), mountpoint: 'A'),
          contains('A sends no corrections'));
      // Ephemeris baru datang belasan kB / puluhan detik setelah tersambung.
      final s = n('streaming', '', bytes: 13096);
      expect(correctionProblem(s), isNull);
      expect(correctionProblem(s, streamingFor: const Duration(seconds: 60)), isNull);
      expect(correctionProblem(s, streamingFor: const Duration(seconds: 91)),
          contains('ephemeris'));
      expect(correctionProblem(n('off', '')), isNull);
    });
  });

  group('averageRtkPoints', () {
    GeoPoint at(double east, double north, {String q = 'float', double up = 10, double acc = 1}) =>
        GeoPoint(
            latitude: -6.2 + north / 111320,
            longitude: 106.8 + east / (111320 * math.cos(6.2 * math.pi / 180)),
            altitude: up,
            accuracy: acc,
            timestamp: DateTime(2026),
            fixQuality: q,
            satelliteCount: 15);
    double off(GeoPoint p) => math.sqrt(
        math.pow((p.latitude + 6.2) * 111320, 2) +
            math.pow((p.longitude - 106.8) * 111320 * math.cos(6.2 * math.pi / 180), 2));

    test('epoch yang meleset dibuang, sebaran dan jumlah sampel dicatat', () {
      final a = averageRtkPoints([
        for (var i = 0; i < 27; i++) at((i % 3 - 1) * 0.5, (i % 5 - 2) * 0.2),
        for (var i = 0; i < 3; i++) at(25, -10),
      ])!;
      expect(off(a), lessThan(0.1));
      expect(a.samples, 27);
      expect(a.sdEast, closeTo(0.41, 0.05));
      expect(a.sdNorth, closeTo(0.28, 0.05));
      expect(a.sdUp, 0);
      expect(a.accuracy, lessThan(1.3));
    });

    test('tinggi yang meleset juga dibuang', () {
      final a = averageRtkPoints([
        for (var i = 0; i < 20; i++) at(0, 0, up: 10 + (i % 3) * 0.3),
        at(0, 0, up: 60),
      ])!;
      expect(a.samples, 20);
      expect(a.altitude, closeTo(10.3, 0.1));
    });

    test('kurang dari 10 epoch: tidak ada yang dibuang', () {
      final a = averageRtkPoints([at(0, 0), at(0, 0), at(0, 0), at(9, 0)])!;
      expect(a.samples, 4);
    });

    test('kualitas terbaik saja, bila cukup banyak', () {
      final a = averageRtkPoints([
        for (var i = 0; i < 15; i++) at(0, 0, q: 'fix'),
        for (var i = 0; i < 15; i++) at(2, 0, q: 'float'),
      ])!;
      expect(a.fixQuality, 'fix');
      expect(a.samples, 15);
      expect(off(a), lessThan(0.01));
      // Satu Fix di antara Float bisa Fix palsu: tidak menentukan titik.
      final b = averageRtkPoints([
        at(5, 0, q: 'fix'),
        for (var i = 0; i < 29; i++) at((i % 3 - 1) * 0.1, 0, q: 'float'),
      ])!;
      expect(b.fixQuality, 'float');
      expect(off(b), lessThan(0.1));
    });

    test('rata-rata hanya titik recordable; tanpa sebaran besar', () {
      final a = averageRtkPoints([
        pt(-6.2, 106.8, 'fix'),
        pt(-6.20000002, 106.80000002, 'fix'),
        pt(-7.0, 107.0, 'autonomous', rec: false), // dibuang
      ])!;
      expect(a.latitude, closeTo(-6.20000001, 1e-9));
      expect(a.fixQuality, 'fix');
      expect(a.accuracy, greaterThanOrEqualTo(0.02));
      expect(a.accuracy, lessThan(0.05));
    });

    test('tanpa titik recordable → null', () {
      expect(averageRtkPoints([pt(0, 0, 'float', rec: false)]), isNull);
      expect(averageRtkPoints(const []), isNull);
    });
  });

  group('PhoneRtkController', () {
    const channel = MethodChannel(RawGnssService.channelName);
    const solutionCh = EventChannel(RawGnssService.solutionChannelName);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<MethodCall> calls;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      calls = [];
      messenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return {'running': true};
      });
      messenger.setMockStreamHandler(
          solutionCh,
          MockStreamHandler.inline(onListen: (args, sink) {
            sink.success({'t': 1, 'q': 1, 'lat': -6.2, 'lon': 106.8, 'h': 5});
          }));
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockStreamHandler(solutionCh, null);
    });

    test('tanpa akun → mesin tidak menyala (tidak mungkin ada posisi RTK)',
        () async {
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true),
          casters: NtripCasterStore(secrets: MemorySecrets()));
      await c.start(requiredQuality: FixQuality.any);
      expect(calls.map((m) => m.method),
          isNot(anyElement(anyOf('startRtk', 'keepAlive', 'startRecording'))));
      expect(c.isRunning, isFalse);
      expect(c.status.value.needsAccount, isTrue);
    });

    test('solusi mesin menjadi titik; stop() menghentikannya', () async {
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true), casters: _AccountStore());
      final first = c.points.first;
      await c.start(requiredQuality: FixQuality.any);
      expect((await first.timeout(const Duration(seconds: 2))).fixQuality, 'fix');
      expect(c.isStreaming, isTrue);
      await c.stop();
      expect(calls.last.method, 'stopRtk');
      expect(c.isRunning, isFalse);
    });

    test('mountpoint terkunci + kredensial → path caster dipakai', () async {
      final secrets = MemorySecrets();
      final store = NtripCasterStore(secrets: secrets);
      await store.saveProfile(
          const NtripCasterProfile(user: 'u', lockedMountpoint: 'CJKT'),
          password: 'p');
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true), casters: store);
      await c.start(requiredQuality: FixQuality.fix);
      final args = calls.singleWhere((m) => m.method == 'startRtk').arguments as Map;
      expect(args['host'], 'nrtk.big.go.id');
      expect(args['port'], 2001);
      expect(args['mountpoint'], 'CJKT');
      expect(args['user'], 'u');
      expect(c.status.value.mountpoint?.mountpoint.name, 'CJKT');
      await c.stop();
    });

    test('otomatis tanpa posisi & tanpa sourcetable → Nearest InaCORS', () async {
      final store = NtripCasterStore(secrets: MemorySecrets());
      await store.saveProfile(const NtripCasterProfile(user: 'u'), password: 'p');
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true), casters: _OfflineStore(store));
      await c.start(requiredQuality: FixQuality.corrected);
      final args = calls.singleWhere((m) => m.method == 'startRtk').arguments as Map;
      expect(args['mountpoint'], 'Nearest-rtcm3');
      expect(c.status.value.noCorrections, isFalse);
      await c.stop();
    });

    test('posisi GPS HP dikirim ke mesin untuk GGA', () async {
      final store = NtripCasterStore(secrets: MemorySecrets());
      await store.saveProfile(const NtripCasterProfile(user: 'u'), password: 'p');
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true), casters: _OfflineStore(store));
      await c.start(
          requiredQuality: FixQuality.corrected, seed: pt(-0.5, 117.15, 'autonomous'));
      final args = calls.singleWhere((m) => m.method == 'startRtk').arguments as Map;
      expect(args['lat'], -0.5);
      expect(args['lon'], 117.15);
      await c.stop();
    });

    Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 30));
    List<String> engineCalls() => [
          for (final c in calls)
            if (c.method == 'startRtk')
              'start:${(c.arguments as Map)['user']}'
            else if (c.method == 'stopRtk')
              'stop'
        ];

    test('stop() saat start menunggu jaringan: mesin tidak menyala lagi', () async {
      final store = _SlowStore();
      await store.saveProfile(const NtripCasterProfile(user: 'u'), password: 'p');
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true), casters: store);
      final starting = c.start(
          requiredQuality: FixQuality.corrected, seed: pt(-0.5, 117, 'autonomous'));
      await tick();
      await c.stop();
      store.gate.complete();
      await starting;
      expect(engineCalls(), ['stop']);
      expect(c.status.value.state, PhoneRtkState.off);
    });

    test('stop() saat menunggu posisi GPS HP juga membatalkan', () async {
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true),
          casters: _AccountStore());
      final gps = Completer<GeoPoint?>();
      final starting =
          c.start(requiredQuality: FixQuality.corrected, seed: gps.future);
      await tick();
      expect(c.isRunning, isTrue, reason: 'status starting sejak awal');
      await c.stop();
      gps.complete(null);
      await starting;
      expect(engineCalls(), ['stop']);
    });

    test('ganti akun saat start lama belum selesai: hanya akun baru', () async {
      final store = _SlowStore();
      await store.saveProfile(const NtripCasterProfile(user: 'lama'), password: 'p');
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true), casters: store);
      final seed = pt(-0.5, 117, 'autonomous');
      final a = c.start(requiredQuality: FixQuality.corrected, seed: seed);
      await tick();
      await store.saveProfile(const NtripCasterProfile(user: 'baru'), password: 'p');
      await c.stop();
      final b = c.start(requiredQuality: FixQuality.corrected, seed: seed);
      await tick();
      store.gate.complete();
      await Future.wait([a, b]);
      expect(engineCalls(), ['stop', 'start:baru']);
      expect(c.status.value.state, PhoneRtkState.running);
      await c.stop();
    });

    test('configChanged: hanya bila akun atau mountpoint berubah', () async {
      final store = _OfflineStore(NtripCasterStore(secrets: MemorySecrets()));
      await store.saveProfile(const NtripCasterProfile(user: 'u'), password: 'p');
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true), casters: store);
      await c.start(requiredQuality: FixQuality.corrected);
      expect(await c.configChanged(), isFalse);
      await store.saveProfile(const NtripCasterProfile(user: 'u'), password: 'p2');
      expect(await c.configChanged(), isTrue);
      await store.saveProfile(
          const NtripCasterProfile(user: 'u', lockedMountpoint: 'X'), password: 'p');
      expect(await c.configChanged(), isTrue);
      await c.stop();
    });

    test('status akun mengikuti jawaban caster, ditulis sekali per perubahan',
        () async {
      final store = _OfflineStore(NtripCasterStore(secrets: MemorySecrets()));
      await store.saveProfile(const NtripCasterProfile(user: 'u'), password: 'p');
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true), casters: store);
      await c.start(requiredQuality: FixQuality.corrected);
      RtkSolution s(String state, [String msg = '']) => RtkSolution(
          time: DateTime(2026), q: 0, lat: 0, lon: 0, h: 0,
          ntrip: NtripStatus(state, 10, msg));
      Future<NtripAccountState> after(RtkSolution x) async {
        c.onSolutionForTest(x);
        await tick();
        return (await store.account()).state;
      }

      expect(await after(s('connecting')), NtripAccountState.unverified);
      expect(await after(s('streaming')), NtripAccountState.verified);
      final at = (await store.account()).checkedAt;
      expect(await after(s('streaming')), NtripAccountState.verified);
      expect((await store.account()).checkedAt, at);
      expect(await after(s('error', 'HTTP/1.1 401 Unauthorized')),
          NtripAccountState.rejected);
      await c.stop();
    });

    test('Off bertahan: start() dari layar lain tidak menyalakan mesin',
        () async {
      final store = _OfflineStore(NtripCasterStore(secrets: MemorySecrets()));
      await store.saveProfile(const NtripCasterProfile(user: 'u'), password: 'p');
      PhoneRtkController make() => PhoneRtkController(
          service: RawGnssService(isAndroid: true), casters: store);
      var c = make();
      await c.start(requiredQuality: FixQuality.corrected);
      await c.setEnabled(false);
      expect(engineCalls(), ['start:u', 'stop']);
      expect(c.enabled.value, isFalse);
      calls.clear();

      await c.start(requiredQuality: FixQuality.corrected);
      expect(engineCalls(), isEmpty);
      expect(c.status.value.state, PhoneRtkState.off);

      // Juga setelah app dibuka ulang.
      c = make();
      await c.start(requiredQuality: FixQuality.corrected);
      expect(engineCalls(), isEmpty);
      expect(c.enabled.value, isFalse);

      await c.setEnabled(true);
      await c.start(requiredQuality: FixQuality.corrected);
      expect(engineCalls(), ['start:u']);
      await c.stop();
    });

    test('streamingSince bertahan selama tersambung, hilang saat putus', () {
      RtkSolution s(String state) => RtkSolution(
          time: DateTime(2026), q: 0, lat: 0, lon: 0, h: 0,
          ntrip: NtripStatus(state, 10, ''));
      final t0 = DateTime(2026, 1, 1), t1 = t0.add(const Duration(seconds: 5));
      var st = const PhoneRtkStatus(state: PhoneRtkState.running)
          .withSolution(s('connecting'), t0);
      expect(st.streamingSince, isNull);
      st = st.withSolution(s('streaming'), t0).withSolution(s('streaming'), t1);
      expect(st.streamingSince, t0);
      expect(st.withSolution(s('connecting'), t1).streamingSince, t0,
          reason: 'jeda data sesaat');
      expect(st.withSolution(s('waiting'), t1).streamingSince, isNull);
    });

    test('whilePaused: mesin berhenti selama tes lalu jalan lagi', () async {
      final store = _OfflineStore(NtripCasterStore(secrets: MemorySecrets()));
      await store.saveProfile(const NtripCasterProfile(user: 'u'), password: 'p');
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true), casters: store);
      await c.start(requiredQuality: FixQuality.fix);
      final got = await c.whilePaused(() async {
        expect(engineCalls(), ['start:u', 'stop']);
        return 7;
      });
      expect(got, 7);
      await tick();
      expect(engineCalls(), ['start:u', 'stop', 'start:u']);
      expect(c.required, FixQuality.fix);

      // Dimatikan user di tengah tes → jangan dinyalakan lagi.
      calls.clear();
      await c.whilePaused(() => c.stop());
      await tick();
      expect(engineCalls().where((x) => x.startsWith('start')), isEmpty);

      // Mesin mati sejak awal → tes tidak menyalakannya.
      calls.clear();
      await c.whilePaused(() async {});
      expect(engineCalls(), isEmpty);
    });

    group('rekam otomatis', () {
      late Directory docs;
      var manual = false;
      setUp(() {
        docs = Directory.systemTemp.createTempSync('rtk_rec');
        manual = false;
        messenger.setMockMethodCallHandler(channel, (c) async {
          calls.add(c);
          return switch (c.method) {
            'recordingStatus' => {'recording': manual},
            'startRecording' => {'recording': true},
            'stopRecording' => null,
            _ => {'running': true},
          };
        });
      });
      tearDown(() => docs.deleteSync(recursive: true));
      List<String> recCalls() => [
            for (final c in calls)
              if (c.method.contains('Recording') || c.method == 'stopRtk') c.method
          ];
      PhoneRtkController make(bool enabled) {
        final service = RawGnssService(isAndroid: true);
        return PhoneRtkController(
            service: service,
            casters: _AccountStore(),
            recordings:
                RawGnssRecordings(documentsDir: () async => docs, service: service),
            recordEnabled: () => enabled);
      }

      test('mulai bersama mesin, selesai sebelum mesin berhenti', () async {
        final c = make(true);
        await c.start(requiredQuality: FixQuality.any);
        expect(recCalls(), ['startRecording']);
        calls.clear();
        await c.stop();
        expect(recCalls(), ['stopRecording', 'stopRtk']);
      });

      test('rekaman manual user dibiarkan', () async {
        manual = true;
        final c = make(true);
        await c.start(requiredQuality: FixQuality.any);
        await c.stop();
        expect(recCalls(), ['stopRtk']);
      });

      test('dimatikan di setelan: tidak merekam', () async {
        final c = make(false);
        await c.start(requiredQuality: FixQuality.any);
        await c.stop();
        expect(recCalls(), ['stopRtk']);
      });
    });

    test('terus jauh dari GPS HP: RTK tidak dipakai, lalu dipakai lagi', () async {
      late MockStreamHandlerEventSink out;
      messenger.setMockStreamHandler(solutionCh,
          MockStreamHandler.inline(onListen: (args, sink) => out = sink));
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true),
          casters: _AccountStore(),
          recordEnabled: () => false);
      await c.start(requiredQuality: FixQuality.any);
      final got = <GeoPoint>[];
      c.points.listen(got.add);
      var t = 0;
      Future<void> send(int n, double metres) async {
        for (var i = 0; i < n; i++) {
          out.success({
            't': t++ * 1000, 'q': 2, 'lat': -6.2, 'lon': 106.8, 'h': 5,
            'phone': {'lat': -6.2 + metres / 111195, 'lon': 106.8, 'acc': 5.0},
          });
        }
        await tick();
      }

      await send(20, 8);
      expect(c.status.value.phoneGap, isNull);
      await send(5, 80); // sesaat
      expect(c.isStreaming, isTrue);
      await send(25, 80);
      expect(c.status.value.phoneGap, closeTo(80, 2));
      expect(c.isStreaming, isFalse);
      expect(c.lastRecordablePoint, isNull);
      final n = got.length;
      await send(30, 8);
      expect(c.status.value.phoneGap, isNull);
      expect(c.isStreaming, isTrue);
      expect(got.length, greaterThan(n));
      await c.stop();
    });

    test('GPS HP lebih akurat: RTK tidak dipakai; tidak diganti selama capture', () async {
      late MockStreamHandlerEventSink out;
      messenger.setMockStreamHandler(solutionCh,
          MockStreamHandler.inline(onListen: (args, sink) => out = sink));
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true),
          casters: _AccountStore(),
          recordEnabled: () => false);
      await c.start(requiredQuality: FixQuality.any);
      var t = 0;
      Future<void> send(int n, double sd) async {
        for (var i = 0; i < n; i++) {
          out.success({
            't': t++ * 1000, 'q': 2, 'lat': -6.2, 'lon': 106.8, 'h': 5,
            'sdn': sd, 'sde': sd,
            'phone': {'lat': -6.2, 'lon': 106.8, 'acc': 4.0},
          });
        }
        await tick();
      }

      await send(1, 6);
      expect(c.status.value.phoneBetter, isTrue);
      expect(c.isStreaming, isFalse);
      expect(c.lastRecordablePoint, isNull);
      await send(12, 2.2);
      expect(c.status.value.phoneBetter, isFalse);
      expect(c.isStreaming, isTrue);
      c.capturing = true;
      await send(12, 6);
      expect(c.isStreaming, isTrue, reason: 'titik yang sedang dirata-rata selesai dulu');
      c.capturing = false;
      await send(1, 6);
      expect(c.isStreaming, isFalse);
      await c.stop();
    });

    test('di background: diperingatkan berkala, tidak pernah dimatikan', () async {
      var tracking = false;
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true),
          casters: _AccountStore(),
          recordEnabled: () => false,
          isTracking: () => tracking,
          remindEvery: const Duration(milliseconds: 60));
      int reminders() =>
          calls.where((m) => m.method == 'remindStillOn').length;
      Future<void> wait(int ms) =>
          Future<void>.delayed(Duration(milliseconds: ms));

      c.onAppBackground(); // mesin mati: tidak ada yang diperingatkan
      await c.start(requiredQuality: FixQuality.any);
      c.onAppBackground();
      await tick();
      expect(reminders(), 0, reason: 'belum sampai batas');
      await wait(110);
      expect(reminders(), 2);
      expect(c.isRunning, isTrue);
      expect(engineCalls(), ['start:u']);
      expect([
        for (final m in calls)
          if (m.method == 'keepAlive') (m.arguments as Map)['on']
      ], [true], reason: 'tetap dijaga');

      c.onAppForeground();
      calls.clear();
      await wait(90);
      expect(reminders(), 0);

      tracking = true; // sedang dipakai
      c.onAppBackground();
      await wait(90);
      expect(reminders(), 0);
      await c.stop();
    });

    test('Turn off di notifikasi mematikan mesin dan tersimpan Off', () async {
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true),
          casters: _AccountStore(),
          recordEnabled: () => false);
      await c.start(requiredQuality: FixQuality.any);
      await messenger.handlePlatformMessage(
          RawGnssService.channelName,
          const StandardMethodCodec()
              .encodeMethodCall(const MethodCall('turnOffRequested')),
          (_) {});
      await tick();
      expect(c.status.value.state, PhoneRtkState.off);
      expect(c.enabled.value, isFalse);
      expect(engineCalls(), ['start:u', 'stop']);
    });

    test('orbit harian dikirim ke mesin yang sedang jalan', () async {
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true),
          casters: _AccountStore(),
          recordEnabled: () => false,
          orbits: _FakeOrbits());
      await c.start(requiredQuality: FixQuality.any);
      await tick();
      final sent = calls.singleWhere((m) => m.method == 'loadOrbits');
      expect((sent.arguments as Map)['paths'], ['/cache/2026345.rnx']);
      await c.stop();
    });

    test('batas wajar mengikuti akurasi GPS HP', () {
      expect(PhoneAgreement.limitFor(4), closeTo(10, 0.01));
      expect(PhoneAgreement.limitFor(20), closeTo(40.4, 0.1));
    });

    test('captureAveraged mengunci capturing selama jendela', () async {
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true),
          casters: _AccountStore());
      await c.start(requiredQuality: FixQuality.any);
      final f = c.captureAveraged(window: const Duration(milliseconds: 50));
      expect(c.capturing, isTrue);
      await f;
      expect(c.capturing, isFalse);
      await c.stop();
    });
  });
}
