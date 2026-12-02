import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/widgets/map/layer_label_marker.dart';
import 'package:latlong2/latlong.dart';

/// Label layer di peta: lebar mengikuti teks (maks [kLayerLabelMaxWidth]),
/// teks panjang turun ke 2 baris, baru dipotong "…" setelah baris kedua.
/// Dulu kotaknya tetap 32 px sehingga label > ±5 huruf terpotong.
void main() {
  group('layerLabelLayout', () {
    test('label pendek: satu baris, lebar mengikuti teks (bukan 32 px tetap)',
        () {
      final short = layerLabelLayout('Blok A');
      final longer = layerLabelLayout('Blok A-12 Utara');
      expect(short.truncated, isFalse);
      expect(short.size.width, greaterThan(32),
          reason: '6 huruf tidak muat di kotak lama 32 px');
      expect(short.size.width, lessThan(kLayerLabelMaxWidth));
      expect(longer.size.width, greaterThan(short.size.width));
      expect(longer.size.height, short.size.height,
          reason: 'masih satu baris');
    });

    test('label panjang: lebar maks, dua baris, tetap utuh', () {
      final one = layerLabelLayout('Blok A');
      final two = layerLabelLayout('Kebun Sei Rokan Afdeling III');
      expect(two.size.width, kLayerLabelMaxWidth);
      expect(two.size.height, greaterThan(one.size.height));
      expect(two.truncated, isFalse,
          reason: 'muat dalam dua baris → tidak dipotong');
    });

    test('label sangat panjang: dipotong setelah baris kedua', () {
      final huge = layerLabelLayout(
          'Kebun Sei Rokan Afdeling III Blok C-12 Tanaman Menghasilkan '
          'Tahun Tanam 2009 Topografi Berbukit');
      final two = layerLabelLayout('Kebun Sei Rokan Afdeling III');
      expect(huge.truncated, isTrue);
      expect(huge.size.width, kLayerLabelMaxWidth);
      expect(huge.size.height, two.size.height, reason: 'maks dua baris');
    });

    test('teks kosong / satu huruf tetap punya lebar minimum', () {
      expect(layerLabelLayout('').size.width, kLayerLabelMinWidth);
      expect(layerLabelLayout('7').size.width,
          greaterThanOrEqualTo(kLayerLabelMinWidth));
    });

    test('skala font besar → kotak ikut membesar', () {
      final normal = layerLabelLayout('Blok A');
      final big = layerLabelLayout('Blok A',
          textScaler: const TextScaler.linear(1.3));
      expect(big.size.width, greaterThan(normal.size.width));
      expect(big.size.height, greaterThan(normal.size.height));
    });
  });

  group('buildLayerLabelMarker', () {
    test('marker seukuran label + jarak ke titik, menempel di bawah-tengah',
        () {
      final layout = layerLabelLayout('Kebun Sei Rokan');
      final marker = buildLayerLabelMarker(
          const LatLng(-2.5, 112.5), 'Kebun Sei Rokan');
      expect(marker.point, const LatLng(-2.5, 112.5));
      expect(marker.width, layout.size.width);
      expect(marker.height, layout.size.height + kLayerLabelGap);
      expect(marker.alignment, Alignment.bottomCenter);
    });

    testWidgets('label tampil utuh tanpa overflow', (tester) async {
      const label = 'Kebun Sei Rokan Afdeling III';
      final marker = buildLayerLabelMarker(const LatLng(0, 0), label);
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: SizedBox(
            width: marker.width,
            height: marker.height,
            child: marker.child,
          ),
        ),
      ));
      final text = tester.widget<Text>(find.text(label));
      expect(text.maxLines, 2);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(tester.takeException(), isNull);
    });
  });

  group('layerLabelAnchors (titik label, sama di peta koleksi & navigasi)', () {
    test('titik, garis (tengah), poligon (rata-rata ring luar)', () {
      expect(layerLabelAnchors({'type': 'Point', 'coordinates': [106.8, -6.2]}),
          [const LatLng(-6.2, 106.8)]);
      expect(
          layerLabelAnchors({
            'type': 'LineString',
            'coordinates': [[0, 0], [1, 1], [2, 2]],
          }),
          [const LatLng(1, 1)]);
      expect(
          layerLabelAnchors({
            'type': 'Polygon',
            'coordinates': [
              [[0, 0], [2, 0], [2, 2], [0, 2]],
            ],
          }),
          [const LatLng(1, 1)]);
    });

    test('multi-geometri: satu label per bagian', () {
      expect(
          layerLabelAnchors({
            'type': 'MultiPoint',
            'coordinates': [[1, 2], [3, 4]],
          }),
          [const LatLng(2, 1), const LatLng(4, 3)]);
      expect(
          layerLabelAnchors({
            'type': 'MultiPolygon',
            'coordinates': [
              [[[0, 0], [2, 0], [2, 2], [0, 2]]],
              [[[10, 10], [12, 10], [12, 12], [10, 12]]],
            ],
          }),
          [const LatLng(1, 1), const LatLng(11, 11)]);
    });

    test('geometri rusak atau terlalu pendek → tanpa label, tidak melempar', () {
      expect(layerLabelAnchors({'type': 'Point', 'coordinates': 'x'}), isEmpty);
      expect(layerLabelAnchors({'type': 'LineString', 'coordinates': [[0, 0]]}), isEmpty);
      expect(layerLabelAnchors({'type': 'GeometryCollection'}), isEmpty);
    });
  });

  group('label di peta (gaya tema aplikasi)', () {
    // Tema Terestria memakai font Inter (lebih lebar dari font bawaan yang
    // dipakai mengukur kotak). Dulu teks mewarisi gaya tema sehingga lebih
    // lebar dari kotaknya: "123" turun ke baris kedua yang terpotong dan
    // hanya "12" yang terlihat.
    Future<RenderParagraph> pumpLabel(WidgetTester tester, String label) async {
      final marker = buildLayerLabelMarker(const LatLng(0, 0), label);
      await tester.pumpWidget(MaterialApp(
        home: DefaultTextStyle(
          // Gaya turunan yang tidak ikut diukur (seperti font Inter dari tema).
          style: const TextStyle(letterSpacing: 6, fontSize: 30),
          child: Center(
            child: SizedBox(
              width: marker.width,
              height: marker.height,
              child: marker.child,
            ),
          ),
        ),
      ));
      return tester.renderObject<RenderParagraph>(find.text(label));
    }

    testWidgets('angka 3 digit tampil utuh dalam satu baris', (tester) async {
      final paragraph = await pumpLabel(tester, '123');
      final boxes = paragraph.getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 3));
      expect(boxes.map((b) => b.top).toSet(), hasLength(1),
          reason: 'ketiga digit di baris yang sama');
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(paragraph.size.height,
          lessThanOrEqualTo(layerLabelLayout('123').size.height));
    });

    testWidgets('teks label tidak mewarisi gaya tema', (tester) async {
      final paragraph = await pumpLabel(tester, '45');
      final style = (paragraph.text as TextSpan).style!;
      expect(style.letterSpacing, isNull);
      expect(style.fontSize, 10);
    });
  });
}
