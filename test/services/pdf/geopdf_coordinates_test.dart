import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/geopdf_service.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('geopdf'));
  tearDown(() => dir.delete(recursive: true));

  Future<Map<String, dynamic>> read(String body) async {
    final file = File('${dir.path}/peta.pdf');
    await file.writeAsString('%PDF-1.7\n$body\n%%EOF');
    return GeoPdfService.extractCoordinates(file.path);
  }

  test('GPTS terbaca walau ada /BBox gambar kecil sebelumnya', () async {
    final got = await read('5 0 obj <</Type/XObject/Subtype/Form/BBox [0 0 100 50]>> stream endstream endobj\n'
        '6 0 obj <</Type/Measure/Subtype/GEO/GPTS[-2.5 111 -2.4 111 -2.4 111.2 -2.5 111.2]>> endobj');
    expect(got['bounds'], {'min_lat': -2.5, 'max_lat': -2.4, 'min_lon': 111.0, 'max_lon': 111.2});
  });

  test('/BBox gambar, pola, atau bingkai peta bukan koordinat', () async {
    for (final body in [
      '5 0 obj <</Type/XObject/Subtype/Form/BBox [0 0 100 50]>> stream endstream endobj',
      '5 0 obj <</Subtype /Form /BBox [10 20 100 50] /Resources <</Font <<>> >> >> stream endstream endobj',
      '5 0 obj <</PatternType 1/BBox [1 1 9 9]>> endobj',
      '5 0 obj <</Type/Page/VP[<</Type/Viewport/BBox[20 30 170 160]/Measure 9 0 R>>]>> endobj',
    ]) {
      final got = await read(body);
      expect(got['success'], isFalse, reason: body);
      expect(got['message'], contains('Enter the corner coordinates manually'));
    }
  });

  test('/BBox di objek georeferensi tetap dipakai', () async {
    final got = await read('5 0 obj <</Type/LGIDict/BBox [111 -2.5 111.2 -2.4]>> endobj');
    expect(got['bounds'], {'min_lat': -2.5, 'max_lat': -2.4, 'min_lon': 111.0, 'max_lon': 111.2});
  });
}
