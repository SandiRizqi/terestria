import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/compass/barometric_altitude.dart';
import 'package:geoform_app/services/compass/compass_controller.dart';

import 'support/fakes.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K1: barometer untuk perubahan halus, GPS untuk titik nol.

void main() {
  test('about 8.4 m per hPa near sea level', () {
    expect(pressureAltitudeDelta(1012.25, 1013.25), closeTo(8.4, 0.1));
    expect(pressureAltitudeDelta(1013.25, 1013.25), 0);
  });

  test('no altitude until a pressure and an accurate GPS fix are known', () {
    final b = BarometricAltitude();
    expect(b.altitude, isNull);
    b.addPressure(1010);
    expect(b.altitude, isNull);
    b.addGps(31, 25); // terlalu kasar
    expect(b.altitude, isNull);
    b.addGps(31, 8);
    expect(b.altitude, closeTo(31, 1e-9));
  });

  test('climbing 3 m by pressure raises the altitude by about 3 m', () {
    final b = BarometricAltitude()
      ..addPressure(1010)
      ..addGps(31, 5);
    // 3 m naik ≈ tekanan turun 0,357 hPa di sekitar 1010 hPa.
    b.addPressure(1010 - 0.357);
    expect(b.altitude, closeTo(34, 0.1));
  });

  test('a noisy GPS fix moves the altitude only a little', () {
    final b = BarometricAltitude()
      ..addPressure(1010)
      ..addGps(31, 5);
    b.addGps(41, 5);
    expect(b.altitude, closeTo(31.5, 1e-9));
  });

  test('bad pressure values are ignored', () {
    final b = BarometricAltitude()..addPressure(0)..addPressure(double.nan);
    b.addGps(31, 5);
    expect(b.altitude, isNull);
  });

  test('the controller shows pressure and anchors the barometer to an accurate fix', () async {
    final motion = FakeMotionSource();
    final positions = FakePositionSource();
    final c = CompassController(
        heading: FakeHeadingSource(), motion: motion, position: positions, minInterval: Duration.zero)
      ..start();
    motion.baroCtl.add(1010);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.pressureHpa, 1010);
    expect(c.state.altitude, isNull, reason: 'GPS altitude until anchored');

    positions.phoneCtl.add(fix(altitude: 31, ver: 5));
    await Future<void>.delayed(Duration.zero);
    expect(c.state.altitude, closeTo(31, 1e-9));
    expect(c.state.altitudeFromBarometer, isTrue);

    motion.baroCtl.add(1010 - 0.357);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.altitude, closeTo(34, 0.1));
    c.dispose();
  });

  test('a phone without a barometer shows NA pressure and GPS altitude', () async {
    final motion = FakeMotionSource();
    final c = CompassController(
        heading: FakeHeadingSource(), motion: motion, position: FakePositionSource(), minInterval: Duration.zero)
      ..start();
    motion.baroCtl.addError(Exception('NO_SENSOR'));
    await Future<void>.delayed(Duration.zero);
    expect(c.state.pressureHpa, isNull);
    expect(c.state.altitudeFromBarometer, isFalse);
    c.dispose();
  });
}
