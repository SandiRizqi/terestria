import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/geopdf_service.dart';

void main() {
  group('GeoPdfService.renderDpi', () {
    test('keeps the chosen DPI for a normal page (A4 at 200 DPI)', () {
      expect(GeoPdfService.renderDpi(200, pageWidthPts: 595, pageHeightPts: 842), 200);
    });

    test('lowers the DPI for a huge page so the image stays within the limits', () {
      // EBL_TPH_OM.pdf: halaman 22677 x 14173 pt (8 x 5 m). Pada 200 DPI
      // → 63000 x 39370 px (~9.9 GB) dan render gagal tanpa pesan.
      final dpi = GeoPdfService.renderDpi(200, pageWidthPts: 22676.99528, pageHeightPts: 14173.51181);
      final w = 22676.99528 / 72 * dpi;
      final h = 14173.51181 / 72 * dpi;
      expect(dpi, lessThan(200));
      expect(w, lessThanOrEqualTo(GeoPdfService.maxRenderSidePx));
      expect(w * h, lessThanOrEqualTo(GeoPdfService.maxRenderPixels));
      expect(dpi, greaterThanOrEqualTo(15));
    });

    test('lowers the DPI for a very long page by its longest side', () {
      final dpi = GeoPdfService.renderDpi(300, pageWidthPts: 595, pageHeightPts: 6000);
      expect(6000 / 72 * dpi, lessThanOrEqualTo(GeoPdfService.maxRenderSidePx));
    });

    test('keeps the overlay small enough to render and display on a phone', () {
      // Overlay 7559 x 4725 (36 juta piksel) membuat app dimatikan Android
      // saat render (log 2026-12-04): batas harus jauh di bawahnya.
      expect(GeoPdfService.maxRenderPixels, lessThanOrEqualTo(24000000));
      expect(GeoPdfService.maxRenderSidePx, lessThanOrEqualTo(6144));
    });

    test('ignores an unknown or invalid page size', () {
      expect(GeoPdfService.renderDpi(200, pageWidthPts: 0, pageHeightPts: 842), 200);
    });
  });
}
