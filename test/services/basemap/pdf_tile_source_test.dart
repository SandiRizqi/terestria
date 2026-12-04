import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/basemap_model.dart';
import 'package:geoform_app/services/basemap/pdf_tile_math.dart';
import 'package:geoform_app/services/basemap/pdf_tile_renderer.dart';
import 'package:geoform_app/services/basemap/pdf_tile_source.dart';
import 'package:geoform_app/services/tile_cache_sqlite_service.dart';

class FakeRenderer implements PdfTileRenderer {
  int opens = 0;
  final List<PageRect> renders = [];
  final List<int> closed = [];
  Object? openError;
  Object? renderError;

  @override
  Future<PdfTileDocument> open(String path) async {
    opens++;
    if (openError != null) throw openError!;
    return const PdfTileDocument(3, [PdfTilePage(22677, 14173.5)]);
  }

  @override
  Future<Uint8List> renderTile(int docId, int page, PageRect area,
      {int sizePx = kPdfTileRenderPx, PdfTileCancel? cancel}) async {
    if (cancel?.isCancelled ?? false) throw const PdfTileCancelled();
    if (renderError != null) throw renderError!;
    renders.add(area);
    return Uint8List.fromList([42]);
  }

  @override
  Future<void> close(int docId) async => closed.add(docId);
}

class FakeCache extends Fake implements TileCacheSqliteService {
  final Map<String, Uint8List> tiles = {};

  @override
  Future<Uint8List?> getTile(
          {required String basemapId, required int z, required int x, required int y}) async =>
      tiles['$basemapId/$z/$x/$y'];

  @override
  Future<void> saveTile(
      {required String basemapId,
      required int z,
      required int x,
      required int y,
      required Uint8List tileData}) async {
    tiles['$basemapId/$z/$x/$y'] = tileData;
  }
}

Basemap ebl() => Basemap(
      id: 'ebl',
      name: 'EBL',
      type: BasemapType.pdf,
      urlTemplate: 'overlay://ebl',
      pdfMinLat: 1.1995745096263335,
      pdfMinLon: 117.9482288470267,
      pdfMaxLat: 1.2484565011281825,
      pdfMaxLon: 118.02590105448198,
      pdfSourcePath: '/docs/basemaps/ebl/source.pdf',
      pdfPageWidthPts: 22676.99528,
      pdfPageHeightPts: 14173.51181,
    );

// Tile z18 di dalam halaman EBL (posisi screenshot user) dan tile di luar.
const inside = (z: 18, x: 216992, y: 130183);
const outside = (z: 18, x: 217500, y: 130183);

void main() {
  late FakeRenderer renderer;
  late FakeCache cache;
  late PdfTileSource source;

  setUp(() {
    renderer = FakeRenderer();
    cache = FakeCache();
    source = PdfTileSource(ebl(), renderer: renderer, cache: cache);
  });

  test('the tiles used in these tests are inside / outside the page', () {
    final geo = source.geo;
    expect(pageRectForTile(inside.z, inside.x, inside.y, geo), isNotNull);
    expect(pageRectForTile(outside.z, outside.x, outside.y, geo), isNull);
  });

  test('a cached tile is returned without rendering', () async {
    cache.tiles['${source.cacheId}/18/${inside.x}/${inside.y}'] = Uint8List.fromList([7]);
    expect(await source.tile(inside.z, inside.x, inside.y), [7]);
    expect(renderer.opens, 0);
    expect(renderer.renders, isEmpty);
  });

  test('a missing tile is rendered from its page area and cached', () async {
    final bytes = await source.tile(inside.z, inside.x, inside.y);
    expect(bytes, [42]);
    final expected = pageRectForTile(inside.z, inside.x, inside.y, source.geo)!;
    expect(renderer.renders.single.left, expected.left);
    expect(renderer.renders.single.width, expected.width);
    expect(cache.tiles['${source.cacheId}/18/${inside.x}/${inside.y}'], [42]);
  });

  test('a tile outside the page is transparent and never rendered', () async {
    final bytes = await source.tile(outside.z, outside.x, outside.y);
    expect(bytes, PdfTileSource.transparentPng);
    expect(renderer.opens, 0);
  });

  test('the PDF is opened once for many tiles', () async {
    await Future.wait([
      source.tile(inside.z, inside.x, inside.y),
      source.tile(inside.z, inside.x + 1, inside.y),
      source.tile(inside.z, inside.x, inside.y + 1),
    ]);
    expect(renderer.opens, 1);
    expect(renderer.renders, hasLength(3));
  });

  test('a failed render is transparent and not cached, so it is retried later', () async {
    renderer.renderError = const PdfTileRenderException('OUT_OF_MEMORY');
    expect(await source.tile(inside.z, inside.x, inside.y), PdfTileSource.transparentPng);
    expect(cache.tiles, isEmpty);
    renderer.renderError = null;
    expect(await source.tile(inside.z, inside.x, inside.y), [42]);
  });

  test('a PDF that cannot be opened gives transparent tiles without reopening', () async {
    renderer.openError = const PdfTileRenderException('RENDER_ERROR');
    expect(await source.tile(inside.z, inside.x, inside.y), PdfTileSource.transparentPng);
    expect(await source.tile(inside.z, inside.x + 1, inside.y), PdfTileSource.transparentPng);
    expect(renderer.opens, 1);
  });

  test('a cancelled tile is not rendered or cached', () async {
    final cancel = PdfTileCancel()..cancel();
    expect(await source.tile(inside.z, inside.x, inside.y, cancel: cancel),
        PdfTileSource.transparentPng);
    expect(renderer.renders, isEmpty);
    expect(cache.tiles, isEmpty);
  });

  test('dispose closes the opened document', () async {
    await source.tile(inside.z, inside.x, inside.y);
    await source.dispose();
    expect(renderer.closed, [3]);
  });

  group('lifecycle (T7)', () {
    test('closeDocument closes the PDF; the next tile opens it again', () async {
      await source.tile(inside.z, inside.x, inside.y);
      await source.closeDocument();
      expect(renderer.closed, [3]);
      expect(await source.tile(inside.z, inside.x + 1, inside.y), [42]);
      expect(renderer.opens, 2);
    });

    test('closeDocument before any tile does nothing', () async {
      await source.closeDocument();
      expect(renderer.closed, isEmpty);
    });

    test('a PDF that failed to open is not retried after closeDocument', () async {
      renderer.openError = const PdfTileRenderException('FILE_NOT_FOUND');
      await source.tile(inside.z, inside.x, inside.y);
      await source.closeDocument();
      renderer.openError = null;
      expect(await source.tile(inside.z, inside.x, inside.y), PdfTileSource.transparentPng);
      expect(renderer.opens, 1);
    });

    test('a document the native side no longer knows is reopened', () async {
      await source.tile(inside.z, inside.x, inside.y);
      renderer.renderError = const PdfTileRenderException('INVALID_DOC');
      expect(await source.tile(inside.z, inside.x + 1, inside.y), PdfTileSource.transparentPng);
      renderer.renderError = null;
      expect(await source.tile(inside.z, inside.x + 1, inside.y), [42]);
      expect(renderer.opens, 2);
    });
  });

  test('the cache id carries the render version', () {
    expect(source.cacheId, 'pdftile_ebl_v${PdfTileSource.renderVersion}');
    expect(PdfTileSource.cacheIdFor('ebl'), source.cacheId);
    expect(source.cacheId, startsWith(PdfTileSource.cachePrefixFor('ebl')));
    expect(PdfTileSource.cachePrefixFor('ebl'), 'pdftile_ebl_');
  });

  test('basemaps without a tile source get no source', () {
    expect(PdfTileSource.canRender(ebl()), isTrue);
    final old = Basemap(id: 'old', name: 'Old', type: BasemapType.pdf, urlTemplate: '');
    expect(PdfTileSource.canRender(old), isFalse);
  });

  group('PdfTileSources registry', () {
    late List<PdfTileSource> made;

    setUp(() {
      made = [];
      PdfTileSources.factory = (b) {
        final s = PdfTileSource(b, renderer: renderer, cache: cache);
        made.add(s);
        return s;
      };
    });

    tearDown(() async {
      await PdfTileSources.releaseAll();
      PdfTileSources.factory = (b) => PdfTileSource(b);
    });

    Basemap other(String id) => ebl().copyWith(id: id, pdfSourcePath: '/docs/basemaps/$id/source.pdf');

    test('the same basemap reuses one source (one open PDF)', () {
      expect(identical(PdfTileSources.of(ebl()), PdfTileSources.of(ebl())), isTrue);
      expect(made, hasLength(1));
    });

    test('at most two sources stay open; the least recently used is closed', () async {
      final a = PdfTileSources.of(other('a'));
      await a.tile(inside.z, inside.x, inside.y); // buka dokumennya
      PdfTileSources.of(other('b'));
      PdfTileSources.of(other('c'));
      await pumpEventQueue();
      expect(renderer.closed, [3], reason: 'a is closed when c arrives');
      expect(made, hasLength(3));
      PdfTileSources.of(other('b'));
      expect(made, hasLength(3), reason: 'b is still open');
      // Layer lama yang masih memegang a tetap bisa minta tile (dibuka lagi).
      expect(await a.tile(inside.z, inside.x, inside.y + 1), [42]);
    });

    test('closeAllDocuments closes every open PDF but keeps the sources', () async {
      final a = PdfTileSources.of(other('a'));
      await a.tile(inside.z, inside.x, inside.y);
      await PdfTileSources.closeAllDocuments();
      expect(renderer.closed, [3]);
      expect(identical(PdfTileSources.of(other('a')), a), isTrue);
    });

    test('closeDocumentOf closes only that basemap', () async {
      final a = PdfTileSources.of(other('a'));
      await a.tile(inside.z, inside.x, inside.y);
      await PdfTileSources.closeDocumentOf('b');
      expect(renderer.closed, isEmpty);
      await PdfTileSources.closeDocumentOf('a');
      expect(renderer.closed, [3]);
    });

    test('a re-imported PDF (new path) replaces the old source', () {
      final first = PdfTileSources.of(ebl());
      final second = PdfTileSources.of(ebl().copyWith(pdfSourcePath: '/new/source.pdf'));
      expect(identical(first, second), isFalse);
      expect(made, hasLength(2));
    });
  });
}
