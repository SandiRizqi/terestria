import 'dart:math' as math;

import 'package:sensors_plus/sensors_plus.dart';

/// Vektor 3 sumbu (µT untuk magnetometer, m/s² untuk accelerometer).
class Vec3 {
  const Vec3(this.x, this.y, this.z);
  final double x, y, z;
  double get length => math.sqrt(x * x + y * y + z * z);
}

/// Sensor gerak dan tekanan (spec kompas, tasks/spec-locimap-port.md P1 K1), lewat `sensors_plus`. HP tanpa sensor
/// mengirim error pada stream-nya; pemakai memperlakukannya sebagai NA.
abstract class MotionSource {
  Stream<Vec3> magnetometer();
  Stream<Vec3> accelerometer();

  /// Tekanan udara (hPa).
  Stream<double> barometer();
}

class SensorsPlusMotionSource implements MotionSource {
  const SensorsPlusMotionSource();

  @override
  Stream<Vec3> magnetometer() => magnetometerEventStream(samplingPeriod: SensorInterval.uiInterval)
      .map((e) => Vec3(e.x, e.y, e.z));

  @override
  Stream<Vec3> accelerometer() => accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval)
      .map((e) => Vec3(e.x, e.y, e.z));

  @override
  Stream<double> barometer() =>
      barometerEventStream(samplingPeriod: SensorInterval.normalInterval).map((e) => e.pressure);
}
