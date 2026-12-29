import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/basemap_model.dart';
import 'package:geoform_app/widgets/map/map_attribution.dart';

Basemap _tiles(String? attribution) => Basemap(
    id: 'x', name: 'x', type: BasemapType.custom, urlTemplate: 'https://t/{z}/{x}/{y}', attribution: attribution);

void main() {
  test('teks mengikuti peta yang tampil', () {
    final byId = {for (final b in Basemap.getDefaultBasemaps()) b.id: b};
    expect(mapAttributionText(null), '© OpenStreetMap contributors');
    expect(mapAttributionText(byId['osm_road']), '© OpenStreetMap contributors');
    expect(mapAttributionText(byId['satellite']), '© Esri');
    expect(mapAttributionText(byId['satellite'], roads: true), '© Esri, © OpenStreetMap contributors');
    // OpenTopoMap memakai data OSM: keduanya wajib disebut.
    expect(mapAttributionText(byId['topo']), allOf(contains('OpenStreetMap'), contains('OpenTopoMap')));
    expect(mapAttributionText(_tiles(null)), isNull);
    expect(mapAttributionText(_tiles(null), roads: true), '© OpenStreetMap contributors');
    // PDF overlay digambar di atas OSM.
    expect(
        mapAttributionText(Basemap(
            id: 'p', name: 'p', type: BasemapType.pdf, urlTemplate: 'overlay://p', pdfOverlayImagePath: '/p.png', pdfMinLat: -6.3, pdfMinLon: 106.7, pdfMaxLat: -6.1, pdfMaxLon: 106.9)),
        '© OpenStreetMap contributors');
  });

  testWidgets('ketuk atribusi OSM membuka halaman hak cipta', (tester) async {
    Uri? opened;
    await tester.pumpWidget(MaterialApp(
        home: Stack(children: [
      MapAttribution(
          basemap: null,
          openUrl: (u) async {
            opened = u;
            return true;
          })
    ])));
    await tester.tap(find.text('© OpenStreetMap contributors'));
    expect(opened.toString(), 'https://www.openstreetmap.org/copyright');
  });

  test('setiap layar dengan FlutterMap menampilkan atribusi', () {
    final missing = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart'))
          if (f.readAsStringSync() case final s when s.contains(RegExp(r'\bFlutterMap\(\n')) && !s.contains('MapAttribution('))
            f.path,
    ];
    expect(missing, isEmpty);
  });
}
