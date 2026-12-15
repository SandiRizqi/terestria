import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/widgets/map/osm_tile_layer.dart';

void main() {
  test('layer OSM: tile yang gagal dimuat (offline) tidak dilempar sebagai error', () {
    final layer = osmTileLayer();
    expect(layer.urlTemplate, 'https://tile.openstreetmap.org/{z}/{x}/{y}.png');
    final provider = layer.tileProvider;
    expect(provider, isA<NetworkTileProvider>());
    expect((provider as NetworkTileProvider).silenceExceptions, isTrue);
  });
}
