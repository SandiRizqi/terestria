import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/basemap_model.dart';
import 'package:geoform_app/widgets/basemap/add_basemap_type_dialog.dart';
import 'package:geoform_app/widgets/basemap/tms_basemap_dialog.dart';

/// Layar "Add Basemap" (template): sumber From Cloud | TMS URL | GeoPDF.
/// TMS = form (validasi & hasil sama dengan dialog lama, zoom 0–20 min ≤
/// max); Cloud/GeoPDF meneruskan ke alur lama. Edit TMS = form yang sama.

class _Opened<T> {
  T? result;
  bool closed = false;
}

Future<_Opened<T>> _open<T>(WidgetTester tester, Widget dialog) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = _Opened<T>();
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async {
            opened.result =
                await showDialog<T>(context: context, builder: (_) => dialog);
            opened.closed = true;
          },
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return opened;
}

Finder _field(String label) => find.descendant(
      of: find.byKey(ValueKey('basemap-field-$label')),
      matching: find.byType(EditableText),
    );

void main() {
  testWidgets('tiga sumber; TMS terpilih bawaan dengan form', (tester) async {
    await _open<AddBasemapChoice>(tester, const AddBasemapTypeDialog());
    expect(find.text('Add Basemap'), findsOneWidget);
    expect(find.text('From Cloud'), findsOneWidget);
    expect(find.text('TMS URL'), findsOneWidget);
    expect(find.text('GeoPDF'), findsOneWidget);
    expect(find.text('Basemap Name'), findsOneWidget);
    expect(find.text('TMS URL Template'), findsOneWidget);
    expect(find.text('Attribution (optional)'), findsOneWidget);
    expect(find.text('Min 0 · Max 18'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('validasi sama: nama & URL wajib, URL harus berisi {z} {x} {y}',
      (tester) async {
    final opened =
        await _open<AddBasemapChoice>(tester, const AddBasemapTypeDialog());
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Please enter a name'), findsOneWidget);
    expect(find.text('Please enter URL template'), findsOneWidget);

    await tester.enterText(_field('url'), 'https://x.com/tiles.png');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('URL must contain {z}, {x}, and {y}'), findsOneWidget);
    expect(opened.closed, isFalse);
  });

  testWidgets('TMS valid + zoom diubah → Save mengembalikan basemap custom',
      (tester) async {
    final opened =
        await _open<AddBasemapChoice>(tester, const AddBasemapTypeDialog());
    await tester.enterText(_field('name'), 'Estate drone mosaic');
    await tester.enterText(
        _field('url'), 'https://tiles.example.com/{z}/{x}/{y}.png');
    tester
        .widget<RangeSlider>(find.byType(RangeSlider))
        .onChanged!(const RangeValues(3, 20));
    await tester.pump();
    expect(find.text('Min 3 · Max 20'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(opened.closed, isTrue);
    final choice = opened.result;
    expect(choice, isA<AddTmsBasemap>());
    final basemap = (choice as AddTmsBasemap).basemap;
    expect(basemap.name, 'Estate drone mosaic');
    expect(basemap.type, BasemapType.custom);
    expect(basemap.urlTemplate, 'https://tiles.example.com/{z}/{x}/{y}.png');
    expect(basemap.attribution, isNull);
    expect((basemap.minZoom, basemap.maxZoom), (3, 20));
  });

  testWidgets('From Cloud → tombol meneruskan ke alur cloud', (tester) async {
    final opened =
        await _open<AddBasemapChoice>(tester, const AddBasemapTypeDialog());
    await tester.tap(find.text('From Cloud'));
    await tester.pump();
    expect(find.text('Basemap Name'), findsNothing);
    await tester.tap(find.text('Browse cloud basemaps'));
    await tester.pumpAndSettle();
    expect(opened.result, isA<AddCloudBasemap>());
  });

  testWidgets('GeoPDF → tombol meneruskan ke alur pilih PDF', (tester) async {
    final opened =
        await _open<AddBasemapChoice>(tester, const AddBasemapTypeDialog());
    await tester.tap(find.text('GeoPDF'));
    await tester.pump();
    await tester.tap(find.text('Choose PDF file'));
    await tester.pumpAndSettle();
    expect(opened.result, isA<AddPdfBasemap>());
  });

  testWidgets('tutup (✕) → tidak ada pilihan', (tester) async {
    final opened =
        await _open<AddBasemapChoice>(tester, const AddBasemapTypeDialog());
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(opened.closed, isTrue);
    expect(opened.result, isNull);
  });

  testWidgets('Edit TMS: form terisi, tanpa pilihan sumber, id tetap',
      (tester) async {
    final original = Basemap(
      id: 't1',
      name: 'Old name',
      type: BasemapType.custom,
      urlTemplate: 'https://a.com/{z}/{x}/{y}.png',
      minZoom: 2,
      maxZoom: 17,
      attribution: '© Survey team 2026',
    );
    final opened =
        await _open<Basemap>(tester, TmsBasemapDialog(basemap: original));
    expect(find.text('Edit Basemap'), findsOneWidget);
    expect(find.text('From Cloud'), findsNothing);
    expect(find.text('Min 2 · Max 17'), findsOneWidget);
    expect(find.text('© Survey team 2026'), findsOneWidget);

    await tester.enterText(_field('name'), 'New name');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = opened.result!;
    expect(saved.id, 't1');
    expect(saved.name, 'New name');
    expect(saved.attribution, '© Survey team 2026');
    expect((saved.minZoom, saved.maxZoom), (2, 17));
  });
}
