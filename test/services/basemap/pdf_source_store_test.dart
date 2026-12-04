import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/basemap_model.dart';
import 'package:geoform_app/services/basemap/pdf_source_store.dart';
import 'package:geoform_app/services/basemap/pdf_tile_renderer.dart';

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

  group('migrate (old PDF basemaps, spec C1/C2)', () {
    late List<String> pageReads;
    late List<Basemap> saved;

    PdfSourceStore migrating({PdfTilePage? page}) => PdfSourceStore(
          documentsDir: () async => docs,
          readPageSize: (path) async {
            pageReads.add(path);
            return page;
          },
          saveBasemap: (b) async => saved.add(b),
        );

    Basemap old(String id, {String? pdfPath}) => Basemap(
          id: id,
          name: 'Old $id',
          type: BasemapType.pdf,
          urlTemplate: 'overlay://$id',
          pdfPath: pdfPath,
          pdfOverlayImagePath: '/x/$id/overlay.png',
          pdfMinLat: 1.0,
          pdfMinLon: 117.0,
          pdfMaxLat: 1.1,
          pdfMaxLon: 117.1,
        );

    setUp(() {
      pageReads = [];
      saved = [];
    });

    test('an old basemap whose PDF still exists gets a copy, page size and is saved', () async {
      final pdf = await picked('old.pdf', [9, 9]);
      final store = migrating(page: const PdfTilePage(2000, 1500));
      final b = await store.migrate(old('o1', pdfPath: pdf.path));
      expect(b, isNotNull);
      expect(b!.pdfSourcePath, '${docs.path}/basemaps/o1/source.pdf');
      expect(await File(b.pdfSourcePath!).readAsBytes(), [9, 9]);
      expect(b.pdfPageWidthPts, 2000);
      expect(b.pdfPageHeightPts, 1500);
      expect(b.hasPdfTileSource, isTrue);
      expect(pageReads, [b.pdfSourcePath]);
      expect(saved.single.pdfSourcePath, b.pdfSourcePath);
    });

    test('an old basemap whose PDF is gone stays overlay-only, nothing saved', () async {
      final store = migrating(page: const PdfTilePage(2000, 1500));
      expect(await store.migrate(old('o2', pdfPath: '${docs.path}/gone.pdf')), isNull);
      expect(await store.migrate(old('o3')), isNull);
      expect(saved, isEmpty);
      expect(await Directory('${docs.path}/basemaps/o2').exists(), isFalse);
    });

    test('a PDF whose page cannot be read stays overlay-only and the copy is removed', () async {
      final pdf = await picked('broken.pdf', [0]);
      final store = migrating(page: null);
      expect(await store.migrate(old('o4', pdfPath: pdf.path)), isNull);
      expect(saved, isEmpty);
      expect(await File('${docs.path}/basemaps/o4/source.pdf').exists(), isFalse);
    });

    test('a basemap that already has a tile source is returned as is', () async {
      final store = migrating(page: const PdfTilePage(1, 1));
      final ready = old('o5').copyWith(
          pdfSourcePath: '/s.pdf', pdfPageWidthPts: 10, pdfPageHeightPts: 10);
      expect(await store.migrate(ready), same(ready));
      expect(pageReads, isEmpty);
    });

    test('a failed migration is not retried in the same session', () async {
      final store = migrating(page: const PdfTilePage(2000, 1500));
      final b = old('o6', pdfPath: '${docs.path}/later.pdf');
      expect(await store.migrate(b), isNull);
      await picked('later.pdf', [1]);
      expect(await store.migrate(b), isNull);
      expect(pageReads, isEmpty);
    });
  });

  group('deleteBasemapDir (spec D1)', () {
    test('removes the basemap folder with its PDF copy and overlay', () async {
      final path = await store.saveSource('del', (await picked('d.pdf', [1])).path);
      await File('${docs.path}/basemaps/del/overlay.png').writeAsBytes([2]);
      await store.deleteBasemapDir('del');
      expect(await File(path).exists(), isFalse);
      expect(await Directory('${docs.path}/basemaps/del').exists(), isFalse);
      expect(await Directory('${docs.path}/basemaps').exists(), isTrue);
    });

    test('a missing folder is fine', () async {
      await store.deleteBasemapDir('never');
    });

    test('ids that could escape the basemaps folder are refused', () async {
      await Directory('${docs.path}/basemaps/keep').create(recursive: true);
      for (final bad in ['', '.', '..', '../x', 'a/b', r'a\b']) {
        await expectLater(store.deleteBasemapDir(bad), throwsArgumentError, reason: bad);
      }
      expect(await Directory('${docs.path}/basemaps/keep').exists(), isTrue);
    });
  });
}
