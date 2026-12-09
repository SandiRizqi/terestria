import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/screens/compass/compass_screen.dart';
import 'package:geoform_app/services/compass/compass_controller.dart';
import 'package:geoform_app/services/compass/compass_state.dart';
import 'package:geoform_app/widgets/compass/azimuth_lock_bar.dart';
import 'package:geoform_app/widgets/compass/compass_dial.dart';
import 'package:geoform_app/widgets/compass/compass_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K5: kunci, salin, isi ke form.

final _at = DateTime(2026, 11, 19, 22, 56);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'compass_north_reference': 'magnetic'}));

  test('copy text and form values', () {
    final r = LockedReading(azimuth: 64.6, reference: NorthReference.trueNorth, at: _at, accuracy: 15);
    expect(r.text, '65° true (±15°) 2026-11-19 22:56');
    expect(formValueFor(FieldType.number, r), 65);
    expect(formValueFor(FieldType.decimal, r), 64.6);
    expect(formValueFor(FieldType.text, r), r.text);
    final bad = LockedReading(azimuth: 359.7, reference: NorthReference.magnetic, at: _at, calibrated: false);
    expect(bad.text, '0° magnetic 2026-11-19 22:56 (compass not calibrated)');
  });

  test('only number, decimal and text fields can hold an azimuth', () {
    expect(canHoldAzimuth(FormFieldModel(id: 'a', label: 'A', type: FieldType.decimal)), isTrue);
    expect(canHoldAzimuth(FormFieldModel(id: 'b', label: 'B', type: FieldType.photo)), isFalse);
    expect(canHoldAzimuth(FormFieldModel(id: 'c', label: 'C', type: FieldType.dropdown)), isFalse);
  });

  Future<(FakeHeadingSource, CompassController)> open(WidgetTester tester, {CompassFormTarget? form}) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final heading = FakeHeadingSource();
    final c = CompassController(
        heading: heading, motion: FakeMotionSource(), position: FakePositionSource(), minInterval: Duration.zero);
    await tester.pumpWidget(MaterialApp(
      home: form == null
          ? CompassScreen(controller: c, awake: FakeAwake())
          : Scaffold(body: CompassPanel(controller: c, form: form, clock: () => _at)),
    ));
    await tester.pump();
    heading.emit(65);
    await tester.pump();
    await tester.pump();
    return (heading, c);
  }

  testWidgets('lock freezes the number while the dial keeps moving; copy puts it on the clipboard', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    final (heading, c) = await open(tester);
    expect(find.text('Use in form'), findsNothing);

    await tester.tap(find.text('Lock azimuth'));
    await tester.pump();
    heading.emit(100);
    await tester.pump();
    await tester.pump();
    expect(tester.widget<CompassDial>(find.byType(CompassDial)).azimuth, greaterThan(70),
        reason: 'dial keeps moving (smoothed toward 100°)');
    expect(find.textContaining('65° magnetic'), findsOneWidget, reason: 'locked value stays');
    expect(find.text('Use in form'), findsNothing, reason: 'no project on the menu screen');

    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(copied, startsWith('65° magnetic (±15°)'));

    await tester.tap(find.text('Unlock'));
    await tester.pump();
    expect(find.text('Lock azimuth'), findsOneWidget);
    c.dispose();
  });

  testWidgets('use in form writes the value to the chosen field and remembers it', (tester) async {
    final written = <String, Object>{};
    final form = CompassFormTarget(
      projectId: 'p1',
      fields: [
        FormFieldModel(id: 'a', label: 'Arah lereng', type: FieldType.number),
        FormFieldModel(id: 'b', label: 'Foto', type: FieldType.photo),
        FormFieldModel(id: 'c', label: 'Catatan', type: FieldType.text),
      ],
      onValue: (f, v) => written[f.label] = v,
    );
    final (_, c) = await open(tester, form: form);
    await tester.tap(find.text('Lock azimuth'));
    await tester.pump();
    await tester.tap(find.text('Use in form'));
    await tester.pumpAndSettle();
    expect(find.text('Foto'), findsNothing, reason: 'photo fields cannot hold an azimuth');
    await tester.tap(find.text('Arah lereng'));
    await tester.pumpAndSettle();

    expect(written, {'Arah lereng': 65});
    expect(find.text('Saved to "Arah lereng"'), findsOneWidget);
    expect((await SharedPreferences.getInstance()).getString('compass_field_p1'), 'Arah lereng');
    c.dispose();
  });
}
