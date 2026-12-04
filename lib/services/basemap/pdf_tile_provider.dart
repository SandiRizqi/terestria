import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';

import 'pdf_tile_renderer.dart';
import 'pdf_tile_source.dart';

/// `TileProvider` flutter_map untuk basemap PDF per tile
/// (tasks/spec-pdf-tiles.md §2.3). Kerjanya di [PdfTileSource]; provider ini
/// hanya jembatan ke `ImageProvider` dan meneruskan pembatalan (tile keluar
/// layar sebelum selesai dirender → tidak dirender).
class PdfTileProvider extends TileProvider {
  final PdfTileSource source;

  PdfTileProvider(this.source);

  @override
  bool get supportsCancelLoading => true;

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) {
    final cancel = PdfTileCancel();
    cancelLoading.then((_) => cancel.cancel()).ignore();
    return _PdfTileImage(source, coordinates, cancel);
  }

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _PdfTileImage(source, coordinates, PdfTileCancel());

  // Source hidup di PdfTileSources, bukan milik provider: TileLayer membuang
  // provider setiap kali dibangun ulang, PDF tetap terbuka.
}

class _PdfTileImage extends ImageProvider<_PdfTileImage> {
  final PdfTileSource source;
  final TileCoordinates coordinates;
  final PdfTileCancel cancel;

  _PdfTileImage(this.source, this.coordinates, this.cancel);

  @override
  Future<_PdfTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_PdfTileImage>(this);

  @override
  ImageStreamCompleter loadImage(_PdfTileImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _load(decode),
      scale: 1.0,
      debugLabel: '${source.cacheId}/${coordinates.z}/${coordinates.x}/${coordinates.y}',
    );
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await source.tile(
      coordinates.z,
      coordinates.x,
      coordinates.y,
      cancel: cancel,
    );
    // Tile batal = gagal (bukan gambar transparan): ImageCache tidak
    // menyimpan kegagalan, jadi tile dirender saat muncul lagi.
    if (cancel.isCancelled) throw const PdfTileCancelled();
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is _PdfTileImage &&
      other.source.cacheId == source.cacheId &&
      other.source.basemap.pdfSourcePath == source.basemap.pdfSourcePath &&
      other.coordinates == coordinates;

  @override
  int get hashCode =>
      Object.hash(source.cacheId, source.basemap.pdfSourcePath, coordinates);
}
