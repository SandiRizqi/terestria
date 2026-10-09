import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/basemap_model.dart';
import 'package:geoform_app/screens/basemap/basemap_management_screen.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/widgets/basemap/basemap_list_item.dart';
import 'package:geoform_app/widgets/common/template_parts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Kartu & layar daftar basemap (template "Basemaps"): aktif bergaris hijau
/// + "Active"; GeoPDF diproses → persen + progres (tak bisa dipilih); gagal
/// → "Failed"; ⋮ Edit hanya untuk TMS, Delete untuk non-bawaan.

Basemap _tms() => Basemap(
      id: 't1',
      name: 'Estate drone mosaic',
      type: BasemapType.custom,
      urlTemplate: 'https://tiles.example.com/{z}/{x}/{y}.png',
      minZoom: 3,
      maxZoom: 20,
    );

Basemap _pdf(PdfProcessingStatus status,
        {double? progress, String? message}) =>
    Basemap(
      id: 'p1',
      name: 'Block C field map',
      type: BasemapType.pdf,
      urlTemplate: '',
      pdfStatus: status,
      processingProgress: progress,
      processingMessage: message,
    );

Future<void> _pumpItem(WidgetTester tester, Basemap basemap,
    {bool selected = false,
    VoidCallback? onTap,
    VoidCallback? onEdit,
    VoidCallback? onDelete}) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: BasemapListItem(
          basemap: basemap,
          isSelected: selected,
          onTap: onTap ?? () {},
          onEdit: onEdit,
          onDelete: onDelete,
        ),
      ),
    ),
  ));
}

void main() {
  group('kartu basemap', () {
    testWidgets('aktif: garis hijau + "Active", tanpa menu', (tester) async {
      await _pumpItem(tester, _tms(), selected: true, onDelete: () {});
      expect(find.text('Active'), findsOneWidget);
      expect(tester.widget<TemplateCard>(find.byType(TemplateCard)).selected,
          isTrue);
      expect(find.byIcon(Icons.more_vert), findsNothing);
    });

    testWidgets('TMS: tipe · zoom, URL, ⋮ Edit & Delete', (tester) async {
      var edits = 0;
      await _pumpItem(tester, _tms(),
          onEdit: () => edits++, onDelete: () {});
      expect(find.text('Custom TMS · zoom 3–20'), findsOneWidget);
      expect(find.text('https://tiles.example.com/{z}/{x}/{y}.png'),
          findsOneWidget);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('Delete'), findsOneWidget);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(edits, 1);
    });

    testWidgets('GeoPDF diproses: persen + progres + pesan; tak bisa dipilih',
        (tester) async {
      var taps = 0;
      await _pumpItem(
        tester,
        _pdf(PdfProcessingStatus.processing,
            progress: 0.64, message: 'Rendering tiles...'),
        onTap: () => taps++,
        onDelete: () {},
      );
      expect(find.text('64%'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('Rendering tiles...'), findsOneWidget);
      await tester.tap(find.text('Block C field map'));
      expect(taps, 0);
    });

    testWidgets('GeoPDF gagal: "Failed" + pesan; menu hanya Delete',
        (tester) async {
      await _pumpItem(
        tester,
        _pdf(PdfProcessingStatus.failed,
            progress: -1, message: 'Processing failed. Bad file'),
        onDelete: () {},
      );
      expect(find.text('Failed'), findsOneWidget);
      expect(find.text('Processing failed. Bad file'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Edit'), findsNothing);
    });

    testWidgets('bawaan: tanpa menu; ketuk = pilih', (tester) async {
      var taps = 0;
      await _pumpItem(tester, Basemap.getDefaultBasemaps()[1],
          onTap: () => taps++);
      expect(find.text('Built-in · zoom 0–19'), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsNothing);
      await tester.tap(find.text('Satellite'));
      expect(taps, 1);
    });
  });

  testWidgets(
      'layar Basemaps: AppBar terang + Cache, daftar dengan satu Active, '
      'ketuk basemap lain menjadikannya aktif, tombol Add', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        const MaterialApp(home: BasemapManagementScreen()));
    await tester.pump();
    await tester.pump();

    expect(find.text('Basemaps'), findsOneWidget);
    expect(find.byTooltip('Cache Management'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.widgetWithText(FloatingActionButton, 'Add'), findsOneWidget);

    await tester.tap(find.text('Satellite'));
    await tester.pump();
    await tester.pump();
    final active = find.ancestor(
        of: find.text('Active'), matching: find.byType(TemplateCard));
    expect(
        find.descendant(of: active, matching: find.text('Satellite')),
        findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('Add → isi TMS → Save: basemap baru masuk daftar', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        const MaterialApp(home: BasemapManagementScreen()));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.widgetWithText(FloatingActionButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.text('Add Basemap'), findsOneWidget);
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('basemap-field-name')),
            matching: find.byType(EditableText)),
        'Estate drone mosaic');
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('basemap-field-url')),
            matching: find.byType(EditableText)),
        'https://tiles.example.com/{z}/{x}/{y}.png');
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Estate drone mosaic'), findsOneWidget);
    expect(find.text('Basemap added successfully'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 6));
  });
}
