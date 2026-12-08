import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/location/gnss_status_screen.dart';
import 'package:geoform_app/services/gps/gnss_status_model.dart';
import 'package:geoform_app/services/gps/raw_gnss_capability.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';

GnssSnapshot sample() => GnssSnapshot.fromEvent({
      't': 1000,
      'sats': [
        for (var i = 1; i <= 12; i++)
          {
            'sys': ['GPS', 'GAL', 'BDS', 'GLO'][i % 4],
            'prn': i,
            'az': i * 30.0,
            'el': 10.0 + i * 6,
            'used': i.isEven,
            'hasEph': true,
            'signals': [
              {'band': 'L1', 'cn0': 18.0 + i * 2, 'adrValid': true, 'lockSec': i * 3.0},
              if (i % 3 == 0)
                {'band': 'L5', 'cn0': 30.0, 'adrValid': true, 'cycleSlip': i == 6},
            ],
          }
      ],
    });

void use360(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<StreamController<GnssSnapshot>> pump(WidgetTester tester,
    {Future<RawGnssCheck> Function()? onCheck}) async {
  final ctrl = StreamController<GnssSnapshot>();
  addTearDown(ctrl.close);
  await tester.pumpWidget(MaterialApp(
    home: GnssStatusScreen(
      snapshots: ctrl.stream,
      onCheck: onCheck ?? () async => throw const RawGnssException('X', 'x'),
    ),
  ));
  ctrl.add(sample());
  await tester.pump();
  return ctrl;
}

void main() {
  testWidgets('ringkasan used/tracked/dual-freq tampil', (tester) async {
    use360(tester);
    await pump(tester);
    expect(find.text('6'), findsWidgets); // used
    expect(find.text('12'), findsWidgets); // tracked
    expect(find.text('4'), findsWidgets); // dual-freq (i = 3,6,9,12)
    expect(tester.takeException(), isNull);
  });

  testWidgets('semua tab tampil di 360 dp tanpa overflow', (tester) async {
    use360(tester);
    await pump(tester);
    for (final tab in ['Solution', 'Sky', 'Signal', 'Satellites', 'Base']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'tab $tab');
    }
  });

  testWidgets('tab Signal: bar per band, label satelit RINEX', (tester) async {
    use360(tester);
    await pump(tester);
    await tester.tap(find.text('Signal'));
    await tester.pumpAndSettle();
    expect(find.text('G04'), findsOneWidget);
    expect(find.text('L5'), findsWidgets);
  });

  testWidgets('filter konstelasi menyaring tabel', (tester) async {
    use360(tester);
    await pump(tester);
    await tester.tap(find.text('Satellites'));
    await tester.pumpAndSettle();
    expect(find.text('E01'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'GPS'));
    await tester.pumpAndSettle();
    expect(find.text('E01'), findsNothing);
    expect(find.text('G04'), findsOneWidget);
  });

  testWidgets('tab Base: cek HP menampilkan alasan penolakan', (tester) async {
    use360(tester);
    await pump(tester,
        onCheck: () async => RawGnssCheck(
              const RawGnssCapabilities(
                  api: 33,
                  hasRawMeasurements: true,
                  hasCarrierPhase: false,
                  adrValidRatio: 0,
                  hasL5: false,
                  constellations: ['GPS'],
                  epochs: 10),
              evaluateRawGnss(
                  const RawGnssCapabilities(
                      api: 33,
                      hasRawMeasurements: true,
                      hasCarrierPhase: false,
                      adrValidRatio: 0,
                      hasL5: false,
                      constellations: ['GPS'],
                      epochs: 10),
                  isAndroid: true),
              DateTime(2026),
            ));
    await tester.tap(find.text('Base'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check this phone'));
    await tester.pumpAndSettle();
    expect(find.textContaining('does not report carrier phase'), findsOneWidget);
    expect(find.text('Check again'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('error stream tampil sebagai pesan', (tester) async {
    use360(tester);
    final ctrl = await pump(tester);
    ctrl.addError(const RawGnssException('PERMISSION', 'Precise location permission is required'));
    await tester.pump();
    expect(find.text('Precise location permission is required'), findsOneWidget);
  });
}
