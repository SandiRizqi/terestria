import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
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

  // Alasan badge disinkronkan di onMapReady: peta yang langsung terbuka di
  // titik awal tidak pernah memanggil onPositionChanged.
  testWidgets('peta baru hanya memanggil onMapReady, bukan onPositionChanged',
      (tester) async {
    final controller = MapController();
    addTearDown(controller.dispose);
    const start = LatLng(-6.5971, 106.7991);
    var positionChanges = 0;
    LatLng? centerWhenReady;

    await tester.pumpWidget(
      MaterialApp(
        home: FlutterMap(
          mapController: controller,
          options: MapOptions(
            initialCenter: start,
            onPositionChanged: (_, __) => positionChanges++,
            onMapReady: () => centerWhenReady = controller.camera.center,
          ),
          children: const [],
        ),
      ),
    );
    await tester.pump();

    expect(positionChanges, 0);
    expect(centerWhenReady, start);
  });

  test('badge tidak menampilkan titik ikhtisar sebagai koordinat', () {
    expect(crosshairLabel(indonesiaOverview, isOverview: true), 'No location yet');
  });

  test('badge menampilkan koordinat setelah peta digeser atau posisi ada', () {
    expect(crosshairLabel(const LatLng(-2.4, 118), isOverview: true), '-2.400000, 118.000000');
    expect(crosshairLabel(indonesiaOverview, isOverview: false), '-2.500000, 118.000000');
  });

  test('pusat peta: peta belum tampil → pusat terakhir yang diketahui, atau null', () {
    final notRendered = MapController();
    expect(crosshairCenter(notRendered, const LatLng(-1, 110)), const LatLng(-1, 110));
    expect(crosshairCenter(notRendered, null), isNull);
    notRendered.dispose();
  });

  test('kamera peta: null sebelum peta tampil (tombol ikuti saya & download offline)', () {
    final notRendered = MapController();
    expect(cameraOrNull(notRendered), isNull);
    notRendered.dispose();
  });
}
