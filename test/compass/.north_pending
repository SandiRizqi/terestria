import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/compass/compass_screen.dart';
import 'package:geoform_app/services/compass/compass_controller.dart';
import 'package:geoform_app/services/compass/compass_state.dart';
import 'package:geoform_app/services/compass/wmm.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K1/K3: utara sejati dari deklinasi WMM di posisi GPS.

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final jakartaDecl = Wmm.instance.at(-6.301483, 106.731317, decimalYear: decimalYear(DateTime.now())).declination;

  test('Android: true north appears once the position gives the declination', () async {
    final heading = FakeHeadingSource();
    final positions = FakePositionSource();
    final c = CompassController(motion: FakeMotionSource(), heading: heading, position: positions, minInterval: Duration.zero)..start();
    heading.emit(65);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.trueHeading, isNull);
    expect(c.state.declination, isNull);

    positions.phoneCtl.add(fix());
    await Future<void>.delayed(Duration.zero);
    expect(c.state.declination, closeTo(jakartaDecl, 1e-3));
    expect(c.state.trueHeading, closeTo(65 + jakartaDecl, 1e-3));
    expect(c.state.azimuthReference, NorthReference.trueNorth);
    c.dispose();
  });

  test('iOS: magnetic north appears once the declination is known', () async {
    final heading = FakeHeadingSource(isTrueNorth: true);
    final positions = FakePositionSource();
    final c = CompassController(motion: FakeMotionSource(), heading: heading, position: positions, minInterval: Duration.zero)..start();
    c.setNorth(NorthReference.magnetic);
    heading.emit(65);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.azimuthReference, NorthReference.trueNorth, reason: 'falls back until declination is known');
    positions.phoneCtl.add(fix());
    await Future<void>.delayed(Duration.zero);
    expect(c.state.azimuthReference, NorthReference.magnetic);
    expect(c.state.magnetic, closeTo(65 - jakartaDecl, 1e-3));
    c.dispose();
  });

  test('the declination is recomputed only after moving more than 10 km', () async {
    final positions = FakePositionSource();
    final c = CompassController(motion: FakeMotionSource(), heading: FakeHeadingSource(), position: positions, minInterval: Duration.zero)..start();
    positions.phoneCtl.add(fix());
    await Future<void>.delayed(Duration.zero);
    final first = c.expectedField;
    positions.phoneCtl.add(fix(lat: -6.35));
    await Future<void>.delayed(Duration.zero);
    expect(c.expectedField, same(first));
    positions.phoneCtl.add(fix(lat: -7.0));
    await Future<void>.delayed(Duration.zero);
    expect(c.expectedField, isNot(same(first)));
    c.dispose();
  });

  testWidgets('the north toggle switches, explains a missing fix, and is remembered', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final heading = FakeHeadingSource();
    final positions = FakePositionSource();
    final c = CompassController(motion: FakeMotionSource(), heading: heading, position: positions, minInterval: Duration.zero);
    await tester.pumpWidget(MaterialApp(home: CompassScreen(controller: c, awake: FakeAwake())));
    await tester.pump();
    heading.emit(65);
    await tester.pump();
    await tester.pump();
    expect(find.text('True north needs a GPS fix'), findsOneWidget);
    expect(find.text('Magnetic north'), findsOneWidget, reason: 'dial label while waiting');

    positions.phoneCtl.add(fix());
    await tester.pump();
    await tester.pump();
    expect(find.text('True north needs a GPS fix'), findsNothing);
    expect(find.text('${jakartaDecl.abs().toStringAsFixed(1)}° ${jakartaDecl >= 0 ? 'E' : 'W'}'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'True north'));
    await tester.pump();
    expect(find.widgetWithText(OutlinedButton, 'Magnetic north'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString('compass_north_reference'), 'magnetic');
    c.dispose();
  });
}
