import 'dart:async';

import 'package:flutter/services.dart';

import 'pdf_tile_math.dart';

/// Klien renderer tile PDF native (spec-pdf-tiles.md §2.5):
/// Android `PdfTilesPlugin.kt`, iOS `PdfTilesPlugin.swift`.
///
/// Render satu dokumen berjalan SATU PER SATU (renderer PDF native tidak
/// thread-safe), berurutan sesuai permintaan. Permintaan yang dibatalkan
/// sebelum gilirannya tidak pernah dikirim ke native (tile sudah tidak
/// terlihat). Semua kerja berat ada di thread latar native.
class PdfTileRenderer {
  static const String channelName = 'io.github.sandirizqi.terestria/pdf_tiles';
  static const MethodChannel _channel = MethodChannel(channelName);

  /// Antrean per dokumen: Future render terakhir yang sudah dijadwalkan.
  final Map<int, Future<void>> _tails = {};

  Future<PdfTileDocument> open(String path) async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('open', {'path': path});
      final pages = (res!['pages'] as List)
          .cast<Map>()
          .map((p) => PdfTilePage(
                (p['widthPts'] as num).toDouble(),
                (p['heightPts'] as num).toDouble(),
              ))
          .toList();
      return PdfTileDocument(res['docId'] as int, pages);
    } on PlatformException catch (e) {
      throw PdfTileRenderException(e.code, e.message);
    }
  }

  /// PNG [sizePx] x [sizePx] dari [area] halaman [page] (pt, origin kiri-atas).
  /// Melempar [PdfTileCancelled] bila dibatalkan sebelum mulai, atau
  /// [PdfTileRenderException] bila native gagal.
  Future<Uint8List> renderTile(
    int docId,
    int page,
    PageRect area, {
    int sizePx = kPdfTileRenderPx,
    PdfTileCancel? cancel,
  }) {
    final previous = _tails[docId] ?? Future<void>.value();
    final result = previous.then((_) async {
      if (cancel?.isCancelled ?? false) throw const PdfTileCancelled();
      try {
        final bytes = await _channel.invokeMethod<Uint8List>('renderTile', {
          'docId': docId,
          'page': page,
          'left': area.left,
          'top': area.top,
          'width': area.width,
          'height': area.height,
          'sizePx': sizePx,
        });
        if (bytes == null) throw const PdfTileRenderException('RENDER_ERROR', 'empty tile');
        return bytes;
      } on PlatformException catch (e) {
        throw PdfTileRenderException(e.code, e.message);
      }
    });
    // Gagal/batal tidak boleh menahan antrean berikutnya.
    final tail = result.then<void>((_) {}, onError: (_) {});
    _tails[docId] = tail;
    tail.whenComplete(() {
      if (identical(_tails[docId], tail)) _tails.remove(docId);
    });
    return result;
  }

  Future<void> close(int docId) async {
    _tails.remove(docId);
    try {
      await _channel.invokeMethod<void>('close', {'docId': docId});
    } on PlatformException {
      // Dokumen sudah tertutup / tak dikenal: tidak ada yang perlu dilakukan.
    }
  }
}

class PdfTileDocument {
  final int docId;
  final List<PdfTilePage> pages;
  const PdfTileDocument(this.docId, this.pages);
}

class PdfTilePage {
  final double widthPts;
  final double heightPts;
  const PdfTilePage(this.widthPts, this.heightPts);
}

/// Penanda batal untuk satu permintaan tile (dipicu flutter_map saat tile
/// keluar dari layar).
class PdfTileCancel {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
}

class PdfTileCancelled implements Exception {
  const PdfTileCancelled();
  @override
  String toString() => 'PdfTileCancelled';
}

/// Kegagalan native; [code]: FILE_NOT_FOUND, OUT_OF_MEMORY, RENDER_ERROR,
/// INVALID_PAGE, INVALID_DOC.
class PdfTileRenderException implements Exception {
  final String code;
  final String? message;
  const PdfTileRenderException(this.code, [this.message]);
  @override
  String toString() => 'PdfTileRenderException($code: ${message ?? ''})';
}
