import 'dart:async';

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/tile_providers/sqlite_cached_tile_provider.dart';

/// Tile yang gagal diunduh digambar abu-abu, tetapi tidak diingat: saat dibutuhkan lagi, tile itu
/// diminta ulang.
void main() {
  testWidgets('tile gagal tidak menetap di cache memori', (tester) async {
    final image = SqliteCachedTileProvider(basemapId: 'x').getImage(
        const TileCoordinates(1, 1, 1),
        TileLayer(urlTemplate: 'https://tile.invalid/{z}/{x}/{y}.png'));
    await tester.runAsync(() async {
      final shown = Completer<void>();
      image.resolve(ImageConfiguration.empty).addListener(ImageStreamListener(
          (_, __) => shown.complete(),
          onError: (e, s) => shown.completeError(e, s)));
      await shown.future.timeout(const Duration(seconds: 20));
    });
    expect(imageCache.containsKey(image), isFalse);
  });
}
