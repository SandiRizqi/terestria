import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

// Titik awal peta HP (tasks/plan-fixes.md D2–D4). Tanpa posisi, peta membuka ikhtisar
// Indonesia dengan zoom jauh: dulu Jakarta pada zoom 15, sehingga tampak seperti lokasi
// sungguhan bagi collector di tempat lain.

/// Ikhtisar Indonesia (sama dengan editor geometri).
const LatLng indonesiaOverview = LatLng(-2.5, 118);

const double overviewZoom = 5;
const double locationZoom = 15;
const double pdfZoom = 13;

/// Batas basemap PDF bergeoreferensi (derajat).
typedef PdfBounds = ({double minLat, double maxLat, double minLon, double maxLon});

class MapStart {
  final LatLng center;
  final double zoom;

  /// true = belum ada posisi maupun PDF: peta menunggu fix pertama.
  final bool isOverview;

  const MapStart(this.center, this.zoom, {this.isOverview = false});
}

/// Kamera awal: PDF bergeoreferensi → tengahnya; posisi → posisi itu; selain itu ikhtisar.
MapStart mapStart({PdfBounds? pdfBounds, LatLng? location}) {
  if (pdfBounds != null) {
    return MapStart(
      LatLng((pdfBounds.minLat + pdfBounds.maxLat) / 2,
          (pdfBounds.minLon + pdfBounds.maxLon) / 2),
      pdfZoom,
    );
  }
  if (location != null) return MapStart(location, locationZoom);
  return const MapStart(indonesiaOverview, overviewZoom, isOverview: true);
}

/// Teks badge koordinat. Titik ikhtisar bukan lokasi sungguhan, jadi tidak ditampilkan
/// sebagai koordinat selama peta belum digeser.
String crosshairLabel(LatLng center, {required bool isOverview}) {
  if (isOverview && center == indonesiaOverview) return 'No location yet';
  return '${center.latitude.toStringAsFixed(6)}, ${center.longitude.toStringAsFixed(6)}';
}

/// Fix yang datang setelah layar dibuka memindahkan kamera sekali, kecuali kamera sudah
/// dipusatkan ke fix atau user sudah menggeser peta.
bool moveToLateFix({required bool centeredOnFix, required bool userMovedMap}) =>
    !centeredOnFix && !userMovedMap;

/// Kamera peta, atau null bila FlutterMap belum tampil: sebelum itu `camera`
/// melempar error (dulu crash `_addCurrentPoint`, `_toggleFollowMe`,
/// `_showOfflineDownloadDialog`).
MapCamera? cameraOrNull(MapController controller) {
  try {
    return controller.camera;
  } catch (_) {
    return null;
  }
}

/// Titik di crosshair untuk titik manual: pusat peta, atau pusat terakhir
/// [lastKnown] bila peta belum tampil, atau null bila belum ada.
LatLng? crosshairCenter(MapController controller, LatLng? lastKnown) =>
    cameraOrNull(controller)?.center ?? lastKnown;
