import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/basemap/pdf_tile_math.dart';

// Halaman EBL_TPH_OM.pdf (8 x 5 m) dan batas geografis halaman penuh hasil
// import di emulator (log 2026-12-04).
const ebl = PdfPageGeo(
  widthPts: 22676.99528,
  heightPts: 14173.51181,
  west: 117.9482288470267,
  east: 118.02590105448198,
  south: 1.1995745096263335,
  north: 1.2484565011281825,
);

// A4 landscape kira-kira seluas satu blok.
const a4 = PdfPageGeo(
  widthPts: 842,
  heightPts: 595,
  west: 117.98,
  east: 117.99,
  south: 1.21,
  north: 1.217,
);

/// Tile slippy-map yang memuat [lat],[lon] di zoom [z] + posisi piksel (0..256)
/// di dalam tile.
({int x, int y, double px, double py}) tileOf(double lat, double lon, int z) {
  final n = math.pow(2, z).toDouble();
  final u = (lon + 180) / 360 * n;
  final latRad = lat * math.pi / 180;
  final v = (1 - math.log(math.tan(latRad) + 1 / math.cos(latRad)) / math.pi) / 2 * n;
  return (x: u.floor(), y: v.floor(), px: (u - u.floor()) * 256, py: (v - v.floor()) * 256);
}

/// Posisi titik di halaman (pt) menurut OverlayImage flutter_map: sudut halaman
/// diproyeksikan ke Web Mercator lalu linear.
({double x, double y}) overlayPagePoint(PdfPageGeo g, double lat, double lon) {
  double merc(double la) => math.log(math.tan(math.pi / 4 + la * math.pi / 360));
  final fx = (lon - g.west) / (g.east - g.west);
  final fy = (merc(g.north) - merc(lat)) / (merc(g.north) - merc(g.south));
  return (x: fx * g.widthPts, y: fy * g.heightPts);
}

void main() {
  group('pageRectForTile', () {
    test('places a point inside the tile exactly where the overlay puts it', () {
      for (final z in [15, 18, 20]) {
        const lat = 1.218094, lon = 117.983949; // posisi di screenshot user
        final t = tileOf(lat, lon, z);
        final rect = pageRectForTile(z, t.x, t.y, ebl)!;
        final viaTile = (
          x: rect.left + t.px / 256 * rect.width,
          y: rect.top + t.py / 256 * rect.height,
        );
        final viaOverlay = overlayPagePoint(ebl, lat, lon);
        // ≤ 1 px tile di z20 = rect.width / 256 pt.
        final tol = rect.width / 256;
        expect(viaTile.x, closeTo(viaOverlay.x, tol), reason: 'x at z$z');
        expect(viaTile.y, closeTo(viaOverlay.y, tol), reason: 'y at z$z');
      }
    });

    test('a tile in the middle of the page lies inside the page', () {
      final t = tileOf(1.224, 117.987, 17);
      final r = pageRectForTile(17, t.x, t.y, ebl)!;
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.top, greaterThanOrEqualTo(0));
      expect(r.left + r.width, lessThanOrEqualTo(ebl.widthPts));
      expect(r.top + r.height, lessThanOrEqualTo(ebl.heightPts));
    });

    test('a tile on the page edge overlaps the page partly', () {
      final t = tileOf(ebl.north, ebl.west, 16);
      final r = pageRectForTile(16, t.x, t.y, ebl)!;
      expect(r.left, lessThan(0));
      expect(r.top, lessThan(0));
      expect(r.left + r.width, greaterThan(0));
      expect(r.top + r.height, greaterThan(0));
    });

    test('a tile outside the page returns null', () {
      final t = tileOf(1.30, 118.10, 16);
      expect(pageRectForTile(16, t.x, t.y, ebl), isNull);
    });

    test('a tile touching the page only at its border returns null', () {
      // Tile tepat di sebelah timur tile yang memuat tepi timur halaman,
      // jauh di luar: x + 5.
      final t = tileOf(1.224, ebl.east, 18);
      expect(pageRectForTile(18, t.x + 5, t.y, ebl), isNull);
    });
  });

  group('tileMinZoom', () {
    test('a huge page needs tiles from a lower zoom than an A4 page', () {
      final huge = tileMinZoom(ebl, overlayPx: 4096);
      final small = tileMinZoom(a4, overlayPx: 2339);
      expect(huge, lessThan(small));
    });

    test('tiles start once a tile pixel is finer than an overlay pixel', () {
      final z = tileMinZoom(ebl, overlayPx: 4096);
      final du = (ebl.east - ebl.west) / 360;
      double overlayPx(int zoom) => 4096 / (du * math.pow(2, zoom) * kPdfTileRenderPx);
      // Di zTileMin overlay sudah tidak lebih tajam dari tile.
      expect(overlayPx(z), lessThanOrEqualTo(1.0));
      // Satu zoom di bawahnya overlay masih cukup (tile tidak perlu).
      expect(overlayPx(z - 1), greaterThan(0.5));
    });

    test('is never above the maximum tile zoom', () {
      expect(tileMinZoom(a4, overlayPx: 100000000), kPdfTileMaxZoom);
    });
  });
}
