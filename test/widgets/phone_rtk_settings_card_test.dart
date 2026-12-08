import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/ntrip_caster.dart';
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
}
