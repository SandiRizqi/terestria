import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/services/gps/ntrip_caster.dart';
import 'package:geoform_app/services/gps/phone_rtk_controller.dart';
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

    test('float saat syarat fix → tetap dikirim tapi tidak recordable', () {
      final p = geoPointFromRtk(sol(2), FixQuality.fix);
      expect(p.fixQuality, 'float');
      expect(p.recordable, isFalse);
    });
  });

  group('averageRtkPoints', () {
    test('rata-rata hanya titik recordable; kualitas terburuk', () {
      final a = averageRtkPoints([
        pt(-6.2, 106.8, 'fix'),
        pt(-6.20000002, 106.80000002, 'float'),
        pt(-7.0, 107.0, 'autonomous', rec: false), // dibuang
      ])!;
      expect(a.latitude, closeTo(-6.20000001, 1e-9));
      expect(a.fixQuality, 'float');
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

    test('tanpa kredensial → start tanpa caster (noCorrections)', () async {
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true),
          casters: NtripCasterStore(secrets: MemorySecrets()));
      final first = c.points.first;
      await c.start(requiredQuality: FixQuality.any);
      final start = calls.singleWhere((m) => m.method == 'startRtk');
      expect((start.arguments as Map)['host'], '');
      expect(c.status.value.noCorrections, isTrue);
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

    test('captureAveraged mengunci capturing selama jendela', () async {
      final c = PhoneRtkController(
          service: RawGnssService(isAndroid: true),
          casters: NtripCasterStore(secrets: MemorySecrets()));
      await c.start(requiredQuality: FixQuality.any);
      final f = c.captureAveraged(window: const Duration(milliseconds: 50));
      expect(c.capturing, isTrue);
      await f;
      expect(c.capturing, isFalse);
      await c.stop();
    });
  });
}
