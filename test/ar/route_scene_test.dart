import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/ar/ar_mesh.dart';
import 'package:geoform_app/services/ar/ar_projection.dart';
import 'package:geoform_app/services/ar/route_scene.dart';

void main() {
  // 50 m ke utara lalu 50 m ke timur, kemudian kembali lewat jalan pertama.
  final route = RoutePath(const [GroundPoint(0, 0), GroundPoint(0, 50), GroundPoint(50, 50)]);
  final loop = RoutePath(const [GroundPoint(0, 0), GroundPoint(0, 50), GroundPoint(1, 50), GroundPoint(1, 0)]);

  test('titik terdekat memberi jarak tempuh dan jarak ke rute', () {
    final n = route.nearest(const GroundPoint(20, 53))!;
    expect(n.along, closeTo(70, 0.01));
    expect(n.distance, closeTo(3, 0.01));
  });

  test('rute bolak-balik di jalan yang sama tidak melompat ke arah pulang', () {
    expect(loop.nearest(const GroundPoint(0.9, 10), near: 8)!.along, closeTo(10, 0.01));
    expect(loop.nearest(const GroundPoint(0.1, 10), near: 88)!.along, closeTo(91, 0.01));
  });

  test('potongan rute memuat belokan dan berhenti di ujung', () {
    final s = route.section(40, 200);
    expect(s.map((p) => '$p'), ['(0.0, 40.0)', '(0.0, 50.0)', '(50.0, 50.0)']);
    expect(route.section(100, 160), isEmpty);
  });

  test('garis dan panah tetap di sekitar rute, semua segitiga menghadap ke atas', () {
    final meshes = buildRouteScene(route, 20, color: const Color(0xFF4FB3AC));
    expect(meshes, isNotEmpty);
    expect(meshes.length, lessThan(20));
    for (final m in meshes) {
      final p = m.positions;
      for (var i = 0; i < p.length; i += 3) {
        expect(route.nearest(GroundPoint(p[i], -p[i + 2]))!.distance, lessThan(1.3));
      }
      for (var i = 0; i < m.indices.length; i += 3) {
        final [a, b, c] = [for (var k = 0; k < 3; k++) m.indices[i + k] * 3];
        final up = (p[b + 2] - p[a + 2]) * (p[c] - p[a]) - (p[b] - p[a]) * (p[c + 2] - p[a + 2]);
        expect(up, greaterThan(0), reason: 'segitiga $i terbalik');
      }
    }
  });

  test('panah arah diam di rute saat user maju', () {
    Set<String> tips(double along) => {
          for (final m in buildRouteScene(route, along, color: const Color(0xFF4FB3AC)))
            for (var i = 0; i < m.positions.length; i += 3)
              if (m.positions[i + 1] > 0.02) '${m.positions[i].toStringAsFixed(2)},${m.positions[i + 2].toStringAsFixed(2)}',
        };
    expect(tips(20).intersection(tips(23)).length, greaterThanOrEqualTo(40));
  });

  group('proyeksi', () {
    final view = Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
    final f = 1 / math.tan(30 * math.pi / 180);
    final projection = Float64List.fromList([f, 0, 0, 0, 0, f, 0, 0, 0, 0, -1, -1, 0, 0, -0.1, 0]);
    Offset? at(double x, double y, double z) =>
        projectToScreen(x, y, z, view: view, projection: projection, size: const Size(400, 400));

    test('depan, kanan bawah, dan belakang', () {
      expect(at(0, 0, -10), const Offset(200, 200));
      final p = at(2, -1.5, -10)!;
      expect(p.dx, greaterThan(200));
      expect(p.dy, greaterThan(200));
      expect(at(0, 0, 5), isNull);
    });

    test('petunjuk putar', () {
      expect(halfFieldOfView(projection), closeTo(30, 0.01));
      TurnHint hint(double heading, double target) => turnHint(heading: heading, target: target, halfView: 30);
      expect(hint(350, 10), TurnHint.none);
      expect(hint(350, 60), TurnHint.right);
      expect(hint(10, 300), TurnHint.left);
      expect(hint(0, 170), TurnHint.around);
    });
  });
}
