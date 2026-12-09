import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/compass/compass_controller.dart';
import 'package:geoform_app/services/compass/compass_state.dart';
import 'package:geoform_app/services/compass/heading_source.dart';

import 'support/fakes.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K1: heading iOS (utara sejati) dan Android (utara magnetik) disamakan.

void main() {
  group('normalizeHeading', () {
    test('Android sends magnetic; true north needs the declination', () {
      const raw = RawHeading(heading: 65, isTrueNorth: false);
      expect(normalizeHeading(raw), (magnetic: 65.0, trueHeading: null));
      expect(normalizeHeading(raw, declination: 0.8), (magnetic: 65.0, trueHeading: 65.8));
    });

    test('iOS sends true north; magnetic needs the declination', () {
      const raw = RawHeading(heading: 65.8, isTrueNorth: true);
      expect(normalizeHeading(raw).trueHeading, 65.8);
      expect(normalizeHeading(raw).magnetic, isNull);
      expect(normalizeHeading(raw, declination: 0.8).magnetic, closeTo(65, 1e-9));
    });

    test('both platforms give the same true azimuth for the same direction', () {
      final android = normalizeHeading(const RawHeading(heading: 359.5, isTrueNorth: false), declination: 0.8);
      final ios = normalizeHeading(const RawHeading(heading: 0.3, isTrueNorth: true), declination: 0.8);
      expect(android.trueHeading, closeTo(ios.trueHeading!, 1e-9));
    });

    test('negative, missing or NaN headings are NA', () {
      for (final h in [null, -1.0, double.nan]) {
        final n = normalizeHeading(RawHeading(heading: h, isTrueNorth: true), declination: 1);
        expect(n.magnetic, isNull);
        expect(n.trueHeading, isNull);
      }
    });
  });

  test('a phone without a compass is unavailable', () {
    final c = CompassController(motion: FakeMotionSource(), position: FakePositionSource(), heading: FakeHeadingSource(available: false))..start();
    expect(c.state.status, CompassStatus.unavailable);
    expect(c.state.azimuth, isNull);
    c.dispose();
  });

  test('readings arrive smoothed, and the azimuth falls back to the reference that exists', () async {
    final source = FakeHeadingSource();
    final c = CompassController(motion: FakeMotionSource(), position: FakePositionSource(), heading: source, minInterval: Duration.zero)..start();
    source.emit(65);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.magnetic, closeTo(65, 1e-9));
    // Pilihan default utara sejati, tetapi deklinasi belum ada: yang tampil magnetik.
    expect(c.state.azimuthReference, NorthReference.magnetic);
    expect(c.state.azimuth, closeTo(65, 1e-9));
    c.dispose();
  });

  test('stop and dispose cancel the sensor subscription', () async {
    final source = FakeHeadingSource();
    final c = CompassController(motion: FakeMotionSource(), position: FakePositionSource(), heading: source)..start();
    expect(source.hasListener, isTrue);
    c.stop();
    await Future<void>.delayed(Duration.zero);
    expect(source.hasListener, isFalse);
    c.start();
    expect(source.hasListener, isTrue);
    c.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(source.hasListener, isFalse);
  });

  test('updates are throttled but the last one is not lost', () async {
    var now = DateTime(2026);
    final source = FakeHeadingSource();
    final c = CompassController(motion: FakeMotionSource(), position: FakePositionSource(), heading: source, minInterval: const Duration(milliseconds: 50), clock: () => now)
      ..start();
    var notified = 0;
    c.addListener(() => notified++);
    source.emit(10);
    await Future<void>.delayed(Duration.zero);
    source.emit(20);
    source.emit(30);
    await Future<void>.delayed(Duration.zero);
    expect(notified, 1);
    now = now.add(const Duration(milliseconds: 60));
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(notified, 2);
    c.dispose();
  });
}
