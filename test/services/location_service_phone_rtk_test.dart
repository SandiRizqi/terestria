import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/services/gps/ntrip_caster.dart';
import 'package:geoform_app/services/gps/ntrip_probe.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';
import 'package:geoform_app/services/gps/rtk_solution.dart';
import 'package:geoform_app/services/location_service_v2.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Nyala/matinya mesin Phone RTK lewat LocationServiceV2 (saklar dan akun).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(RawGnssService.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final service = LocationServiceV2();
  final rtk = service.phoneRtk;
  final store = NtripCasterStore();
  final engine = <String>[];
  final secrets = <String, String>{};

  Future<void> signIn(String user) => store.signIn(
      NtripCasterProfile(user: user, lockedMountpoint: 'CJKT'),
      'pw-$user',
      NtripProbeOutcome.ok);

  /// Start tidak ditunggu oleh LocationServiceV2.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 100));

  setUp(() async {
    SharedPreferences.setMockInitialValues({'gps': 1});
    secrets.clear();
    engine.clear();
    messenger.setMockMethodCallHandler(channel, (c) async {
      final a = c.arguments as Map?;
      switch (c.method) {
        case 'startRtk':
          engine.add('start:${a!['user']}');
        case 'stopRtk':
          engine.add('stop');
        case 'secureWrite':
          secrets[a!['name'] as String] = a['value'] as String;
        case 'secureRead':
          return {'value': secrets[a!['name']]};
      }
      return {'running': true};
    });
    await signIn('lama');
    await service.setLocationProvider(
        provider: LocationProvider.rawGnss,
        requiredFixQuality: FixQuality.corrected);
    await settle();
    expect(engine.last, 'start:lama');
    engine.clear();
  });
  tearDown(() async {
    await service.setLocationProvider(
        provider: LocationProvider.phone, requiredFixQuality: FixQuality.any);
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('saklar Off lalu On', () async {
    await service.setPhoneRtkOn(false);
    expect(engine, ['stop']);
    expect(service.currentProvider, LocationProvider.rawGnss);

    // Save di Location Provider tidak menyalakannya diam-diam.
    engine.clear();
    await service.setLocationProvider(
        provider: LocationProvider.rawGnss,
        requiredFixQuality: FixQuality.corrected);
    await settle();
    expect(engine, isNot(contains('start:lama')));

    await service.setPhoneRtkOn(true);
    await settle();
    expect(engine.last, 'start:lama');
  });

  test('memilih Phone RTK lagi dari provider lain menyalakannya', () async {
    await service.setPhoneRtkOn(false);
    await service.setLocationProvider(
        provider: LocationProvider.phone, requiredFixQuality: FixQuality.any);
    await service.setLocationProvider(
        provider: LocationProvider.rawGnss,
        requiredFixQuality: FixQuality.corrected);
    await settle();
    expect(engine.last, 'start:lama');
  });

  test('ganti akun: mesin pindah ke akun baru', () async {
    await signIn('baru');
    await service.ntripAccountChanged(signedIn: true);
    await settle();
    expect(engine, ['stop', 'start:baru']);
  });

  test('akun sama: mesin tidak diulang (Float tidak hilang)', () async {
    await service.ntripAccountChanged(signedIn: true);
    await settle();
    expect(engine, isEmpty);
  });

  test('keluar akun: berhenti, dan tidak menyala lagi sampai masuk', () async {
    await store.signOut();
    await service.ntripAccountChanged(signedIn: false);
    await settle();
    expect(engine, ['stop']);
    expect(rtk.status.value.needsAccount, isTrue);
    await service.setPhoneRtkOn(true);
    await settle();
    expect(engine, isNot(contains(startsWith('start'))));

    await signIn('baru');
    await service.ntripAccountChanged(signedIn: true);
    await settle();
    expect(engine.last, 'start:baru');
  });

  test('GPS HP menggantikan RTK: hanya saat RTK tidak dipakai dan syarat terpenuhi',
      () async {
    final hp = GeoPoint(
        latitude: -6.2, longitude: 106.8, accuracy: 4, timestamp: DateTime.now());
    Future<void> require(FixQuality q) => service.setLocationProvider(
        provider: LocationProvider.rawGnss, requiredFixQuality: q);
    RtkSolution sol(double sd) => RtkSolution(
        time: DateTime.now(), q: 2, lat: -6.2, lon: 106.8, h: 0,
        sdn: sd, sde: sd, phone: const PhonePosition(-6.2, 106.8, 4));

    await require(FixQuality.any);
    expect(service.phoneReplacesRtk(hp), isTrue, reason: 'belum ada posisi RTK');
    rtk.onSolutionForTest(sol(2.2));
    expect(service.phoneReplacesRtk(hp), isFalse);
    for (var i = 0; i < 5; i++) {
      rtk.onSolutionForTest(sol(6));
    }
    expect(service.phoneReplacesRtk(hp), isTrue, reason: 'GPS HP lebih akurat');

    await require(FixQuality.fix);
    expect(service.phoneReplacesRtk(hp), isFalse, reason: 'user meminta Fix');
    await service.setLocationProvider(
        provider: LocationProvider.phone, requiredFixQuality: FixQuality.any);
    expect(service.phoneReplacesRtk(hp), isFalse);
  });

  test('RTK tidak dipakai: posisi chip yang dibandingkan, bukan lokasi gabungan',
      () async {
    await service.setLocationProvider(
        provider: LocationProvider.rawGnss, requiredFixQuality: FixQuality.any);
    final fused = StreamController<GeoPoint>.broadcast();
    final shown = <GeoPoint>[], track = <GeoPoint>[];
    final subs = [
      service.phoneRtkStream(fused.stream).listen(shown.add),
      service.phoneRtkChipFeed.listen(track.add),
    ];
    final google = GeoPoint(
        latitude: -6.3, longitude: 106.9, accuracy: 3, timestamp: DateTime.now());
    RtkSolution sol(double sd, {PhonePosition? phone}) => RtkSolution(
        time: DateTime.now(), q: 2, lat: -6.2, lon: 106.8, h: 0,
        sdn: sd, sde: sd, phone: phone);
    var ms = 0;
    PhonePosition chip() => PhonePosition(-6.2, 106.8, 1.0,
        time: DateTime.now().add(Duration(milliseconds: ms++)), altitude: 40);

    fused.add(google);
    await settle();
    expect(shown.single.accuracy, 3, reason: 'chip belum memberi posisi');

    shown.clear();
    for (var i = 0; i < 3; i++) {
      rtk.onSolutionForTest(sol(2.2, phone: chip()));
    }
    fused.add(google);
    await settle();
    expect(shown.map((p) => p.accuracy), everyElement(1.0));
    expect(shown, hasLength(3), reason: 'lokasi gabungan tidak ikut');
    expect(shown.last.latitude, closeTo(-6.2, 1e-6));
    expect(track, isNotEmpty);
    expect(service.phoneReplacesRtk(google), isFalse,
        reason: 'jalur tidak menerima dua sumber');
    final one = await service.getCurrentLocation();
    expect(one!.accuracy, 1.0);
    expect(one.altitude, 40);

    // RTK lebih baik lagi: hanya titik RTK.
    shown.clear();
    track.clear();
    for (var i = 0; i < 40; i++) {
      rtk.onSolutionForTest(RtkSolution(
          time: DateTime.now(), q: 1, lat: -6.2, lon: 106.8, h: 0,
          sdn: 0.01, sde: 0.01, phone: chip()));
    }
    await settle();
    expect(shown.map((p) => p.fixQuality), everyElement('fix'));
    expect(track, isEmpty);

    // Mesin mati: kembali ke lokasi gabungan.
    await rtk.stop();
    shown.clear();
    fused.add(google);
    await settle();
    expect(shown.single.accuracy, 3);
    for (final x in subs) {
      await x.cancel();
    }
    await fused.close();
  });

  test('provider lain: perubahan akun tidak menyalakan mesin', () async {
    await service.setLocationProvider(
        provider: LocationProvider.phone, requiredFixQuality: FixQuality.any);
    engine.clear();
    await service.ntripAccountChanged(signedIn: true);
    await settle();
    expect(engine, isEmpty);
  });
}
