import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../config/api_config.dart';
import '../../models/basemap_model.dart';
import '../../services/basemap/pdf_overlay.dart';
import '../../services/basemap/pdf_tile_math.dart';
import '../../services/basemap/pdf_tile_provider.dart';
import '../../services/basemap/pdf_tile_source.dart';
import '../../services/tile_providers/sqlite_cached_tile_provider.dart';
import '../../utils/app_logger.dart';
import 'reload_on_reconnect.dart';

/// Layer basemap untuk `FlutterMap` — dipakai DataCollection, Navigasi, dan
/// Notification Map.
///
/// Dipanggil di SETIAP build peta (bisa puluhan kali per detik), jadi TANPA
/// I/O berkas: overlay PDF sudah disiapkan lebih dulu oleh
/// `PdfOverlayController` ([overlay]). [fallback] = layer OSM milik layar.
///
/// Key per basemap memaksa layer dibangun ulang saat basemap diganti:
/// - TileLayer: flutter_map 7 hanya memuat ulang tile bila `urlTemplate`
///   berubah — semua PDF mode tile memakai `''`, sehingga tanpa key tile PDF
///   lama tetap tampil;
/// - overlay: dengan `gaplessPlayback: false`, gambar PDF lama tak ikut
///   digambar di batas PDF baru selama decode.
List<Widget> buildBasemapLayers(
  Basemap basemap, {
  required PdfOverlaySpec? overlay,
  required Widget Function() fallback,
}) {
  if (isPdfOverlayBasemap(basemap)) {
    final spec = overlay;
    return [
      fallback(),
      if (spec != null && spec.basemapId == basemap.id)
        OverlayImageLayer(
          key: ValueKey('pdf-overlay-${basemap.id}'),
          overlayImages: [
            OverlayImage(
              bounds: spec.bounds,
              imageProvider: spec.image,
              opacity: 1.0,
              gaplessPlayback: false,
            ),
          ],
        ),
      // Tile tajam dari PDF asli di atas overlay, mulai zoom di mana overlay
      // mulai buram (tasks/spec-pdf-tiles.md). Basemap lama tanpa salinan PDF
      // tetap overlay saja.
      if (_tileBasemap(basemap, spec) case final tiled?) _pdfTileLayer(tiled),
    ];
  }

  // Basemap tile (online/custom/PDF mode tile) — SqliteCachedTileProvider agar
  // tile ter-cache tetap muncul saat offline. URL sqlite:// / overlay://
  // dikosongkan: tile diambil provider dari database lokal.
  final local = basemap.urlTemplate.startsWith('sqlite://') ||
      basemap.urlTemplate.startsWith('overlay://');
  TileLayer tiles() => TileLayer(
        key: ValueKey('basemap-${basemap.id}'),
        // Proxy basemap cloud selalu lewat akar API app (lihat ApiConfig.tileUrl).
        urlTemplate: local ? '' : ApiConfig.tileUrl(basemap.urlTemplate),
        userAgentPackageName: ApiConfig.bundleName,
        minZoom: basemap.minZoom.toDouble(),
        maxZoom: basemap.maxZoom.toDouble(),
        tileProvider: SqliteCachedTileProvider(
          basemapId: basemap.id,
          maxStale: const Duration(days: 30),
        ),
      );
  return [
    local ? tiles() : ReloadOnReconnect(key: ValueKey('online-${basemap.id}'), builder: tiles),
  ];
}

/// Basemap sumber tile: basemap layar, atau versi hasil migrasi (C1) dari
/// [spec] bila basemap layar belum punya salinan PDF.
Basemap? _tileBasemap(Basemap basemap, PdfOverlaySpec? spec) {
  if (PdfTileSource.canRender(basemap)) return basemap;
  final migrated = spec?.basemapId == basemap.id ? spec?.tileBasemap : null;
  return migrated != null && PdfTileSource.canRender(migrated) ? migrated : null;
}

TileLayer _pdfTileLayer(Basemap basemap) {
  final source = PdfTileSources.of(basemap);
  return TileLayer(
    key: ValueKey('pdf-tiles-${basemap.id}'),
    urlTemplate: '',
    userAgentPackageName: ApiConfig.bundleName,
    tileProvider: PdfTileProvider(source),
    minZoom: source.minZoom(overlayPx: kPdfOverlayMaxDecodePx).toDouble(),
    maxNativeZoom: kPdfTileMaxZoom,
    maxZoom: basemap.maxZoom.toDouble(),
    // Hanya area halaman yang diminta (tile di luar tetap transparan).
    tileBounds: pdfBoundsOf(basemap),
    // Tile belum siap: biarkan overlay terlihat, tanpa animasi pudar.
    tileDisplay: const TileDisplay.instantaneous(),
  );
}

/// Setelah ganti ke basemap PDF: pindahkan kamera ke PDF HANYA bila PDF sama
/// sekali tak terlihat (dulu kamera diam → PDF di area lain terkesan "tidak
/// muncul"). Bila sudah beririsan dengan tampilan, kamera dibiarkan — user
/// mungkin sedang bekerja di area itu. true bila kamera dipindah.
bool fitCameraToPdfIfOffscreen(MapController controller, Basemap basemap) {
  final pdf = pdfBoundsOf(basemap);
  if (pdf == null) return false;
  try {
    if (!shouldFitToPdf(visible: controller.camera.visibleBounds, pdf: pdf)) {
      return false;
    }
    controller.fitCamera(
      CameraFit.bounds(bounds: pdf, padding: const EdgeInsets.all(50)),
    );
    logInfo('Kamera dipindah ke PDF "${basemap.name}" (di luar layar)',
        tag: 'BASEMAP');
    return true;
  } catch (e) {
    logWarn('Gagal memindah kamera ke PDF: $e', tag: 'BASEMAP');
    return false;
  }
}

/// Chip "Memuat peta PDF…" selama overlay di-decode. Letakkan sebagai anak
/// terakhir `FlutterMap`; tak menghalangi gestur peta.
class PdfOverlayLoadingChip extends StatelessWidget {
  const PdfOverlayLoadingChip({super.key});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: const Alignment(0, -0.4),
      child: IgnorePointer(
        child: Material(
          color: Colors.black.withOpacity(0.72),
          borderRadius: BorderRadius.circular(20),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                ),
                SizedBox(width: 8),
                Text(
                  'Loading PDF map…',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
