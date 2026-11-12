import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/utils/map_center.dart';
import 'package:latlong2/latlong.dart';

/// Titik awal peta (tasks/todo-fixes.md F4–F5): tanpa posisi → ikhtisar Indonesia,
/// bukan Jakarta; PDF bergeoreferensi didahulukan; fix terlambat memindahkan kamera sekali.

void main() {
  group('mapStart', () {
    test('tanpa posisi: ikhtisar Indonesia pada zoom 5, bukan Jakarta', () {
      final start = mapStart();
      expect(start.center, indonesiaOverview);
      expect(start.center, const LatLng(-2.5, 118));
      expect(start.zoom, overviewZoom);
      expect(start.isOverview, isTrue);
    });

    test('dengan posisi: posisi itu pada zoom 15', () {
      final start = mapStart(location: const LatLng(0.5, 117.1));
      expect(start.center, const LatLng(0.5, 117.1));
      expect(start.zoom, locationZoom);
      expect(start.isOverview, isFalse);
    });

    test('PDF bergeoreferensi didahulukan: tengah PDF pada zoom 13', () {
      final start = mapStart(
          pdfBounds: (minLat: 1, maxLat: 3, minLon: 110, maxLon: 112),
          location: const LatLng(0.5, 117.1));
      expect(start.center, const LatLng(2, 111));
      expect(start.zoom, pdfZoom);
    });
  });

  group('moveToLateFix', () {
    test('fix pertama yang terlambat memindahkan kamera', () {
      expect(moveToLateFix(centeredOnFix: false, userMovedMap: false), isTrue);
    });
    test('sekali saja: kamera yang sudah dipusatkan tidak ditarik lagi', () {
      expect(moveToLateFix(centeredOnFix: true, userMovedMap: false), isFalse);
    });
    test('peta yang sudah digeser user tidak ditarik kembali', () {
      expect(moveToLateFix(centeredOnFix: false, userMovedMap: true), isFalse);
    });
  });
}
