import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'package:geoform_app/widgets/common/template_parts.dart';

/// Komponen bersama gaya template: ubin tombol, lencana pil, kartu dengan
/// garis terpilih, ubin ikon, avatar inisial, dan AppBar terang berubin.

Future<void> _pump(WidgetTester tester, Widget child) =>
    tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: child))));

BoxDecoration _decorationOf(WidgetTester tester, Finder finder) =>
    tester.widget<Container>(finder).decoration! as BoxDecoration;

void main() {
  testWidgets('TileIconButton: ubin 44×44 bertooltip, ketuk memanggil aksi',
      (tester) async {
    var taps = 0;
    await _pump(
      tester,
      TileIconButton(
          icon: Icons.close_rounded, tooltip: 'Close', onPressed: () => taps++),
    );
    expect(tester.getSize(find.byType(TileIconButton)), const Size(44, 44));
    await tester.tap(find.byTooltip('Close'));
    expect(taps, 1);
  });

  testWidgets('StatusPill: penuh = latar warna & teks putih; tipis = latar pudar',
      (tester) async {
    await _pump(
      tester,
      const Column(children: [
        StatusPill(label: 'Active', color: AppTheme.primaryGreen, filled: true),
        StatusPill(label: '64%', color: AppTheme.warningColor),
      ]),
    );
    final active = _decorationOf(tester,
        find.ancestor(of: find.text('Active'), matching: find.byType(Container)));
    expect(active.color, AppTheme.primaryGreen);
    expect(tester.widget<Text>(find.text('Active')).style!.color, Colors.white);

    final pending = _decorationOf(tester,
        find.ancestor(of: find.text('64%'), matching: find.byType(Container)));
    expect(pending.color!.a, lessThan(0.3));
  });

  testWidgets('TemplateCard: ketuk memanggil aksi; terpilih = garis hijau 2 px',
      (tester) async {
    var taps = 0;
    await _pump(
      tester,
      Column(children: [
        TemplateCard(
            key: const Key('a'),
            selected: true,
            onTap: () => taps++,
            child: const Text('OpenStreetMap')),
        const TemplateCard(key: Key('b'), child: Text('Topo')),
      ]),
    );
    await tester.tap(find.text('OpenStreetMap'));
    expect(taps, 1);

    BoxBorder borderOf(Key key) => (tester
            .widget<Container>(find.descendant(
                of: find.byKey(key), matching: find.byType(Container)).first)
            .foregroundDecoration! as BoxDecoration)
        .border!;
    final selected = borderOf(const Key('a')) as Border;
    expect(selected.top.color, AppTheme.primaryGreen);
    expect(selected.top.width, 2);
    final normal = borderOf(const Key('b')) as Border;
    expect(normal.top.color, isNot(AppTheme.primaryGreen));
    // Garis di foregroundDecoration: isi tidak bergeser saat terpilih.
    expect(tester.getSize(find.byKey(const Key('a'))).height,
        tester.getSize(find.byKey(const Key('b'))).height);
  });

  testWidgets('IconTile: ukuran tetap; penuh = latar warna & ikon putih',
      (tester) async {
    await _pump(
      tester,
      const Row(mainAxisSize: MainAxisSize.min, children: [
        IconTile(icon: Icons.map_rounded, color: AppTheme.primaryGreen),
        IconTile(
            icon: Icons.map_rounded, color: AppTheme.primaryGreen, filled: true),
      ]),
    );
    final tiles = find.byType(IconTile);
    expect(tester.getSize(tiles.first), const Size(52, 52));
    final icons = tester.widgetList<Icon>(find.byIcon(Icons.map_rounded)).toList();
    expect(icons[0].color, AppTheme.primaryGreen);
    expect(icons[1].color, Colors.white);
  });

  test('initialsOf: dua huruf dari nama/username', () {
    expect(initialsOf('Rizky Pratama'), 'RP');
    expect(initialsOf('dewi.sartika'), 'DS');
    expect(initialsOf('agus_hidayat'), 'AH');
    expect(initialsOf('maya'), 'M');
    expect(initialsOf('  '), '?');
  });

  testWidgets('templateAppBar: tombol ubin kembali menutup layar', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(body: Text('home')),
    ));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute(
      builder: (context) => Scaffold(
        appBar: templateAppBar(context, title: 'Basemaps'),
        body: const Text('list'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Basemaps'), findsOneWidget);
    expect(find.byType(TileIconButton), findsOneWidget);
    expect(
        tester.widget<Text>(find.text('Basemaps')).style?.fontWeight ??
            DefaultTextStyle.of(tester.element(find.text('Basemaps')))
                .style
                .fontWeight,
        FontWeight.w800);
    await tester.tap(find.byType(TileIconButton));
    await tester.pumpAndSettle();
    expect(find.text('list'), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });
}
