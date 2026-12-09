import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geoform_app/screens/compass/compass_screen.dart';
import 'package:geoform_app/services/compass/compass_controller.dart';
import 'package:geoform_app/services/compass/position_readout.dart';

import 'support/fakes.dart';

/// Label semantik ubin angka, juga yang di luar layar.
Finder _label(String label) =>
    find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);

Future<void> _pump(WidgetTester tester, CompassController c, FakeAwake awake) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: CompassScreen(controller: c, awake: awake)));
  await tester.pump();
}

void main() {
  testWidgets('shows the azimuth from the sensor and NA before the first reading', (tester) async {
    final source = FakeHeadingSource();
    final c = CompassController(motion: FakeMotionSource(), position: FakePositionSource(), heading: source, minInterval: Duration.zero);
    await _pump(tester, c, FakeAwake());

    expect(find.bySemanticsLabel('Azimuth not available'), findsOneWidget);
    source.emit(65);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('65°'), findsOneWidget);
    expect(find.text('Magnetic north'), findsOneWidget);
    c.dispose();
  });

  testWidgets('without a compass sensor the dial is replaced by a notice', (tester) async {
    final c = CompassController(motion: FakeMotionSource(), position: FakePositionSource(), heading: FakeHeadingSource(available: false));
    await _pump(tester, c, FakeAwake());
    expect(find.text('This phone has no compass sensor'), findsOneWidget);
    c.dispose();
  });

  testWidgets('closing the screen stops the sensor and releases only its own wakelock', (tester) async {
    final source = FakeHeadingSource();
    final c = CompassController(motion: FakeMotionSource(), position: FakePositionSource(), heading: source);
    final awake = FakeAwake();
    await _pump(tester, c, awake);
    expect(awake.on, isTrue);
    expect(source.hasListener, isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(source.hasListener, isFalse);
    expect(awake.on, isFalse);
    c.dispose();
  });

  testWidgets('a wakelock already held by tracking stays on after closing', (tester) async {
    final c = CompassController(motion: FakeMotionSource(), position: FakePositionSource(), heading: FakeHeadingSource());
    final awake = FakeAwake(on: true);
    await _pump(tester, c, awake);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(awake.on, isTrue);
    expect(awake.calls, isEmpty);
    c.dispose();
  });

  testWidgets('position readouts show values, NA, the source and a stale fix', (tester) async {
    final positions = FakePositionSource();
    final c = CompassController(motion: FakeMotionSource(), heading: FakeHeadingSource(), position: positions, minInterval: Duration.zero);
    await _pump(tester, c, FakeAwake());

    expect(find.text('NA'), findsWidgets);
    positions.phoneCtl.add(fix(speedMps: null, ver: null, floor: null));
    await tester.pump();
    await tester.pump();
    expect(find.text('-6.301483'), findsOneWidget);
    expect(find.text('106.731317'), findsOneWidget);
    expect(find.textContaining('Phone GPS'), findsOneWidget);
    expect(_label('Hor. accuracy 9.3 m'), findsOneWidget);
    expect(_label('Speed not available'), findsOneWidget);
    expect(_label('Ver. accuracy not available'), findsOneWidget);
    expect(_label('Altitude 31 m'), findsOneWidget);

    positions.phoneCtl.add(fix(time: DateTime.now().subtract(const Duration(seconds: 40))));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Last fix 40 s ago'), findsOneWidget);
    c.dispose();
  });

  testWidgets('a location problem is explained instead of numbers', (tester) async {
    final positions = FakePositionSource();
    final c = CompassController(motion: FakeMotionSource(), heading: FakeHeadingSource(), position: positions, minInterval: Duration.zero);
    await _pump(tester, c, FakeAwake());
    positions.phoneCtl.addError(const PositionProblem('Allow location access to see your position'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Allow location access'), findsOneWidget);
    c.dispose();
  });

  testWidgets('tapping the coordinates cycles the format and remembers it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final positions = FakePositionSource();
    final c = CompassController(motion: FakeMotionSource(), heading: FakeHeadingSource(), position: positions, minInterval: Duration.zero);
    await _pump(tester, c, FakeAwake());
    positions.phoneCtl.add(fix());
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('-6.301483'));
    await tester.pump();
    expect(find.text('S 6° 18.089′'), findsOneWidget);
    await tester.tap(find.text('S 6° 18.089′'));
    await tester.pump();
    expect(find.text('S 6° 18′ 05.3″'), findsOneWidget);
    await tester.tap(find.text('S 6° 18′ 05.3″'));
    await tester.pump();
    expect(find.text('48M'), findsOneWidget);
    expect(find.text('9303151'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('compass_coordinate_style'), 'utm');
    c.dispose();
  });

  testWidgets('the remembered format is used when the compass opens', (tester) async {
    SharedPreferences.setMockInitialValues({'compass_coordinate_style': 'degreesMinutes'});
    final positions = FakePositionSource();
    final c = CompassController(motion: FakeMotionSource(), heading: FakeHeadingSource(), position: positions, minInterval: Duration.zero);
    await _pump(tester, c, FakeAwake());
    positions.phoneCtl.add(fix());
    await tester.pump();
    await tester.pump();
    expect(find.text('E 106° 43.879′'), findsOneWidget);
    c.dispose();
  });
}
