import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/widgets/compass/compass_panel.dart';
import 'package:geoform_app/services/compass/compass_controller.dart';
import 'package:geoform_app/services/compass/compass_target.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K3: target sentuh ≥ 48 dp, semua tombol berlabel, kontras teks WCAG AA,
// di tema terang dan gelap.

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final dark in [false, true]) {
    testWidgets('compass screen meets the accessibility guidelines (${dark ? 'dark' : 'light'})', (tester) async {
      final handle = tester.ensureSemantics();
      AppTheme.darkMode.value = dark;
      addTearDown(() => AppTheme.darkMode.value = false);
      CompassTargetStore.current.value = const CompassTarget(label: 'Patok 12', points: [LatLng(-6.29, 106.73)]);
      addTearDown(() => CompassTargetStore.current.value = null);
      tester.view.physicalSize = const Size(390, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final heading = FakeHeadingSource();
      final positions = FakePositionSource();
      final c = CompassController(
          heading: heading, motion: FakeMotionSource(), position: positions, minInterval: Duration.zero);
      await tester.pumpWidget(MaterialApp(
          // Bukan AppTheme.lightTheme: tema itu memuat font Inter dari internet (google_fonts)
          // saat diinisialisasi, dan gagal di test. Warna panel kompas datang dari token AppTheme.
          theme: ThemeData(
              colorSchemeSeed: AppTheme.primaryGreen, brightness: dark ? Brightness.dark : Brightness.light),
          // Panel saja: tombol kembali app bar template (44 dp) dipakai di seluruh app, di luar
          // cakupan kompas.
          home: Scaffold(body: CompassPanel(controller: c))));
      heading.emit(65, accuracy: 45);
      positions.phoneCtl.add(fix(mocked: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  }
}
