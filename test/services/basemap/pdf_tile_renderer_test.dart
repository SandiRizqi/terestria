import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/basemap/pdf_tile_math.dart';
import 'package:geoform_app/services/basemap/pdf_tile_renderer.dart';

const _channel = MethodChannel(PdfTileRenderer.channelName);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> calls;
  // Render native palsu: selesai saat completer di-complete (urutan teruji).
  late List<Completer<Object?>> pending;

  setUp(() {
    calls = [];
    pending = [];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'open':
          return {
            'docId': 7,
            'pages': [
              {'widthPts': 842.0, 'heightPts': 595.0},
            ],
          };
        case 'renderTile':
          final c = Completer<Object?>();
          pending.add(c);
          return c.future;
        case 'close':
          return null;
      }
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('open returns the document id and page sizes', () async {
    final doc = await PdfTileRenderer().open('/docs/basemaps/a/source.pdf');
    expect(doc.docId, 7);
    expect(doc.pages.single.widthPts, 842);
    expect(calls.single.arguments, {'path': '/docs/basemaps/a/source.pdf'});
  });

  test('renderTile sends the page area and returns the PNG bytes', () async {
    final r = PdfTileRenderer();
    final f = r.renderTile(7, 0, const PageRect(10, 20, 30, 40));
    await pumpEventQueue();
    expect(calls.single.method, 'renderTile');
    expect(calls.single.arguments, {
      'docId': 7,
      'page': 0,
      'left': 10.0,
      'top': 20.0,
      'width': 30.0,
      'height': 40.0,
      'sizePx': kPdfTileRenderPx,
    });
    pending.single.complete(Uint8List.fromList([1, 2, 3]));
    expect(await f, [1, 2, 3]);
  });

  test('renders of one document run one at a time, in order', () async {
    final r = PdfTileRenderer();
    final a = r.renderTile(7, 0, const PageRect(0, 0, 1, 1));
    final b = r.renderTile(7, 0, const PageRect(1, 1, 1, 1));
    await pumpEventQueue();
    expect(calls, hasLength(1), reason: 'b waits until a is done');
    pending[0].complete(Uint8List.fromList([1]));
    await a;
    await pumpEventQueue();
    expect(calls, hasLength(2));
    pending[1].complete(Uint8List.fromList([2]));
    expect(await b, [2]);
  });

  test('a cancelled request that has not started never reaches native', () async {
    final r = PdfTileRenderer();
    final first = r.renderTile(7, 0, const PageRect(0, 0, 1, 1));
    final cancel = PdfTileCancel();
    final second = r.renderTile(7, 0, const PageRect(1, 1, 1, 1), cancel: cancel);
    cancel.cancel();
    await pumpEventQueue();
    pending.single.complete(Uint8List(0)); // render pertama sedang berjalan
    await first;
    await expectLater(second, throwsA(isA<PdfTileCancelled>()));
    expect(calls.where((c) => c.method == 'renderTile'), hasLength(1));
  });

  test('a native failure becomes a typed exception with its code', () async {
    messenger.setMockMethodCallHandler(_channel, (call) async {
      throw PlatformException(code: 'OUT_OF_MEMORY', message: 'no memory');
    });
    final f = PdfTileRenderer().renderTile(7, 0, const PageRect(0, 0, 1, 1));
    await expectLater(
      f,
      throwsA(isA<PdfTileRenderException>().having((e) => e.code, 'code', 'OUT_OF_MEMORY')),
    );
  });

  test('a failed render does not block the next one', () async {
    var n = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      n++;
      if (n == 1) throw PlatformException(code: 'RENDER_ERROR');
      return Uint8List.fromList([9]);
    });
    final r = PdfTileRenderer();
    final a = r.renderTile(7, 0, const PageRect(0, 0, 1, 1));
    final b = r.renderTile(7, 0, const PageRect(0, 0, 1, 1));
    await expectLater(a, throwsA(isA<PdfTileRenderException>()));
    expect(await b, [9]);
  });

  test('close is sent to native', () async {
    await PdfTileRenderer().close(7);
    expect(calls.single.method, 'close');
    expect(calls.single.arguments, {'docId': 7});
  });
}
