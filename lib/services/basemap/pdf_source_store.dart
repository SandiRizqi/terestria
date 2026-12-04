import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Salinan PDF basemap di `<documents>/basemaps/<id>/source.pdf`
/// (tasks/spec-pdf-tiles.md A1). Path dari file picker hanya cache sementara
/// yang bisa dibersihkan sistem, sedangkan render per tile butuh PDF-nya
/// selama basemap dipakai.
class PdfSourceStore {
  final Future<Directory> Function() _documentsDir;

  PdfSourceStore({Future<Directory> Function()? documentsDir})
      : _documentsDir = documentsDir ?? getApplicationDocumentsDirectory;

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
}
