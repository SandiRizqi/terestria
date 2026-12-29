import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/ar/ar_alignment.dart';
import 'package:geoform_app/services/ar/ar_mesh.dart';
import 'package:geoform_app/services/ar/local_frame.dart';
import 'package:latlong2/latlong.dart';

void main() {
  /// Ruang AR yang utaranya meleset 70 derajat dari utara sejati.
  const truth = 70.0;
  GroundPoint toAr(GroundPoint world) => rotateClockwise(world, -truth);

  test('meter lokal cocok dengan jarak geodesik dan bisa dibalik', () {
    final f = LocalFrame(const LatLng(2.15, 117.47));
    const p = LatLng(2.1545, 117.4745);
    final l = f.toLocal(p);
    final expected = const Distance().distance(f.origin, p);
    expect(groundDistance(const GroundPoint(0, 0), l), closeTo(expected, 1.5));
    expect(f.toLatLng(l).latitude, closeTo(p.latitude, 1e-9));
    expect(f.toLatLng(l).longitude, closeTo(p.longitude, 1e-9));
  });

  test('arah awal dari kompas, melewati batas 0/360', () {
    final a = ArAlignment();
    expect(a.offset, isNull);
    a.addCompass(trueHeading: 5, cameraAzimuth: 295);
    a.addCompass(trueHeading: 355, cameraAzimuth: 285);
    expect(a.offset, closeTo(70, 0.01));
  });

  test('kompas meleset 20 derajat dikoreksi dengan berjalan', () {
    final random = math.Random(4);
    double noise() => (random.nextDouble() + random.nextDouble() - 1) * 2;
    final a = ArAlignment();
    void compass() => a.addCompass(trueHeading: 90, cameraAzimuth: 90 - truth - 20, accuracy: 15);
    compass();
    expect(a.offset, closeTo(truth + 20, 0.01));
    // Galat GPS 4 m yang bergeser perlahan, seperti di lapangan.
    for (var i = 0; i <= 40; i++) {
      final world = GroundPoint(i.toDouble(), i * 0.5);
      compass();
      a.addFix(ar: toAr(world), gps: GroundPoint(world.east + 3 + noise() * 0.5, world.north - 2 + noise() * 0.5), accuracy: 4);
    }
    expect(a.correctedByWalking, isTrue);
    expect((a.offset! - truth).abs(), lessThan(10));
  });

  test('diam di tempat: derau GPS tidak mengubah arah', () {
    final random = math.Random(1);
    final a = ArAlignment()..addCompass(trueHeading: 0, cameraAzimuth: 0);
    for (var i = 0; i < 60; i++) {
      a.addFix(
          ar: GroundPoint(random.nextDouble() * 0.5, 0),
          gps: GroundPoint(random.nextDouble() * 8, random.nextDouble() * 8),
          accuracy: 8);
    }
    expect(a.offset, closeTo(0, 0.01));
  });

  test('lompatan GPS 30 m hampir diabaikan, tetapi diterima bila bertahan', () {
    final a = ArAlignment()..addCompass(trueHeading: 0, cameraAzimuth: 0);
    const here = GroundPoint(0, 0), jump = GroundPoint(30, 0);
    for (var i = 0; i < 10; i++) {
      a.addFix(ar: here, gps: here, accuracy: 4);
    }
    a.addFix(ar: here, gps: jump, accuracy: 4);
    expect(a.positionAt(here)!.east, lessThan(1));
    for (var i = 0; i < 5; i++) {
      a.addFix(ar: here, gps: jump, accuracy: 4);
    }
    expect(a.positionAt(here)!.east, closeTo(30, 1));
  });

  test('di antara dua fix, posisi mengikuti gerak kamera ke arah yang benar', () {
    final a = ArAlignment()..addCompass(trueHeading: 90, cameraAzimuth: 90 - truth);
    a.addFix(ar: const GroundPoint(0, 0), gps: const GroundPoint(100, 50), accuracy: 3);
    final p = a.positionAt(toAr(const GroundPoint(0, 5)))!;
    expect(p.east, closeTo(100, 0.01));
    expect(p.north, closeTo(55, 0.01));
    a.reset();
    expect(a.ready, isFalse);
  });
}
