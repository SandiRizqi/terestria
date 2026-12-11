import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/phone_rtk_controller.dart';
import 'package:geoform_app/widgets/gnss/phone_rtk_switch.dart';

void main() {
  late ValueNotifier<bool> enabled;
  late ValueNotifier<PhoneRtkStatus> status;
  late List<bool> changes;
  var recording = 0;
  var capturing = false;
  setUp(() {
    enabled = ValueNotifier(true);
    status = ValueNotifier(const PhoneRtkStatus(state: PhoneRtkState.running));
    changes = [];
    recording = 0;
    capturing = false;
  });

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: PhoneRtkSwitch(
      enabled: enabled,
      status: status,
      isCapturing: () => capturing,
      recordingSessions: () => recording,
      onChanged: (on) async {
        changes.add(on);
        enabled.value = on;
      },
    ))));
  }

  testWidgets('bisa dimatikan dan dinyalakan lagi', (t) async {
    await open(t);
    expect(find.text('Phone RTK on · uses battery'), findsOneWidget);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(changes, [false]);
    expect(find.text('Phone RTK off · phone GPS'), findsOneWidget);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(changes, [false, true]);
    expect(t.takeException(), isNull);
  });

  testWidgets('On tetapi mesin berhenti karena galat: bisa dicoba lagi', (t) async {
    status.value = const PhoneRtkStatus(state: PhoneRtkState.error, message: 'x');
    await open(t);
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(changes, [true]);
    expect(t.takeException(), isNull);
  });

  testWidgets('belum masuk akun: disebut, tanpa Try again', (t) async {
    status.value = const PhoneRtkStatus(needsAccount: true);
    await open(t);
    expect(find.text('Phone RTK needs an NTRIP account'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('tracking merekam dari Phone RTK: ditanya dulu', (t) async {
    recording = 1;
    await open(t);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(find.textContaining('no new points'), findsOneWidget);
    await t.tap(find.text('Keep on'));
    await t.pumpAndSettle();
    expect(changes, isEmpty);
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    await t.tap(find.text('Turn off'));
    await t.pumpAndSettle();
    expect(changes, [false]);
  });

  testWidgets('titik sedang dirata-rata: ditolak dengan alasan', (t) async {
    capturing = true;
    await open(t);
    await t.tap(find.byType(Switch));
    await t.pump();
    expect(changes, isEmpty);
    expect(find.textContaining('being averaged'), findsOneWidget);
  });
}
