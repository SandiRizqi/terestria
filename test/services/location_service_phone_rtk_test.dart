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

  test('provider lain: perubahan akun tidak menyalakan mesin', () async {
    await service.setLocationProvider(
        provider: LocationProvider.phone, requiredFixQuality: FixQuality.any);
    engine.clear();
    await service.ntripAccountChanged(signedIn: true);
    await settle();
    expect(engine, isEmpty);
  });
}
