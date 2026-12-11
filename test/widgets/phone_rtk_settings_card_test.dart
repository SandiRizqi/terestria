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

  testWidgets('save: password ke SecretStore, field dikosongkan', (t) async {
    final secrets = MemorySecrets();
    final store = NtripCasterStore(secrets: secrets);
    final key = GlobalKey<PhoneRtkSettingsCardState>();
    await t.pumpWidget(host(PhoneRtkSettingsCard(
      key: key,
      store: store,
      onCheck: () async => checkWith(carrier: true),
    )));
    await settle(t);
    await t.enterText(find.byKey(const Key('ntripUser')), 'surveyor');
    await t.enterText(find.byKey(const Key('ntripPassword')), 's3cret');
    await t.runAsync(() => key.currentState!.save());
    await settle(t);

    final p = await t.runAsync(() => store.loadProfile());
    expect(p!.user, 'surveyor');
    expect(secrets.map.values, contains('s3cret'));
    final prefs = await t.runAsync(SharedPreferences.getInstance);
    expect(prefs!.getKeys().map((k) => '${prefs.get(k)}').join(),
        isNot(contains('s3cret')));
    expect(find.text('Saved — leave empty to keep'), findsOneWidget);
  });

  testWidgets('save and test: menguji password yang baru diketik', (t) async {
    final secrets = MemorySecrets();
    final used = <String>[];
    SharedPreferences.setMockInitialValues({
      'phone_rtk.sourcetable': '{"host":"nrtk.big.go.id","port":2001,'
          '"fetchedAt":"2026-12-11T00:00:00","lines":["STR;Nearest-rtcm3;N;RTCM 3;;2;GPS;;;-2.53;112.94;1;0;x"]}'
    });
    var outcome = NtripProbeOutcome.unauthorized;
    await t.pumpWidget(host(PhoneRtkSettingsCard(
      store: NtripCasterStore(secrets: secrets),
      onCheck: () async => checkWith(carrier: true),
      position: (lat: -0.5, lon: 117.15),
      probe: ({required host, required port, required user, required password,
          required mountpoint, required lat, required lon}) async {
        used.add('$user/$password@$mountpoint');
        return NtripProbeResult(outcome, messages: const {1005: 1, 1077: 1, 1019: 1});
      },
    )));
    await settle(t);
    await t.enterText(find.byKey(const Key('ntripUser')), 'surveyor');
    await t.enterText(find.byKey(const Key('ntripPassword')), 'baru#1');
    Future<void> tapTest() async {
      await t.ensureVisible(find.text('Save and test connection'));
      await t.tap(find.text('Save and test connection'));
      await settle(t);
    }

    await tapTest();
    expect(used, ['surveyor/baru#1@Nearest-rtcm3']);
    expect(find.textContaining('rejected the user name'), findsOneWidget);

    // Password tersimpan dipakai lagi walau kolomnya kosong.
    outcome = NtripProbeOutcome.ok;
    await tapTest();
    expect(used.last, 'surveyor/baru#1@Nearest-rtcm3');
    expect(find.textContaining('Corrections are arriving'), findsOneWidget);
    expect(find.text('Saved — leave empty to keep'), findsOneWidget);
  });
}
