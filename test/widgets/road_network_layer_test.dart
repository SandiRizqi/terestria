import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/basemap/road_geometry_index.dart';
import 'package:geoform_app/services/basemap/road_tile_provider.dart';
import 'package:geoform_app/widgets/map/road_network_layer.dart';
import 'package:latlong2/latlong.dart';

/// Keputusan tampil layer jalan: hanya bila toggle ON + ada data + zoom > 10.
void main() {
  group('roadLayerVisible', () {
    test('semua syarat terpenuhi (zoom > 10) → tampil', () {
      expect(roadLayerVisible(visible: true, hasData: true, zoom: 11), isTrue);
      expect(roadLayerVisible(visible: true, hasData: true, zoom: 16), isTrue);
    });

    test('zoom <= 10 → sembunyi (zoom-gate)', () {
      expect(roadLayerVisible(visible: true, hasData: true, zoom: 10), isFalse);
      expect(roadLayerVisible(visible: true, hasData: true, zoom: 8), isFalse);
    });

    test('toggle mati → sembunyi walau zoom & data ok', () {
      expect(roadLayerVisible(visible: false, hasData: true, zoom: 15), isFalse);
    });

    test('tidak ada data → sembunyi (guard)', () {
      expect(roadLayerVisible(visible: true, hasData: false, zoom: 15), isFalse);
    });

    test('minZoom bisa disetel', () {
      expect(
          roadLayerVisible(
              visible: true, hasData: true, zoom: 13, minZoom: 12),
          isTrue);
      expect(
          roadLayerVisible(
              visible: true, hasData: true, zoom: 12, minZoom: 12),
          isFalse);
    });
  });

  RoadTileProvider provider(String id) => RoadTileProvider(
      index: RoadGeometryIndex([RoadPolyline(const [LatLng(0, 0), LatLng(1, 1)], 'track')]), basemapId: id);

  testWidgets('data jalan berganti: layer dibuat ulang, tile lama tidak tersisa', (tester) async {
    Future<State> show(RoadTileProvider p) async {
      await tester.pumpWidget(MaterialApp(
          home: FlutterMap(
              options: const MapOptions(initialZoom: 12),
              children: [RoadNetworkLayer(provider: p, visible: true)])));
      return tester.state(find.byType(TileLayer));
    }

    final berau = provider('roads_osm_1');
    final first = await show(berau);
    expect(await show(berau), same(first));
    expect(await show(provider('roads_osm_2')), isNot(same(first)));
    await tester.pumpWidget(const SizedBox());
  });

  test('wilayah yang diperbarui tidak memakai gambar lama di memori', () {
    const at = TileCoordinates(1, 1, 12);
    final options = TileLayer();
    final old = provider('roads_osm_1');
    expect(old.getImage(at, options), old.getImage(at, options));
    expect(provider('roads_osm_1').getImage(at, options), isNot(old.getImage(at, options)));
  });
}
