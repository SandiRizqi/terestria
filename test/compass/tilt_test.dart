import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/compass/motion_source.dart';
import 'package:geoform_app/services/compass/tilt.dart';
import 'dart:math' as math;

// spec kompas, tasks/spec-locimap-port.md P1 K6: sudut dan persen lereng dari gravitasi.

Vec3 _pitched(double deg) =>
    Vec3(0, 9.81 * math.sin(deg * math.pi / 180), 9.81 * math.cos(deg * math.pi / 180));

void main() {
  test('flat phone is 0°, upright is 90°', () {
    expect(Tilt.fromGravity(const Vec3(0, 0, 9.81))!.angle, closeTo(0, 1e-9));
    expect(Tilt.fromGravity(const Vec3(0, 9.81, 0))!.angle, closeTo(90, 1e-9));
  });

  test('12.5° slope is about 22%', () {
    final t = Tilt.fromGravity(_pitched(12.5))!;
    expect(t.angle, closeTo(12.5, 1e-9));
    expect(t.percent, closeTo(22.2, 0.1));
    expect(t.text, '12.5° (22%)');
  });

  test('45° is 100%, downhill is negative, vertical has no percent', () {
    expect(Tilt.fromGravity(_pitched(45))!.percent, closeTo(100, 1e-6));
    expect(Tilt.fromGravity(_pitched(-10))!.angle, closeTo(-10, 1e-9));
    expect(Tilt.fromGravity(const Vec3(0, 9.81, 0))!.percent, isNull);
  });

  test('a zero offset removes a tilted case', () {
    expect(Tilt.fromGravity(_pitched(3), zeroOffset: 3)!.angle, closeTo(0, 1e-9));
  });

  test('roll for the bubble, and free fall is ignored', () {
    expect(Tilt.fromGravity(const Vec3(9.81 * 0.5, 0, 9.81 * 0.866))!.rollDeg, closeTo(30, 0.1));
    expect(Tilt.fromGravity(const Vec3(0, 0, 0.1)), isNull);
  });
}
