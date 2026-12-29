import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/route_result.dart';
import 'package:geoform_app/services/ar/ar_frame.dart';
import 'package:geoform_app/services/ar/ar_projection.dart';
import 'package:geoform_app/services/ar/ar_status.dart';
import 'package:geoform_app/services/ar/ar_mesh.dart';
import 'package:geoform_app/services/ar/camera_guide.dart';

import '../support/ar_fixtures.dart';

void main() {
  // Utara sejati ada di azimuth AR 330: kamera yang menghadap AR 0 menghadap 30 derajat.
  const northAt = 330.0;
  CameraGuide start({double facing = 0}) {
    final g = CameraGuide()
      ..setRoute(testRoute)
      ..addGps(gpsAt(4, 10));
    g.update(arFrame(azimuth: facing + northAt));
    g.addHeading(facing, 10);
    return g;
  }

  test('garis tergambar di arah jalan yang sebenarnya, apa pun arah awal ruang AR', () {
    final g = start();
    final frame = arFrame(azimuth: northAt);
    final p = g.update(frame)!;
    // GPS 4 m di samping jalan: garis menempel ke jalan, jadi tepat di bawah kamera.
    expect(g.isOnRoute, isTrue);
    expect(g.along, closeTo(10, 0.1));
    expect(p.y, closeTo(-1.5, 0.01));
    // Titik rute 20 m di depan (ke utara) tampil di tengah layar, di bawah garis mata.
    const size = Size(400, 800);
    final at = g.screenPoint(30, 0, size)!;
    expect(at.dx, closeTo(200, 1));
    expect(at.dy, greaterThan(400));
    // Transform yang dikirim ke native menghasilkan titik yang sama.
    final c = math.cos(p.yaw), s = math.sin(p.yaw);
    const north = 30.0;
    final same = projectToScreen(p.x - north * s, p.y, p.z - north * c,
        view: frame.view, projection: frame.projection, size: size)!;
    expect((same - at).distance, lessThan(1));
  });

  test('petunjuk belok menghitung mundur di dalam satu ruas', () {
    final g = start();
    g.update(arFrame(azimuth: northAt));
    final first = g.nextStep!;
    expect(first.step.sign, TurnSign.turnRight);
    expect(first.distance, closeTo(40, 0.2));
    expect(first.following!.sign, TurnSign.finish);
    g.addGps(gpsAt(0, 25));
    for (var i = 0; i < 5; i++) {
      g.addGps(gpsAt(0, 25));
    }
    g.update(arFrame(azimuth: northAt));
    expect(g.nextStep!.distance, lessThan(35));
  });

  test('membelakangi rute: petunjuk berbalik, hilang setelah menghadap rute', () {
    final g = start(facing: 180);
    for (var i = 0; i < 15; i++) {
      g.update(arFrame(azimuth: 180 + northAt));
    }
    expect(g.hint, TurnHint.around);
    for (var i = 0; i < 15; i++) {
      g.update(arFrame(azimuth: northAt));
    }
    expect(g.hint, TurnHint.none);
  });

  test('garis masih terlihat: tidak ada petunjuk kiri atau kanan', () {
    final g = start();
    void look(double facing) {
      for (var i = 0; i < 40; i++) {
        g.update(arFrame(azimuth: facing + northAt));
      }
    }

    for (var i = 0; i < 12; i++) {
      g.addGps(gpsAt(0, 35));
    }
    // 15 m sebelum belokan: titik 10 m di depan ada di kiri layar, tetapi jalan setelah belokan terlihat.
    look(40);
    expect(g.hint, TurnHint.none);
    look(100);
    expect(g.hint, TurnHint.left);
  });

  group('menggeser objek', () {
    const size = Size(400, 800);
    void settle(CameraGuide g, double facing) {
      for (var i = 0; i < 200; i++) {
        g.update(arFrame(azimuth: facing + northAt));
      }
    }

    test('garis bergeser ke kanan layar, dan tetap di sisi jalan yang sama setelah belokan', () {
      final g = start();
      settle(g, 0);
      g.shift(2);
      settle(g, 0);
      // 2 m di kanan pada jarak 20 m.
      final shifted = g.screenPoint(g.along! + 20, 0, size)!;
      expect(shifted.dx, greaterThan(230));
      g.resetAdjustment();
      settle(g, 0);
      expect(g.screenPoint(g.along! + 20, 0, size)!.dx, closeTo(200, 1));

      g.shift(2);
      for (var i = 0; i < 12; i++) {
        g.addGps(gpsAt(40, 50));
      }
      settle(g, 90);
      // Kompas tiruan tetap; yang diperiksa letaknya di dunia: user 2 m di utara jalan ke timur.
      final me = testFrame.toLocal(g.position!);
      expect(me.north, closeTo(52, 0.3));
    });

    test('menghadap ke belakang: tombol kanan tetap menggeser ke kanan layar', () {
      final g = start(facing: 180);
      settle(g, 180);
      g.shift(2);
      settle(g, 180);
      // Kanan saat menghadap selatan adalah barat: garis ke barat sama dengan user ke timur.
      expect(testFrame.toLocal(g.position!).east, closeTo(2, 0.1));
    });

    test('tanpa rute: semua penanda ke arah kanan saat tombol ditekan', () {
      final g = CameraGuide()..addGps(gpsAt(0, 0));
      g.update(arFrame(azimuth: 90 + northAt));
      g.addHeading(90, 10);
      g.update(arFrame(azimuth: 90 + northAt));
      g.shift(3);
      settle(g, 90);
      expect(testFrame.toLocal(g.position!).north, closeTo(3, 0.1));
    });
  });

  test('jauh dari rute: garis tetap di jalannya dan jaraknya dilaporkan', () {
    final g = CameraGuide()
      ..setRoute(testRoute)
      ..addGps(gpsAt(40, 10));
    g.update(arFrame(azimuth: northAt));
    g.addHeading(0, 10);
    g.update(arFrame(azimuth: northAt));
    expect(g.isOnRoute, isFalse);
    expect(g.distanceToRoute, closeTo(40, 0.5));
  });

  test('tanpa kompas atau GPS tidak ada yang ditaruh', () {
    final g = CameraGuide()..setRoute(testRoute);
    expect(g.update(arFrame()), isNull);
    g.addGps(gpsAt(0, 0));
    expect(g.update(arFrame()), isNull);
    expect(g.ready, isFalse);
  });

  group('kembali dari latar', () {
    // Jam tiruan: guide hanya menghitung selisih waktunya.
    var clock = DateTime(2026, 12, 29, 9);
    CameraGuide away(Duration gone) {
      final g = CameraGuide(now: () => clock)..addGps(gpsAt(0, 0));
      g.update(arFrame());
      g.addHeading(0, 10);
      g.update(arFrame());
      expect(g.placed, isTrue);
      g.restart(away: true);
      clock = clock.add(gone);
      return g;
    }

    double off(CameraGuide g, double east) =>
        (g.local!.toLocal(g.position!).east - g.local!.toLocal(testFrame.toLatLng(GroundPoint(east, 0))).east).abs();

    void look(CameraGuide g) {
      g.update(arFrame());
      g.addHeading(0, 10);
      g.update(arFrame());
    }

    test('pindah 500 m: tidak ada yang ditaruh di tempat lama, posisi baru langsung dipakai', () {
      final g = away(const Duration(minutes: 5));
      look(g);
      expect(g.placed, isFalse);
      g.addGps(gpsAt(500, 0));
      look(g);
      expect(off(g, 500), lessThan(1));
    });

    test('tidak berpindah: GPS diam, jadi posisi lama dipakai setelah 5 detik', () {
      final g = away(const Duration(minutes: 5));
      look(g);
      expect(g.placed, isFalse);
      clock = clock.add(const Duration(seconds: 5));
      look(g);
      expect(off(g, 0), lessThan(1));
      // GPS yang datang terlambat tetap langsung mengganti posisi lama.
      g.addGps(gpsAt(500, 0));
      look(g);
      expect(off(g, 500), lessThan(1));
    });

    test('hanya sebentar: objek langsung kembali', () {
      final g = away(const Duration(seconds: 4));
      look(g);
      expect(off(g, 0), lessThan(1));
    });
  });

  group('status', () {
    final now = DateTime(2026, 12, 29, 9);
    String? text({
      ArTracking? tracking = ArTracking.normal,
      ArTrackingIssue? issue,
      int age = 1,
      double accuracy = 4,
      double compass = 10,
      bool calculating = false,
      double? off,
      bool long = false,
    }) =>
        arStatus(
          now: now,
          tracking: tracking,
          issue: issue,
          gpsAt: now.subtract(Duration(seconds: age)),
          gpsAccuracy: accuracy,
          compassAccuracy: compass,
          calculating: calculating,
          metersFromRoute: off,
          openForLong: long,
        )?.text;

    test('tiap kondisi punya satu pesan', () {
      expect(text(), isNull);
      expect(text(tracking: null), 'Move your phone slowly to start');
      expect(text(tracking: ArTracking.limited, issue: ArTrackingIssue.light), 'Not enough light for the camera');
      expect(text(tracking: ArTracking.limited, issue: ArTrackingIssue.features),
          'Tracking lost. Point at the ground ahead');
      expect(text(age: 11), 'Waiting for GPS');
      expect(text(calculating: true), 'Finding a new route');
      expect(text(compass: 45), startsWith('Calibrate the compass'));
      expect(text(accuracy: 22), 'Low GPS accuracy, ±22 m. Positions may be off');
      expect(text(off: 40.4), 'You are 40 m from the route');
      expect(text(long: true), startsWith('Camera view uses more battery'));
    });

    test('mengemudi: di atas 15 km/jam selama 3 detik', () {
      final g = DrivingGuard();
      DateTime at(int s) => now.add(Duration(seconds: s));
      expect(g.add(30, at(0)), isFalse);
      expect(g.add(4, at(2)), isFalse);
      expect(g.add(30, at(3)), isFalse);
      expect(g.add(30, at(5)), isFalse);
      expect(g.add(30, at(6)), isTrue);
    });
  });
}
