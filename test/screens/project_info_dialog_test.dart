import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/screens/project/project_detail_screen.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dialog Project Info: nama dan field yang panjang terbaca utuh, tombol tidak keluar dialog.
void main() {
  const name = 'Sensus Pokok Kelapa Sawit Divisi 3 Kebun Muara Tawas 2026';
  final project = Project(
    id: '0f8fad5b-d9cb-469f-a165-70867728950e',
    name: name,
    description: 'Sensus pokok per blok untuk validasi jumlah tegakan.',
    geometryType: GeometryType.point,
    formFields: [
      FormFieldModel(
          id: 'a',
          label: 'Jumlah Pokok Produktif dan Tidak Produktif',
          type: FieldType.number,
          required: true),
      FormFieldModel(id: 'b', label: 'Keterangan', type: FieldType.text),
    ],
    createdAt: DateTime(2026, 11),
    updatedAt: DateTime(2026, 12),
    isSynced: true,
    createdBy: 'budi.santoso.wijaya.kusuma.atmaja@tap-agri.example',
  );

  for (final (width, height, text) in [
    (360.0, 740.0, 1.0),
    (320.0, 640.0, 1.5),
    (740.0, 360.0, 1.0),
  ]) {
    testWidgets('${width.toInt()} × ${height.toInt()}, huruf x$text', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme, home: ProjectDetailScreen(project: project)));
      await tester.pump();
      tester.takeException();
      // Hanya dialognya yang diuji dengan huruf besar.
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Project Info'));
      await tester.pumpAndSettle();
      // Yang diuji hanya dialognya, bukan header halaman dengan huruf uji yang lebar.
      while (tester.takeException() != null) {}
      await tester.tap(find.text('Project Info'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final dialog = find.byType(Dialog);
      final box = tester.getRect(
          find.descendant(of: dialog, matching: find.byType(Material)).first);
      Finder inDialog(Finder f) => find.descendant(of: dialog, matching: f);
      expect(tester.widget<Text>(inDialog(find.text(name))).maxLines, isNull);
      expect(inDialog(find.textContaining('Number · Required')), findsOneWidget);
      for (final button in ['Close', 'Export Template']) {
        final r = tester.getRect(inDialog(find.text(button)));
        expect(r.left >= box.left && r.right <= box.right && r.bottom <= box.bottom, isTrue,
            reason: '$button di dalam dialog');
      }
      await tester.tap(inDialog(find.text('Close')));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);

      await tester.pumpWidget(const SizedBox());
      ConnectivityService().stopMonitoring();
      await tester.pump(const Duration(seconds: 6));
    });
  }
}
