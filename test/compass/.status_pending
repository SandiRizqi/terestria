import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/compass/compass_screen.dart';
import 'package:geoform_app/services/compass/compass_controller.dart';
import 'package:geoform_app/services/compass/compass_state.dart';
import 'package:geoform_app/services/compass/compass_status.dart';
import 'package:geoform_app/services/compass/motion_source.dart';

import 'support/fakes.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K1/K3: kalibrasi dan gangguan magnet.

final _t0 = DateTime(2026, 11, 19, 12);

CompassStatus _status({
  bool silent = false,
  Duration sinceStart = const Duration(seconds: 1),
  Duration? sinceHeading = Duration.zero,
  double? accuracy = 15,
  double? fieldUt,
  double? expectedUt,
}) =>
    compassStatus(
      available: true,
      silentWhenUncalibrated: silent,
      now: _t0.add(sinceStart),
      startedAt: _t0,
      lastHeadingAt: sinceHeading == null ? null : _t0.add(sinceStart).subtract(sinceHeading),
      accuracy: accuracy,
      fieldUt: fieldUt,
      expectedUt: expectedUt,
    );

void main() {
  group('Android', () {
    test('accuracy 15 or 30 is fine, 45 or unknown needs calibration', () {
      expect(_status(accuracy: 15), CompassStatus.ok);
      expect(_status(accuracy: 30), CompassStatus.ok);
      expect(_status(accuracy: 45), CompassStatus.needsCalibration);
      expect(_status(accuracy: null), CompassStatus.needsCalibration);
    });

    test('no reading yet is not a calibration problem', () {
      expect(_status(sinceHeading: null, sinceStart: const Duration(seconds: 10)), CompassStatus.ok);
    });
  });

  group('iOS', () {
    test('silence for 3 seconds after opening means it needs calibration', () {
      expect(_status(silent: true, sinceHeading: null, sinceStart: const Duration(seconds: 2)), CompassStatus.ok);
      expect(_status(silent: true, sinceHeading: null, sinceStart: const Duration(seconds: 4)),
          CompassStatus.needsCalibration);
      expect(_status(silent: true, sinceStart: const Duration(seconds: 10), sinceHeading: const Duration(seconds: 4)),
          CompassStatus.needsCalibration);
    });

    test('accuracy worse than 30° needs calibration', () {
      expect(_status(silent: true, accuracy: 25), CompassStatus.ok);
      expect(_status(silent: true, accuracy: 35), CompassStatus.needsCalibration);
    });
  });

  test('interference: more than 25% off the WMM field, or outside 25–65 µT without a position', () {
    expect(isInterference(44, expectedUt: 42), isFalse);
    expect(isInterference(60, expectedUt: 42), isTrue);
    expect(isInterference(30, expectedUt: 42), isTrue);
    expect(isInterference(50), isFalse);
    expect(isInterference(90), isTrue);
    expect(isInterference(10), isTrue);
    expect(_status(fieldUt: 120), CompassStatus.interference);
  });

  test('calibration outranks interference', () {
    expect(_status(accuracy: 45, fieldUt: 120), CompassStatus.needsCalibration);
  });

  testWidgets('banners appear at once and leave after 2 seconds of good readings', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final heading = FakeHeadingSource();
    final motion = FakeMotionSource();
    var now = DateTime(2026, 11, 19, 12);
    final c = CompassController(
        heading: heading,
        motion: motion,
        position: FakePositionSource(),
        minInterval: Duration.zero,
        clock: () => now);
    await tester.pumpWidget(MaterialApp(home: CompassScreen(controller: c, awake: FakeAwake())));
    await tester.pump();

    heading.emit(10, accuracy: 45);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('figure 8'), findsOneWidget);

    heading.emit(10, accuracy: 15);
    now = now.add(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.textContaining('figure 8'), findsOneWidget, reason: 'held for 2 seconds');
    now = now.add(const Duration(seconds: 2));
    heading.emit(10, accuracy: 15);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('figure 8'), findsNothing);

    motion.magCtl.add(const Vec3(80, 60, 20));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Magnetic interference'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(motion.hasListeners, isFalse);
    c.dispose();
  });

  testWidgets('a simulated location is pointed out', (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final positions = FakePositionSource();
    final c = CompassController(
        heading: FakeHeadingSource(), motion: FakeMotionSource(), position: positions, minInterval: Duration.zero);
    await tester.pumpWidget(MaterialApp(home: CompassScreen(controller: c, awake: FakeAwake())));
    positions.phoneCtl.add(fix(mocked: true));
    await tester.pump();
    await tester.pump();
    expect(find.text('Location is simulated'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
