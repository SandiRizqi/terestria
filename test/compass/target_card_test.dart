import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/compass/compass_screen.dart';
import 'package:geoform_app/services/compass/compass_controller.dart';
import 'package:geoform_app/services/compass/compass_target.dart';
import 'package:geoform_app/widgets/compass/compass_dial.dart';
import 'package:geoform_app/widgets/compass/compass_panel.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K4: tujuan dari koordinat (layar menu) dan record (sheet peta).

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'compass_north_reference': 'magnetic'});
    CompassTargetStore.current.value = null;
  });

  Future<(FakeHeadingSource, FakePositionSource, CompassController)> open(WidgetTester tester,
      {Future<bool> Function(String)? recordExists}) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final heading = FakeHeadingSource();
    final positions = FakePositionSource();
    final c = CompassController(
        heading: heading, motion: FakeMotionSource(), position: positions, minInterval: Duration.zero);
    await tester.pumpWidget(MaterialApp(
      home: recordExists == null
          ? CompassScreen(controller: c, awake: FakeAwake())
          : Scaffold(body: CompassPanel(controller: c, recordExists: recordExists)),
    ));
    await tester.pump();
    return (heading, positions, c);
  }

  testWidgets('typing a target in degrees and minutes shows distance, bearing and a turn hint', (tester) async {
    final (heading, positions, c) = await open(tester);
    heading.emit(0);
    positions.phoneCtl.add(fix(lat: -6.3, lon: 106.7));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Set target'));
    await tester.pumpAndSettle();
    expect(find.text('Pick a record on the map'), findsNothing, reason: 'no map on the menu screen');
    await tester.tap(find.text('Enter coordinates'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Latitude'), 'S 6° 18′');
    await tester.enterText(find.widgetWithText(TextField, 'Longitude'), 'E 106° 42.6′');
    await tester.tap(find.widgetWithText(FilledButton, 'Set target'));
    await tester.pumpAndSettle();

    // Tepat di timur, 0,01° bujur di −6,3° ≈ 1,1 km; magnetik = sejati − deklinasi.
    final card = find.textContaining(' m · ');
    expect(card, findsOneWidget);
    final text = tester.widget<Text>(card).data!;
    expect(text, matches(RegExp(r'^110\d\.\d\d m · 89° · Turn 89° right$')));
    expect(tester.widget<CompassDial>(find.byType(CompassDial)).target, closeTo(89.35, 0.1));

    await tester.tap(find.byTooltip('Clear target'));
    await tester.pump();
    expect(find.text('Set target'), findsOneWidget);
    expect(CompassTargetStore.current.value, isNull);
    c.dispose();
  });

  testWidgets('without a GPS fix the distance and bearing are NA and no needle is drawn', (tester) async {
    CompassTargetStore.current.value = const CompassTarget(label: 'Patok 12', points: [LatLng(-6.3, 106.71)]);
    final (heading, _, c) = await open(tester);
    heading.emit(0);
    await tester.pump();
    await tester.pump();
    expect(find.text('Patok 12'), findsOneWidget);
    expect(find.text('Distance NA · Bearing NA'), findsOneWidget);
    expect(tester.widget<CompassDial>(find.byType(CompassDial)).target, isNull);
    c.dispose();
  });

  testWidgets('a target whose record was deleted is cleared with a message', (tester) async {
    CompassTargetStore.current.value =
        const CompassTarget(label: 'Blok C', points: [LatLng(-6.3, 106.71)], recordId: 'gone');
    final (_, _, c) = await open(tester, recordExists: (_) async => false);
    await tester.pump();
    await tester.pump();
    expect(CompassTargetStore.current.value, isNull);
    expect(find.text('The target record was deleted. Target cleared.'), findsOneWidget);
    c.dispose();
  });
}
