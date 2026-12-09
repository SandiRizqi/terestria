import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/utils/angles.dart';

void main() {
  test('normalize360', () {
    expect(normalize360(-10), 350);
    expect(normalize360(370), 10);
    expect(normalize360(360), 0);
  });

  test('smoothing across north does not swing through south', () {
    final s = AngleSmoother(alpha: 0.5);
    s.add(350);
    final v = s.add(10);
    expect(v < 1 || v > 359, isTrue, reason: 'got $v');
  });

  test('unwrapping keeps the shortest turn', () {
    expect(unwrapAngle(359, 1), 361);
    expect(unwrapAngle(1, 359), -1);
    expect(unwrapAngle(720 + 90, 100), 820);
  });
}
