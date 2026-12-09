import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/services/compass/compass_controller.dart';
import 'package:geoform_app/services/compass/motion_source.dart';
import 'package:geoform_app/widgets/compass/compass_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K6: tab Tilt.

Vec3 _pitched(double deg) =>
    Vec3(0, 9.81 * math.sin(deg * math.pi / 180), 9.81 * math.cos(deg * math.pi / 180));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(FakeMotionSource, CompassController)> open(WidgetTester tester, {CompassFormTarget? form}) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final motion = FakeMotionSource();
    final c = CompassController(
        heading: FakeHeadingSource(), motion: motion, position: FakePositionSource(), minInterval: Duration.zero);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CompassPanel(controller: c, form: form))));
    await tester.pump();
    return (motion, c);
  }

  Future<void> feed(WidgetTester tester, FakeMotionSource motion, double deg) async {
    // Penghalusan: beberapa sampel yang sama sampai stabil.
    for (var i = 0; i < 60; i++) {
      motion.accCtl.add(_pitched(deg));
    }
    await tester.pump();
    await tester.pump();
  }

  testWidgets('shows the slope angle and percent, locks and fills a form field', (tester) async {
    final written = <String, Object>{};
    final (motion, c) = await open(tester,
        form: CompassFormTarget(
          projectId: 'p1',
          fields: [FormFieldModel(id: 'a', label: 'Kemiringan', type: FieldType.decimal)],
          onValue: (f, v) => written[f.label] = v,
        ));
    await tester.tap(find.text('Tilt'));
    await tester.pump();
    await feed(tester, motion, 12.5);
    expect(find.text('12.5°'), findsOneWidget);
    expect(find.text('Slope 22%'), findsOneWidget);

    await tester.tap(find.text('Lock tilt'));
    await tester.pump();
    expect(find.text('12.5° (22%)'), findsOneWidget);
    await tester.tap(find.text('Use in form'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kemiringan'));
    await tester.pumpAndSettle();
    expect(written, {'Kemiringan': 12.5});
    c.dispose();
  });

  testWidgets('set zero removes a tilted case and is remembered; reset clears it', (tester) async {
    final (motion, c) = await open(tester);
    await tester.tap(find.text('Tilt'));
    await tester.pump();
    await feed(tester, motion, 2);
    await tester.tap(find.text('Set zero'));
    await tester.pump();
    expect(find.text('0.0°'), findsOneWidget);
    final saved = double.parse((await SharedPreferences.getInstance()).getString('compass_tilt_zero')!);
    expect(saved, closeTo(2, 0.01));

    await tester.tap(find.text('Reset zero'));
    await tester.pump();
    expect(find.text('2.0°'), findsOneWidget);
    c.dispose();
  });

  testWidgets('without an accelerometer the Tilt tab is hidden', (tester) async {
    final (motion, c) = await open(tester);
    expect(find.text('Tilt'), findsOneWidget);
    motion.accCtl.addError(Exception('NO_SENSOR'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Tilt'), findsNothing);
    c.dispose();
  });
}
