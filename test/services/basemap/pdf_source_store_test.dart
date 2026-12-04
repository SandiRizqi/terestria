import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/basemap_model.dart';
import 'package:geoform_app/services/basemap/pdf_source_store.dart';

void main() {
  late Directory docs;
  late PdfSourceStore store;

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('pdf_source_store_');
    store = PdfSourceStore(documentsDir: () async => docs);
  });

  tearDown(() => docs.delete(recursive: true));

  Future<File> picked(String name, List<int> bytes) async {
    final f = File('${docs.path}/picker_cache/$name');
    await f.create(recursive: true);
    return f.writeAsBytes(bytes);
  }

  test('saveSource copies the picked PDF into the basemap folder', () async {
    final pdf = await picked('map.pdf', [1, 2, 3]);
    final path = await store.saveSource('abc', pdf.path);
    expect(path, '${docs.path}/basemaps/abc/source.pdf');
    expect(await File(path).readAsBytes(), [1, 2, 3]);
    // File asal (cache file picker) tidak diubah.
    expect(await pdf.exists(), isTrue);
  });

  test('saveSource keeps a PDF that is already in place', () async {
    final first = await store.saveSource('abc', (await picked('a.pdf', [5])).path);
    final again = await store.saveSource('abc', first);
    expect(again, first);
    expect(await File(again).readAsBytes(), [5]);
  });

  test('saveSource throws when the picked PDF is gone', () async {
    expect(
      () => store.saveSource('abc', '${docs.path}/missing.pdf'),
      throwsA(isA<FileSystemException>()),
    );
  });

  group('Basemap tile source fields', () {
    Basemap pdf({String? source, double? w, double? h}) => Basemap(
          id: 'abc',
          name: 'EBL',
          type: BasemapType.pdf,
          urlTemplate: 'overlay://abc',
          pdfSourcePath: source,
          pdfPageWidthPts: w,
          pdfPageHeightPts: h,
          pdfMinLat: 1.19,
          pdfMinLon: 117.94,
          pdfMaxLat: 1.25,
          pdfMaxLon: 118.03,
        );

    test('survive a JSON round trip', () {
      final b = Basemap.fromJson(pdf(source: '/s.pdf', w: 842, h: 595).toJson());
      expect(b.pdfSourcePath, '/s.pdf');
      expect(b.pdfPageWidthPts, 842);
      expect(b.pdfPageHeightPts, 595);
      expect(b.hasPdfTileSource, isTrue);
    });

    test('are empty for basemaps saved before tiles existed', () {
      final old = pdf().toJson()
        ..remove('pdfSourcePath')
        ..remove('pdfPageWidthPts')
        ..remove('pdfPageHeightPts');
      final b = Basemap.fromJson(old);
      expect(b.pdfSourcePath, isNull);
      expect(b.hasPdfTileSource, isFalse);
    });

    test('copyWith keeps them', () {
      final b = pdf(source: '/s.pdf', w: 1, h: 2).copyWith(name: 'Other');
      expect(b.pdfSourcePath, '/s.pdf');
      expect(b.pdfPageWidthPts, 1);
    });
  });
}
