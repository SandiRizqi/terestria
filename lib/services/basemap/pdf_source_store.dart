import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../models/basemap_model.dart';
import '../../utils/app_logger.dart';
import '../basemap_service.dart';
import 'pdf_tile_renderer.dart';

/// Ukuran halaman 1 PDF di [path]; null bila tidak terbaca.
typedef PdfPageSizeReader = Future<PdfTilePage?> Function(String path);

/// Salinan PDF basemap di `<documents>/basemaps/<id>/source.pdf`
/// (tasks/spec-pdf-tiles.md A1). Path dari file picker hanya cache sementara
/// yang bisa dibersihkan sistem, sedangkan render per tile butuh PDF-nya
/// selama basemap dipakai.
class PdfSourceStore {
  final Future<Directory> Function() _documentsDir;
  final PdfPageSizeReader _readPageSize;
  final Future<void> Function(Basemap) _saveBasemap;

  /// Basemap yang migrasinya gagal di sesi ini (tidak dicoba lagi).
  final Set<String> _noSource = {};

  PdfSourceStore({
    Future<Directory> Function()? documentsDir,
    PdfPageSizeReader? readPageSize,
    Future<void> Function(Basemap)? saveBasemap,
  })  : _documentsDir = documentsDir ?? getApplicationDocumentsDirectory,
        _readPageSize = readPageSize ?? _nativePageSize,
        _saveBasemap = saveBasemap ?? BasemapService().saveBasemap;

  /// Satu instance untuk app: menyimpan daftar migrasi gagal per sesi.
  static final PdfSourceStore shared = PdfSourceStore();

  static Future<PdfTilePage?> _nativePageSize(String path) async {
    final renderer = PdfTileRenderer();
    final doc = await renderer.open(path);
    await renderer.close(doc.docId);
    return doc.pages.isEmpty ? null : doc.pages.first;
  }

  static const String fileName = 'source.pdf';

  Future<Directory> basemapDir(String basemapId) async =>
      Directory('${(await _documentsDir()).path}/basemaps/$basemapId');

  /// Salin [pdfPath] ke folder basemap dan kembalikan path salinannya. Bila
  /// [pdfPath] sudah salinan itu, tidak disalin ulang. Melempar
  /// [FileSystemException] bila PDF asal tidak ada.
  Future<String> saveSource(String basemapId, String pdfPath) async {
    final dir = await basemapDir(basemapId);
    final target = File('${dir.path}/$fileName');
    if (File(pdfPath).absolute.path == target.absolute.path && await target.exists()) {
      return target.path;
    }
    final source = File(pdfPath);
    if (!await source.exists()) {
      throw FileSystemException('PDF file not found', pdfPath);
    }
    await dir.create(recursive: true);
    // Tulis ke berkas sementara lalu rename: salinan setengah jadi (app mati
    // di tengah) tidak pernah terlihat sebagai source.pdf.
    final tmp = File('${target.path}.tmp');
    await source.copy(tmp.path);
    await tmp.rename(target.path);
    return target.path;
  }

  /// Basemap PDF lama (tanpa salinan PDF) → salin `pdfPath` lama ke folder
  /// basemap, baca ukuran halaman, simpan (spec C1). Bila PDF lama sudah tidak
  /// ada / tidak terbaca → null, basemap tetap overlay saja (C2). Basemap yang
  /// sudah punya sumber tile dikembalikan apa adanya.
  Future<Basemap?> migrate(Basemap b) async {
    if (b.hasPdfTileSource) return b;
    if (!b.hasPdfGeoreferencing || _noSource.contains(b.id)) return null;

    final oldPdf = b.pdfPath;
    if (oldPdf == null || !await File(oldPdf).exists()) {
      _noSource.add(b.id);
      logInfo('PDF asli "${b.name}" tidak ada lagi — tetap overlay saja '
          '(impor ulang untuk tampilan tajam)', tag: 'BASEMAP');
      return null;
    }

    String? copy;
    try {
      copy = await saveSource(b.id, oldPdf);
      final page = await _readPageSize(copy);
      if (page == null || page.widthPts <= 0 || page.heightPts <= 0) {
        throw const FormatException('page size unavailable');
      }
      final migrated = b.copyWith(
        pdfSourcePath: copy,
        pdfPageWidthPts: page.widthPts,
        pdfPageHeightPts: page.heightPts,
      );
      await _saveBasemap(migrated);
      logInfo('Basemap PDF lama "${b.name}" kini memakai tile tajam', tag: 'BASEMAP');
      return migrated;
    } catch (e) {
      _noSource.add(b.id);
      if (copy != null) {
        try {
          await File(copy).delete();
        } catch (_) {}
      }
      logInfo('PDF "${b.name}" tidak bisa dipakai untuk tile: $e — tetap overlay saja',
          tag: 'BASEMAP');
      return null;
    }
  }

  /// Hapus folder `basemaps/<id>/` (salinan PDF + overlay) — spec D1.
  /// [basemapId] yang bisa keluar dari folder basemaps ditolak.
  Future<void> deleteBasemapDir(String basemapId) async {
    if (basemapId.isEmpty ||
        basemapId == '.' ||
        basemapId == '..' ||
        basemapId.contains('/') ||
        basemapId.contains(r'\')) {
      throw ArgumentError.value(basemapId, 'basemapId', 'not a basemap folder name');
    }
    final dir = await basemapDir(basemapId);
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
