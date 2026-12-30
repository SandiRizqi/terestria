import 'dart:async';

// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/services/gps/phone_average.dart';

final _t0 = DateTime.utc(2027, 1, 10);

GeoPoint _fix(int second, double northM, {double accuracy = 5, double? speed}) => GeoPoint(
    latitude: -6.6 + northM / 111320,
    longitude: 106.81,
    accuracy: accuracy,
    speed: speed,
    timestamp: _t0.add(Duration(seconds: second)));

double _north(GeoPoint p) => (p.latitude + 6.6) * 111320;

void main() {
  test('rata-rata: loncatan dibuang, akurasi tidak diperkecil', () {
    final got = averagePhoneFixes([
      for (final (i, n) in [0.0, 1.0, -1.0, 0.5, -0.5, 60.0].indexed) _fix(i, n),
    ])!;
    expect(_north(got), closeTo(0, 0.05));
    expect(got.samples, 5);
    expect(got.accuracy, closeTo(5, 0.001));
    expect(got.timestamp, _t0.add(const Duration(seconds: 4)));
    expect(got.fixQuality, isNull);
  });

  test('fix yang lebih akurat lebih menentukan', () {
    final got = averagePhoneFixes([_fix(0, 0, accuracy: 3), _fix(1, 2, accuracy: 12)])!;
    expect(_north(got), closeTo(2 / 17, 0.02));
  });

  test('fix yang sama dihitung sekali; tanpa akurasi tidak dipakai', () {
    expect(averagePhoneFixes([_fix(0, 0), _fix(0, 0)])!.samples, isNull);
    expect(averagePhoneFixes([_fix(0, 0, accuracy: 0)]), isNull);
    expect(averagePhoneFixes(const []), isNull);
  });

  test('berjalan dikenali dari kecepatan', () {
    expect(movedWhileAveraging([for (var i = 0; i < 5; i++) _fix(i, i * 1.0, speed: 4)]), isTrue);
    expect(movedWhileAveraging([for (var i = 0; i < 5; i++) _fix(i, 0, speed: i == 2 ? 4 : 0)]),
        isFalse);
    expect(movedWhileAveraging([for (var i = 0; i < 5; i++) _fix(i, 0)]), isFalse);
  });

  test('pengumpulan berhenti saat waktu habis, dihentikan, atau GPS tidak menjawab', () {
    fakeAsync((async) {
      List<GeoPoint>? full, stopped, silent;
      final stop = Completer<void>(), never = Completer<void>();
      var n = 0;
      Future<GeoPoint?> read() async => _fix(n++, 0);
      const window = Duration(seconds: 10);
      collectPhoneFixes(read: read, window: window, stop: never.future).then((v) => full = v);
      collectPhoneFixes(read: read, window: window, stop: stop.future).then((v) => stopped = v);
      collectPhoneFixes(
              read: () => Completer<GeoPoint?>().future, window: window, stop: never.future)
          .then((v) => silent = v);
      async.elapse(const Duration(milliseconds: 3500));
      stop.complete();
      async.flushMicrotasks();
      expect(stopped, hasLength(4));
      expect(full, isNull);
      async.elapse(const Duration(seconds: 7));
      expect(full, hasLength(10));
      expect(silent, isEmpty);
    });
  });
}
