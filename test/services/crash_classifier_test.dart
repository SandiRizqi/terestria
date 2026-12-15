import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/basemap/pdf_tile_renderer.dart';
import 'package:geoform_app/services/crash_classifier.dart';
import 'package:http/http.dart' as http;

FlutterErrorDetails _image(Object e) =>
    FlutterErrorDetails(exception: e, library: 'image resource service');

void main() {
  group('error memuat gambar', () {
    test('gagal jaringan dan tile batal tidak dilaporkan', () {
      for (final e in <Object>[
        http.ClientException('Failed host lookup'),
        const SocketException('Failed host lookup'),
        const HttpException('Connection closed'),
        TimeoutException('tile'),
        const PdfTileCancelled(),
      ]) {
        expect(classifyFlutterError(_image(e)), CrashReport.skip, reason: '$e');
      }
    });

    test('gambar rusak dilaporkan sebagai non-fatal', () {
      expect(classifyFlutterError(_image(Exception('Invalid image data'))),
          CrashReport.nonFatal);
    });
  });

  test('error lain tetap fatal', () {
    expect(
        classifyFlutterError(FlutterErrorDetails(
            exception: StateError('x'), library: 'widgets library')),
        CrashReport.fatal);
    expect(
        classifyFlutterError(FlutterErrorDetails(
            exception: http.ClientException('x'), library: 'widgets library')),
        CrashReport.fatal);
  });
}
