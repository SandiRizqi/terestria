import 'dart:typed_data';

import '../../models/basemap_model.dart';
import '../../utils/app_logger.dart';
import '../tile_cache_sqlite_service.dart';
import 'pdf_tile_math.dart';
import 'pdf_tile_renderer.dart';

/// Tile PDF satu basemap (tasks/spec-pdf-tiles.md §2.3): ambil dari cache
/// SQLite, bila belum ada render dari PDF lalu simpan.
///
/// Hidup selama basemap tampil (lihat [PdfTileSources]), bukan per
/// `TileLayer` — flutter_map membuang provider tiap layer dibangun ulang,
/// sedangkan dokumen PDF cukup dibuka sekali.
///
/// Tidak pernah melempar: tile yang gagal / di luar halaman / dibatalkan
/// menjadi PNG transparan (overlay di bawahnya tetap terlihat) dan TIDAK
/// di-cache, sehingga dicoba lagi saat tile itu diminta berikutnya.
class PdfTileSource {
  /// Naikkan bila hasil render berubah (ukuran tile, mode render, …): tile
  /// lama di cache otomatis tidak dipakai lagi.
  static const int renderVersion = 1;

  /// PNG 1x1 transparan.
  static final Uint8List transparentPng = Uint8List.fromList(const [
    137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
    0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 11, 73, 68, 65, 84,
    120, 156, 99, 96, 0, 2, 0, 0, 5, 0, 1, 122, 94, 171, 63, 0, 0, 0, 0, 73,
    69, 78, 68, 174, 66, 96, 130,
  ]);

  static bool canRender(Basemap b) => b.hasPdfTileSource;

  final Basemap basemap;
  final PdfPageGeo geo;
  final PdfTileRenderer _renderer;
  final TileCacheSqliteService _cache;

  /// Dokumen terbuka (dibuka saat tile pertama perlu dirender, ditutup
  /// [closeDocument], dibuka lagi bila perlu). null di dalam Future = gagal.
  Future<PdfTileDocument?>? _doc;

  /// PDF gagal dibuka: tidak dicoba lagi selama sesi (overlay saja).
  bool _openFailed = false;
  bool _disposed = false;
  bool _renderErrorLogged = false;

  PdfTileSource(
    this.basemap, {
    PdfTileRenderer? renderer,
    TileCacheSqliteService? cache,
  })  : geo = PdfPageGeo(
          widthPts: basemap.pdfPageWidthPts ?? 0,
          heightPts: basemap.pdfPageHeightPts ?? 0,
          west: basemap.pdfMinLon ?? 0,
          east: basemap.pdfMaxLon ?? 0,
          south: basemap.pdfMinLat ?? 0,
          north: basemap.pdfMaxLat ?? 0,
        ),
        _renderer = renderer ?? PdfTileRenderer(),
        _cache = cache ?? TileCacheSqliteService();

  /// Nama "basemap" di cache tile: terpisah dari tile lain dan per versi render.
  static String cacheIdFor(String basemapId) =>
      '${cachePrefixFor(basemapId)}v$renderVersion';

  /// Awalan semua versi cache tile basemap [basemapId] (untuk dihapus).
  static String cachePrefixFor(String basemapId) => 'pdftile_${basemapId}_';

  String get cacheId => cacheIdFor(basemap.id);

  /// Zoom terkecil yang memakai tile (di bawahnya overlay sudah cukup tajam).
  int minZoom({required int overlayPx}) => tileMinZoom(geo, overlayPx: overlayPx);

  Future<Uint8List> tile(int z, int x, int y, {PdfTileCancel? cancel}) async {
    final area = pageRectForTile(z, x, y, geo);
    if (area == null) return transparentPng;

    try {
      final cached = await _cache.getTile(basemapId: cacheId, z: z, x: x, y: y);
      if (cached != null && cached.isNotEmpty) return cached;
    } catch (e) {
      logWarn('Cache tile PDF "${basemap.name}" tidak terbaca: $e', tag: 'BASEMAP');
    }

    if (_disposed || _openFailed || (cancel?.isCancelled ?? false)) {
      return transparentPng;
    }
    final docFuture = _doc ??= _open();
    final doc = await docFuture;
    if (doc == null || _disposed) return transparentPng;

    final Uint8List bytes;
    try {
      bytes = await _renderer.renderTile(doc.docId, 0, area, cancel: cancel);
    } on PdfTileCancelled {
      return transparentPng;
    } catch (e) {
      if (e is PdfTileRenderException && e.code == 'INVALID_DOC') {
        // Dokumen sudah ditutup (mis. ganti basemap di tengah render): buka
        // lagi untuk tile berikutnya. Tile ini dicoba ulang nanti.
        if (identical(_doc, docFuture)) _doc = null;
        return transparentPng;
      }
      if (!_renderErrorLogged) {
        _renderErrorLogged = true;
        logWarn('Tile PDF "${basemap.name}" gagal dirender ($z/$x/$y): $e',
            tag: 'BASEMAP');
      }
      return transparentPng;
    }

    try {
      await _cache.saveTile(basemapId: cacheId, z: z, x: x, y: y, tileData: bytes);
    } catch (e) {
      logWarn('Tile PDF "${basemap.name}" tidak tersimpan di cache: $e', tag: 'BASEMAP');
    }
    return bytes;
  }

  Future<PdfTileDocument?> _open() async {
    try {
      final doc = await _renderer.open(basemap.pdfSourcePath!);
      logInfo('PDF "${basemap.name}" dibuka untuk tile '
          '(${doc.pages.length} halaman)', tag: 'BASEMAP');
      return doc;
    } catch (e) {
      _openFailed = true;
      logWarn('PDF "${basemap.name}" tidak bisa dibuka untuk tile: $e — '
          'hanya overlay yang tampil', tag: 'BASEMAP');
      return null;
    }
  }

  /// Tutup PDF native (lepas memori renderer). Source tetap bisa dipakai:
  /// tile berikutnya membuka PDF lagi.
  Future<void> closeDocument() async {
    final pending = _doc;
    if (pending == null) return;
    _doc = null;
    final doc = await pending;
    if (doc != null) {
      await _renderer.close(doc.docId);
      logInfo('PDF "${basemap.name}" ditutup', tag: 'BASEMAP');
    }
  }

  /// Tutup untuk selamanya (basemap dihapus).
  Future<void> dispose() async {
    _disposed = true;
    await closeDocument();
  }
}

/// Registri [PdfTileSource] yang hidup: satu per basemap (+ path PDF), paling
/// banyak [maxOpen] sekaligus — PDF yang paling lama tak dipakai ditutup
/// (source-nya tetap bisa dipakai layer yang masih memegangnya).
class PdfTileSources {
  PdfTileSources._();

  static const int maxOpen = 2;
  static final Map<String, PdfTileSource> _sources = {};

  /// Untuk tes: pembuat source.
  static PdfTileSource Function(Basemap) factory = (b) => PdfTileSource(b);

  static String _key(Basemap b) => '${b.id}|${b.pdfSourcePath}';

  static PdfTileSource of(Basemap b) {
    final key = _key(b);
    final existing = _sources.remove(key);
    if (existing != null) {
      _sources[key] = existing; // pindah ke paling baru
      return existing;
    }
    // Basemap sama dengan PDF lain (diimpor ulang): tutup yang lama.
    final stale = _sources.keys.where((k) => k.startsWith('${b.id}|')).toList();
    for (final k in stale) {
      _sources.remove(k)?.closeDocument();
    }
    while (_sources.length >= maxOpen) {
      final oldest = _sources.keys.first;
      _sources.remove(oldest)?.closeDocument();
    }
    return _sources[key] = factory(b);
  }

  /// Tutup PDF basemap [basemapId] (basemap tidak lagi tampil).
  static Future<void> closeDocumentOf(String basemapId) async {
    for (final e in _sources.entries.toList()) {
      if (e.key.startsWith('$basemapId|')) await e.value.closeDocument();
    }
  }

  /// Tutup semua PDF (peta ditutup). Source tetap terdaftar.
  static Future<void> closeAllDocuments() async {
    for (final s in _sources.values.toList()) {
      await s.closeDocument();
    }
  }

  /// Tutup source basemap [basemapId] (dihapus / diganti).
  static Future<void> release(String basemapId) async {
    final keys = _sources.keys.where((k) => k.startsWith('$basemapId|')).toList();
    for (final k in keys) {
      await _sources.remove(k)?.dispose();
    }
  }

  static Future<void> releaseAll() async {
    final all = _sources.values.toList();
    _sources.clear();
    for (final s in all) {
      await s.dispose();
    }
  }
}
