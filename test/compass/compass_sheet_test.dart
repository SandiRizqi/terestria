import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/compass/compass_controller.dart';
import 'package:geoform_app/widgets/compass/compass_sheet.dart';

import 'support/fakes.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K3: sheet kompas dari peta, isi sama dengan layar menu.

void main() {
  testWidgets('the sheet shows the compass and stops the sensors when closed', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final heading = FakeHeadingSource();
    final motion = FakeMotionSource();
    final c = CompassController(
        heading: heading, motion: motion, position: FakePositionSource(), minInterval: Duration.zero);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(onPressed: () => showCompassSheet(context, controller: c), child: const Text('open')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    heading.emit(120);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('120°'), findsOneWidget);
    expect(heading.hasListener, isTrue);

    await tester.tapAt(const Offset(195, 40)); // di luar sheet
    await tester.pumpAndSettle();
    expect(find.text('120°'), findsNothing);
    expect(heading.hasListener, isFalse);
    expect(motion.hasListeners, isFalse);
    c.dispose();
  });

  test('the collection and navigation maps open the compass sheet', () {
    for (final path in [
      'lib/screens/data_collection/data_collection_screen.dart',
      'lib/screens/navigation/navigation_screen.dart',
    ]) {
      final src = File(path).readAsStringSync();
      expect(src.contains('CompassMapButton('), isTrue, reason: path);
    }
    expect(File('lib/widgets/map/map_buttons.dart').readAsStringSync(),
        contains('showCompassSheet(context)'));
  });

  // tasks/spec-locimap-port.md P1 K4/K5: dari layar collect, record di peta bisa jadi tujuan dan
  // azimuth terkunci masuk ke isian record yang sedang dibuat.
  test('the collection map wires record targets and form filling into the sheet', () {
    final src = File('lib/screens/data_collection/data_collection_screen.dart').readAsStringSync();
    expect(src.contains('CompassTargetStore.current.value = target'), isTrue);
    expect(src.contains('form: CompassFormTarget('), isTrue);
    expect(src.contains('if (_pickingCompassTarget)'), isTrue);
  });
}
