import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'basemap/pdf_tile_renderer.dart';

/// Cara melaporkan satu error framework ke Crashlytics.
enum CrashReport { fatal, nonFatal, skip }

/// Error saat memuat gambar (tile peta, foto) tidak menutup app. Gagal jaringan
/// dan tile yang dibatalkan adalah keadaan normal (HP offline, peta digeser):
/// tidak dilaporkan. Gambar rusak tetap terlihat sebagai non-fatal. Selain itu
/// tetap fatal.
CrashReport classifyFlutterError(FlutterErrorDetails details) {
  if (details.library != 'image resource service') return CrashReport.fatal;
  final e = details.exception;
  if (e is http.ClientException ||
      e is SocketException ||
      e is HttpException ||
      e is TimeoutException ||
      e is PdfTileCancelled) {
    return CrashReport.skip;
  }
  return CrashReport.nonFatal;
}
