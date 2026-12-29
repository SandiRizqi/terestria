import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/ar/ar_mesh.dart';
import 'package:geoform_app/services/ar/ribbon.dart';

const blue = Color(0xFF1565C0);

List<List<double>> verts(ArMesh m) =>
    [for (var i = 0; i < m.positions.length; i += 3) m.positions.sublist(i, i + 3).toList()];

/// Luas bertanda tiap segitiga dilihat dari atas: positif = menghadap ke atas (CCW).
Iterable<double> facing(ArMesh m) sync* {
  final v = verts(m);
  for (var i = 0; i < m.indices.length; i += 3) {
    final a = v[m.indices[i]], b = v[m.indices[i + 1]], c = v[m.indices[i + 2]];
    // komponen y dari (b-a) x (c-a)
    yield (b[2] - a[2]) * (c[0] - a[0]) - (b[0] - a[0]) * (c[2] - a[2]);
  }
}

double area(List<ArMesh> ms) => ms.expand(facing).fold(0.0, (s, a) => s + a / 2);

void main() {
  test('pita lurus ke utara: lebar 1,5 m, rebah, utara = -Z', () {
    final ms = buildRibbon([const GroundPoint(0, 0), const GroundPoint(0, 10)], width: 1.5, color: blue, fadeMeters: 0);
    final all = ms.expand(verts).toList();
    expect(all.map((v) => v[0]).reduce(math.min), closeTo(-0.75, 1e-6));
    expect(all.map((v) => v[0]).reduce(math.max), closeTo(0.75, 1e-6));
    expect(all.map((v) => v[2]).reduce(math.min), closeTo(-10, 1e-6));
    expect(all.every((v) => v[1] == 0), isTrue);
    expect(area(ms), closeTo(15, 1e-4));
  });

  test('semua segitiga menghadap ke atas, juga di belokan dan putar balik', () {
    final paths = [
      [const GroundPoint(0, 0), const GroundPoint(0, 40), const GroundPoint(20, 40)],
      [const GroundPoint(0, 0), const GroundPoint(0, 40), const GroundPoint(-20, 30), const GroundPoint(-25, 60)],
      [const GroundPoint(0, 0), const GroundPoint(0, 30), const GroundPoint(0.5, 0)],
    ];
    for (final p in paths) {
      final ms = buildRibbon(p, width: 1.5, color: blue);
      expect(ms, isNotEmpty);
      expect(ms.expand(facing).every((a) => a >= -1e-6), isTrue, reason: '$p');
      expect(ms.expand((m) => m.positions).every((v) => v.isFinite), isTrue);
    }
  });

  test('belokan 90 derajat tidak menyisakan celah', () {
    final ms = buildRibbon([const GroundPoint(0, 0), const GroundPoint(0, 40), const GroundPoint(20, 40)],
        width: 1.5, color: blue);
    // Sudut luar dan dalam bertemu di garis bagi sudut, jadi luasnya sama dengan panjang x lebar.
    expect(area(ms), closeTo(60 * 1.5, 0.01));
  });

  test('memudar di ujung, penuh di dekat user', () {
    final ms = buildRibbon([const GroundPoint(0, 0), const GroundPoint(0, 60)], width: 1.5, color: blue, fadeMeters: 20);
    double near(ArMesh m) => verts(m).map((v) => -v[2]).reduce(math.min);
    final sorted = [...ms]..sort((a, b) => near(a).compareTo(near(b)));
    expect(sorted.first.color.a, closeTo(blue.a, 0.01));
    expect(sorted.last.color.a, lessThan(0.3));
    for (var i = 1; i < sorted.length; i++) {
      expect(sorted[i].color.a, lessThanOrEqualTo(sorted[i - 1].color.a + 1e-9));
    }
  });

  test('titik ganda dan jalur kosong aman', () {
    expect(buildRibbon(const [], width: 1.5, color: blue), isEmpty);
    expect(buildRibbon([const GroundPoint(1, 1), const GroundPoint(1, 1)], width: 1.5, color: blue), isEmpty);
    expect(
        area(buildRibbon([const GroundPoint(0, 0), const GroundPoint(0, 5), const GroundPoint(0, 5), const GroundPoint(0, 10)],
            width: 2, color: blue)),
        closeTo(20, 1e-4));
  });
}
