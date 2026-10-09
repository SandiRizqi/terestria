import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/basemap_model.dart';
import 'package:geoform_app/screens/basemap/basemap_selector_sheet.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/widgets/common/template_parts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pemilih basemap (dipakai tiga layar peta): kartu gaya template, yang aktif
/// bergaris hijau + "Active"; ketuk = pilih + tutup; Manage = layar basemap.

Future<List<Basemap>> _openSheet(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final picked = <Basemap>[];
  final current = Basemap.getDefaultBasemaps().first;
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => showModalBottomSheet(
            context: context,
            builder: (_) => BasemapSelectorSheet(
              currentBasemap: current,
              onBasemapSelected: picked.add,
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return picked;
}

void main() {
  testWidgets('kartu basemap; yang aktif bergaris hijau + "Active"',
      (tester) async {
    await _openSheet(tester);
    expect(find.text('Choose basemap'), findsOneWidget);
    expect(find.text('Manage'), findsOneWidget);
    expect(find.byType(TemplateCard), findsNWidgets(3));
    final active = tester.widget<TemplateCard>(find.ancestor(
        of: find.text('OpenStreetMap (Road)'),
        matching: find.byType(TemplateCard)));
    expect(active.selected, isTrue);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Built-in'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ketuk basemap → dipilih & sheet tertutup', (tester) async {
    final picked = await _openSheet(tester);
    await tester.tap(find.text('Satellite'));
    await tester.pumpAndSettle();
    expect(picked.single.id, 'satellite');
    expect(find.text('Choose basemap'), findsNothing);
  });

  testWidgets('Manage → sheet tertutup, layar Basemaps terbuka',
      (tester) async {
    await _openSheet(tester);
    await tester.tap(find.text('Manage'));
    await tester.pumpAndSettle();
    expect(find.text('Choose basemap'), findsNothing);
    expect(find.text('Basemaps'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 6));
  });
}
