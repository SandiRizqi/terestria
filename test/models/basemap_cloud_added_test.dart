import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/basemap_model.dart';

/// Basemap cloud ber-URL sama dengan bawaan bukan berarti sudah ditambahkan (temuan video 9).
void main() {
  const url = 'https://tile.example.com/{z}/{x}/{y}.png';
  Basemap basemap(BasemapType type) =>
      Basemap(id: 'b1', name: 'Tiles', type: type, urlTemplate: url);

  test('basemap bawaan dengan URL sama tidak dihitung', () {
    expect(isBasemapUrlAdded([basemap(BasemapType.builtin)], url), isFalse);
  });

  test('basemap yang sudah ditambahkan tetap dihitung', () {
    expect(isBasemapUrlAdded([basemap(BasemapType.custom)], url), isTrue);
  });

  test('URL lain tidak dihitung', () {
    expect(isBasemapUrlAdded([basemap(BasemapType.custom)], 'https://other/{z}/{x}/{y}'), isFalse);
  });
}
