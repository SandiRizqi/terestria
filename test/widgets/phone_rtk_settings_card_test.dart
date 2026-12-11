import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/ntrip_caster.dart';
import 'package:geoform_app/services/gps/ntrip_probe.dart';
import 'package:geoform_app/services/gps/raw_gnss_capability.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';
import 'package:geoform_app/widgets/gnss/phone_rtk_settings_card.dart';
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
  Future<void> deleteAll(String prefix) async =>
      map.removeWhere((k, _) => k.startsWith(prefix));
}

RawGnssCheck checkWith({required bool carrier}) {
  final caps = RawGnssCapabilities.fromMap({
    'api': 33,
    'hasRawMeasurements': true,
    'hasCarrierPhase': carrier,
    'adrValidRatio': carrier ? 0.9 : 0.0,
    'hasL5': true,
    'constellations': ['GPS'],
    'epochs': 10,
  });
  return RawGnssCheck(caps, evaluateRawGnss(caps, isAndroid: true), DateTime(2026));
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget host(Widget child) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)));

  testWidgets('default InaCORS, mountpoint otomatis', (t) async {
    await t.pumpWidget(host(PhoneRtkSettingsCard(
      store: NtripCasterStore(secrets: MemorySecrets()),
      onCheck: () async => checkWith(carrier: true),
    )));
    await settle(t);
    expect(find.text('nrtk.big.go.id'), findsOneWidget);
    expect(find.text('2001'), findsOneWidget);
    expect(find.text('Automatic (nearest)'), findsOneWidget);
    expect(find.text('Phone not checked yet'), findsOneWidget);
  });

  testWidgets('HP tanpa carrier phase → ditolak dengan penjelasan', (t) async {
    await t.pumpWidget(host(PhoneRtkSettingsCard(
      store: NtripCasterStore(secrets: MemorySecrets()),
      onCheck: () async => checkWith(carrier: false),
    )));
    await settle(t);
    await t.tap(find.text('Check'));
    await settle(t);
    expect(find.text('This phone cannot do Phone RTK'), findsOneWidget);
  });

  testWidgets('tes di dalam ruangan: diminta mengulang, bukan ditolak', (t) async {
    final caps = RawGnssCapabilities.fromMap(
        {'api': 33, 'measurementsSupported': true, 'epochs': 0, 'sats': 0});
    await t.pumpWidget(host(PhoneRtkSettingsCard(
      store: NtripCasterStore(secrets: MemorySecrets()),
      onCheck: () async => RawGnssCheck(
          caps, evaluateRawGnss(caps, isAndroid: true), DateTime(2026)),
    )));
    await settle(t);
    await t.tap(find.text('Check'));
    await settle(t);
    expect(find.text('This phone cannot do Phone RTK'), findsNothing);
    expect(find.text('Not enough satellites to check'), findsOneWidget);
  });

  group('akun NTRIP', () {
    late MemorySecrets secrets;
    late NtripCasterStore store;
    late NtripProbeOutcome outcome;
    late List<String> used;
    late List<bool> changes;
    final key = GlobalKey<PhoneRtkSettingsCardState>();
    setUp(() {
      secrets = MemorySecrets();
      store = NtripCasterStore(secrets: secrets);
      outcome = NtripProbeOutcome.ok;
      used = [];
      changes = [];
      SharedPreferences.setMockInitialValues({
        'phone_rtk.sourcetable': '{"host":"nrtk.big.go.id","port":2001,'
            '"fetchedAt":"2026-12-11T00:00:00","lines":["STR;Nearest-rtcm3;N;RTCM 3;;2;GPS;;;-2.53;112.94;1;0;x"]}'
      });
    });

    Future<void> open(WidgetTester t) async {
      t.view.physicalSize = const Size(360, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(host(PhoneRtkSettingsCard(
        key: key,
        store: store,
        onCheck: () async => checkWith(carrier: true),
        position: (lat: -0.5, lon: 117.15),
        onAccountChanged: (signedIn) async => changes.add(signedIn),
        probe: ({required host, required port, required user, required password,
            required mountpoint, required lat, required lon}) async {
          used.add('$user/$password@$mountpoint');
          return NtripProbeResult(outcome, messages: const {1005: 1, 1077: 1, 1019: 1});
        },
      )));
      await settle(t);
    }

    Future<void> tap(WidgetTester t, String label) async {
      await t.ensureVisible(find.text(label).last);
      await t.tap(find.text(label).last);
      await settle(t);
    }

    Future<void> type(WidgetTester t, String user, String pw) async {
      await t.enterText(find.byKey(const Key('ntripUser')), user);
      await t.enterText(find.byKey(const Key('ntripPassword')), pw);
    }

    testWidgets('masuk: diuji, disimpan, lalu tampil sebagai Authenticated',
        (t) async {
      await open(t);
      await type(t, 'surveyor', 's3cret');
      expect(key.currentState!.hasPendingAccount, isTrue);
      await tap(t, 'Sign in');
      expect(used, ['surveyor/s3cret@Nearest-rtcm3']);
      expect(find.text('surveyor'), findsOneWidget);
      expect(find.text('Authenticated'), findsOneWidget);
      expect(find.byKey(const Key('ntripPassword')), findsNothing);
      expect(find.textContaining('s3cret'), findsNothing);
      expect(key.currentState!.hasPendingAccount, isFalse);
      expect(secrets.map.values, ['s3cret']);
      expect(changes, [true]);

      // Tetap masuk setelah layar dibuka lagi.
      await t.pumpWidget(const SizedBox());
      await open(t);
      expect(find.text('Authenticated'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('ditolak: tidak disimpan, tidak bisa dipaksa', (t) async {
      outcome = NtripProbeOutcome.unauthorized;
      await open(t);
      await type(t, 'surveyor', 'salah');
      await tap(t, 'Sign in');
      expect(find.textContaining('rejected the user name'), findsOneWidget);
      expect(find.text('Save without checking'), findsNothing);
      expect(secrets.map, isEmpty);
      expect(changes, isEmpty);
    });

    testWidgets('tanpa internet: boleh disimpan, Not verified; lalu terbukti',
        (t) async {
      outcome = NtripProbeOutcome.unreachable;
      await open(t);
      await type(t, 'surveyor', 's3cret');
      await tap(t, 'Sign in');
      expect(secrets.map, isEmpty);
      await tap(t, 'Save without checking');
      expect(find.text('Not verified'), findsOneWidget);
      expect(secrets.map.values, ['s3cret']);

      outcome = NtripProbeOutcome.ok;
      await tap(t, 'Check again');
      expect(used.last, 'surveyor/s3cret@Nearest-rtcm3');
      expect(find.text('Authenticated'), findsOneWidget);
    });

    testWidgets('ganti akun: yang lama bertahan sampai yang baru diterima',
        (t) async {
      await open(t);
      await type(t, 'lama', 'a');
      await tap(t, 'Sign in');
      await tap(t, 'Switch account');
      outcome = NtripProbeOutcome.unauthorized;
      await type(t, 'baru', 'b');
      await tap(t, 'Sign in');
      expect(secrets.map.values, ['a']);
      await tap(t, 'Keep using lama');
      expect(find.text('lama'), findsOneWidget);
      expect(find.text('Authenticated'), findsOneWidget);

      await tap(t, 'Switch account');
      outcome = NtripProbeOutcome.ok;
      await type(t, 'baru', 'b');
      await tap(t, 'Sign in');
      expect(find.text('baru'), findsOneWidget);
      expect(secrets.map.values, ['b']);
    });

    testWidgets('keluar: ditanya dulu, lalu akun dan password hilang',
        (t) async {
      await open(t);
      await type(t, 'surveyor', 's3cret');
      await tap(t, 'Sign in');
      await tap(t, 'Sign out');
      await tap(t, 'Cancel');
      expect(secrets.map, isNotEmpty);
      await tap(t, 'Sign out');
      await tap(t, 'Sign out');
      expect(secrets.map, isEmpty);
      expect(changes, [true, false]);
      expect(find.byKey(const Key('ntripPassword')), findsOneWidget);
      expect((await t.runAsync(store.loadProfile))!.hasUser, isFalse);
    });

    testWidgets('save() menyimpan mountpoint tanpa menyentuh akun', (t) async {
      await open(t);
      await type(t, 'surveyor', 's3cret');
      await tap(t, 'Sign in');
      await t.runAsync(() => key.currentState!.save());
      expect(secrets.map.values, ['s3cret']);
      final a = await t.runAsync(store.account);
      expect(a!.state, NtripAccountState.verified);
    });
  });
}
