import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/ar/ar_alignment.dart';
import 'package:geoform_app/services/ar/ar_mesh.dart';
import 'package:geoform_app/screens/ar/widgets/camera_inset_map.dart';
import 'package:geoform_app/services/ar/nearby_source.dart';
import 'package:geoform_app/services/ar/record_scene.dart';

import '../support/ar_fixtures.dart';

const _red = Color(0xFFCC0000);
const _me = GroundPoint(0, 0);

FieldFeature feature(String id, FieldShape shape, List<List<(double, double)>> parts, {Color color = _red}) =>
    FieldFeature(
      id: id,
      name: id,
      shape: shape,
      color: color,
      parts: [
        for (final p in parts) [for (final (e, n) in p) testFrame.toLatLng(GroundPoint(e, n))]
      ],
    );

/// Arah hadap segitiga: y normalnya, dan apakah menjauhi [center].
(double, double) _normal(ArMesh m, int t, GroundPoint center) {
  List<double> v(int k) => m.positions.sublist(m.indices[t + k] * 3, m.indices[t + k] * 3 + 3);
  final a = v(0), b = v(1), c = v(2);
  final u = [for (var i = 0; i < 3; i++) b[i] - a[i]], w = [for (var i = 0; i < 3; i++) c[i] - a[i]];
  final nx = u[1] * w[2] - u[2] * w[1], ny = u[2] * w[0] - u[0] * w[2], nz = u[0] * w[1] - u[1] * w[0];
  final cx = (a[0] + b[0] + c[0]) / 3 - center.east, cz = (a[2] + b[2] + c[2]) / 3 + center.north;
  return (ny, nx * cx + nz * cz);
}

void main() {
  test('hanya yang di dalam jangkauan, urut dari yang terdekat', () {
    final all = [
      feature('far', FieldShape.point, [[(0, 60)]]),
      feature('b', FieldShape.point, [[(30, 0)]]),
      feature('a', FieldShape.point, [[(0, 10)]]),
    ];
    final near = nearbyFeatures(all, testFrame, _me, range: 50);
    expect([for (final f in near.shown) f.feature.id], ['a', 'b']);
    expect(near.shown.first.distance, closeTo(10, 0.01));
    expect(nearbyFeatures(all, testFrame, _me, range: 100).total, 3);
  });

  test('paling banyak 300 terdekat, jumlah aslinya tetap diketahui', () {
    final near = nearbyFeatures(
        [for (var i = 400; i > 0; i--) feature('$i', FieldShape.point, [[(0, i / 10)]])], testFrame, _me);
    expect(near.shown.length, 300);
    expect(near.total, 400);
    expect(near.shown.first.feature.id, '1');
  });

  test('garis panjang dipotong; garis yang keluar masuk jadi dua potongan', () {
    final long = nearbyFeatures([feature('l', FieldShape.line, [[(-500, 20), (500, 20)]])], testFrame, _me, range: 25);
    final part = long.shown.single.parts.single;
    expect(part.first.east, closeTo(-15, 0.01));
    expect(part.last.east, closeTo(15, 0.01));
    expect(long.shown.single.distance, closeTo(20, 0.01));

    final u = clipToCircle(
        const [GroundPoint(-5, 0), GroundPoint(-5, 100), GroundPoint(5, 100), GroundPoint(5, 0)], _me, 25);
    expect(u.length, 2);
    expect(clipToCircle(const [GroundPoint(-5, 0), GroundPoint(0, 5), GroundPoint(5, 0)], _me, 25).single.length, 3);
  });

  test('area ditutup; di dalam area luas tanpa batas dekat tidak ada yang tampil', () {
    final square = feature('s', FieldShape.area, [[(-10, -10), (10, -10), (10, 10), (-10, 10)]]);
    final near = nearbyFeatures([square], testFrame, _me, range: 50).shown.single;
    expect(near.parts.single.length, 5);
    expect(near.distance, closeTo(10, 0.01));
    // Label tersedia ke segala arah.
    expect({for (final a in near.anchors) groundAzimuth(_me, a) ~/ 90}, {0, 1, 2, 3});
    final block = feature('b', FieldShape.area, [[(-500, -500), (500, -500), (500, 500), (-500, 500)]]);
    expect(nearbyFeatures([block], testFrame, _me, range: 50).shown, isEmpty);
  });

  test('berdiri di atas garis: jarak 0, labelnya di depan', () {
    final f = nearbyFeatures([feature('l', FieldShape.line, [[(0, -40), (0, 40)]])], testFrame, _me, range: 50)
        .shown
        .single;
    expect(f.distance, closeTo(0, 0.01));
    for (final a in f.anchors) {
      expect(groundDistance(_me, a), greaterThanOrEqualTo(4.99));
    }
  });

  test('segitiga menghadap keluar atau ke atas, warna tidak tembus pandang', () {
    final near = nearbyFeatures([
      feature('p', FieldShape.point, [[(4, 6)]], color: _red.withValues(alpha: 0.2)),
      feature('l', FieldShape.line, [[(0, 5), (10, 5), (10, 15)]]),
    ], testFrame, _me, range: 50);
    final point = buildRecordScene([near.shown.firstWhere((f) => f.feature.id == 'p')]);
    final line = buildRecordScene([near.shown.firstWhere((f) => f.feature.id == 'l')]);
    for (final m in [...point, ...line]) {
      expect(m.color.a, 1);
      for (var t = 0; t < m.indices.length; t += 3) {
        final (up, out) = _normal(m, t, const GroundPoint(4, 6));
        if (up.abs() > 1e-6) {
          expect(up, greaterThan(0));
        } else {
          expect(out, greaterThan(0));
        }
      }
    }
    // Satu objek native per warna.
    expect(buildRecordScene(near.shown).length, 2);
  });

  test('jangkauan mencapai sudut peta kecil, dan data dimuat lebih jauh lagi', () {
    // Meter per piksel paling besar di khatulistiwa.
    const metersPerPixel = 40075016.686 / 256 / (1 << 17);
    for (final s in [CameraInsetMap.portrait, CameraInsetMap.landscape]) {
      expect(Offset(s.width / 2, s.height / 2).distance * metersPerPixel, lessThanOrEqualTo(cameraRange));
    }
    expect(CameraInsetMap.zoom, 17);
    expect(NearbySource.reach, greaterThanOrEqualTo(cameraRange + 15));
  });

  test('banyak objek: label dibatasi, yang terdekat didahulukan', () {
    final near = nearbyFeatures(
        [for (var i = 1; i <= 40; i++) feature('$i', FieldShape.point, [[(i.toDouble(), 10)]])], testFrame, _me);
    final groups = groupLabels(near.shown, (f, at) => Offset(at.east * 200, 100), label: const Size(120, 50));
    expect(groups.length, maxLabels);
    expect(groups.first.lead.feature.id, '1');
  });

  test('label yang bertumpuk digabung di bawah yang terdekat', () {
    final near = nearbyFeatures([
      for (final (id, e) in [('a', 0.0), ('b', 1.0), ('c', 20.0)]) feature(id, FieldShape.point, [[(e, 10)]]),
    ], testFrame, _me, range: 50);
    final groups = groupLabels(near.shown, (f, at) => at.east > 50 ? null : Offset(at.east * 30, 100),
        label: const Size(120, 50));
    expect([for (final g in groups) [for (final m in g.members) m.feature.id]], [
      ['a', 'b'],
      ['c'],
    ]);
    expect(groupLabels(near.shown, (_, __) => null, label: const Size(120, 50)), isEmpty);
  });
}
