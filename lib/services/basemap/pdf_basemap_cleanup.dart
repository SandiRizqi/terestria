import '../../utils/app_logger.dart';
import '../tile_cache_sqlite_service.dart';
import 'pdf_source_store.dart';
import 'pdf_tile_source.dart';

/// Data lokal basemap PDF yang dihapus (spec-pdf-tiles D1): PDF yang terbuka
/// ditutup, cache tile (semua versi) dan folder `basemaps/<id>/` dihapus.
/// Kegagalan dicatat, tidak dilempar — basemap tetap terhapus dari daftar.
Future<void> deletePdfBasemapData(String basemapId) async {
  await PdfTileSources.release(basemapId);
  try {
    await TileCacheSqliteService()
        .deleteCacheDatabases(PdfTileSource.cachePrefixFor(basemapId));
  } catch (e) {
    logWarn('Cache tile PDF $basemapId tidak terhapus: $e', tag: 'BASEMAP');
  }
  try {
    await PdfSourceStore.shared.deleteBasemapDir(basemapId);
  } catch (e) {
    logWarn('Folder basemap PDF $basemapId tidak terhapus: $e', tag: 'BASEMAP');
  }
}
