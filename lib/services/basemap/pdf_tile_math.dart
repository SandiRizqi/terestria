import 'dart:math' as math;

/// Matematika basemap PDF per tile (spec-pdf-tiles.md §2.2): tile slippy-map
/// z/x/y ↔ area halaman PDF. Murni, tanpa I/O — teruji di
/// test/services/basemap/pdf_tile_math_test.dart.
///
/// Pemetaan SAMA dengan `OverlayImage` flutter_map (B5): sudut halaman
/// diproyeksikan ke Web Mercator lalu linear, sehingga tile dan overlay
/// berimpit.

/// Zoom tertinggi yang dirender; di atasnya flutter_map memperbesar tile ini.
const int kPdfTileMaxZoom = 21;

/// Ukuran gambar per tile (px). Tile tampil 256 logical px; 512 px tajam di
/// layar DPR 2–3.
const int kPdfTileRenderPx = 512;

/// Ukuran halaman (pt) dan batas geografis halaman penuh (derajat).
class PdfPageGeo {
  final double widthPts;
  final double heightPts;
  final double west;
  final double east;
  final double south;
  final double north;

  const PdfPageGeo({
    required this.widthPts,
    required this.heightPts,
    required this.west,
    required this.east,
    required this.south,
    required this.north,
  });
}

/// Area halaman dalam pt, origin kiri-atas (konvensi renderer native).
class PageRect {
  final double left;
  final double top;
  final double width;
  final double height;

  const PageRect(this.left, this.top, this.width, this.height);

  @override
  String toString() => 'PageRect($left, $top, $width x $height)';
}

/// Koordinat Mercator ternormalisasi (0..1, y ke bawah) untuk longitude.
double _u(double lon) => (lon + 180) / 360;

/// Koordinat Mercator ternormalisasi (0..1, y ke bawah) untuk latitude.
double _v(double lat) {
  final r = lat * math.pi / 180;
  return (1 - math.log(math.tan(math.pi / 4 + r / 2)) / math.pi) / 2;
}

/// Area halaman (pt) yang ditutup tile z/x/y, atau null bila tile tidak
/// beririsan dengan halaman (tidak perlu dirender). Area bisa melewati tepi
/// halaman; bagian di luar halaman dirender transparan.
PageRect? pageRectForTile(int z, int x, int y, PdfPageGeo page) {
  final n = math.pow(2, z).toDouble();
  final u0 = _u(page.west), u1 = _u(page.east);
  final v0 = _v(page.north), v1 = _v(page.south);
  final du = u1 - u0, dv = v1 - v0;
  if (du <= 0 || dv <= 0 || page.widthPts <= 0 || page.heightPts <= 0) {
    return null;
  }

  final left = (x / n - u0) / du * page.widthPts;
  final top = (y / n - v0) / dv * page.heightPts;
  final width = (1 / n) / du * page.widthPts;
  final height = (1 / n) / dv * page.heightPts;

  final overlaps = left < page.widthPts &&
      left + width > 0 &&
      top < page.heightPts &&
      top + height > 0;
  return overlaps ? PageRect(left, top, width, height) : null;
}

/// Zoom terkecil yang memakai tile: zoom pertama di mana satu piksel tile
/// ([kPdfTileRenderPx] per tile) sudah sama halus atau lebih halus dari satu
/// piksel overlay ([overlayPx] = lebar overlay saat ditampilkan). Di bawahnya
/// overlay sudah cukup tajam, jadi tile tidak dirender.
int tileMinZoom(PdfPageGeo page, {required int overlayPx}) {
  final du = _u(page.east) - _u(page.west);
  if (du <= 0 || overlayPx <= 0) return kPdfTileMaxZoom;
  final z = (math.log(overlayPx / (du * kPdfTileRenderPx)) / math.ln2).ceil();
  return z.clamp(0, kPdfTileMaxZoom);
}
