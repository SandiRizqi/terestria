import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/phone_agreement.dart';
import 'package:geoform_app/services/gps/rtk_solution.dart';

void main() {
  // [north] m ke utara dari titik acuan; akurasi RTK = [sd]·√2.
  RtkSolution sol(int t,
          {double north = 0, double phoneNorth = 0, double acc = 5, double sd = 2.3, bool phone = true, int q = 2}) =>
      RtkSolution(
          time: DateTime(2026).add(Duration(seconds: t)),
          q: q,
          lat: -6.2 + north / 111195,
          lon: 106.8,
          h: 0,
          sdn: sd,
          sde: sd,
          phone: phone
              ? PhonePosition(-6.2 + phoneNorth / 111195, 106.8, acc)
              : null);

  group('PhoneAgreement', () {
    double? gapAfter(double north, double acc) {
      final a = PhoneAgreement();
      for (var t = 0; t < 30; t++) {
        a.add(sol(t, north: north, acc: acc));
      }
      return a.gap;
    }

    test('geseran 12 m terlihat bila GPS HP berakurasi 4 m', () {
      expect(gapAfter(12, 4), closeTo(12, 0.5));
      expect(gapAfter(8, 4), isNull);
    });

    test('GPS HP yang kasar diberi kelonggaran, tetapi kurang dari dulu', () {
      expect(gapAfter(14, 8), isNull);
      expect(gapAfter(18, 8), closeTo(18, 0.5)); // dulu batasnya 20 m
    });

    test('bergerak cepat: GPS HP yang tertinggal satu detik bukan selisih', () {
      final a = PhoneAgreement();
      for (var t = 0; t < 30; t++) {
        a.add(sol(t, north: 14.0 * t, phoneNorth: 14.0 * (t - 1), acc: 4));
      }
      expect(a.gap, isNull);
    });
  });

  group('PhonePreference', () {
    late PhonePreference p;
    var t = 0;
    setUp(() {
      p = PhonePreference();
      t = 0;
    });
    bool feed(int n, {double sd = 2.3, double acc = 5, bool phone = true, int q = 2}) {
      for (var i = 0; i < n; i++) {
        p.add(sol(t++, sd: sd, acc: acc, phone: phone, q: q));
      }
      return p.phoneBetter;
    }

    test('sumber berakurasi lebih baik yang dipakai, sejak epoch pertama', () {
      expect(feed(1, sd: 6, acc: 4), isTrue);
      p.reset();
      expect(feed(1, sd: 2.3, acc: 5), isFalse);
    });

    test('hampir sama baik: tidak bolak-balik', () {
      expect(feed(12, sd: 2.9, acc: 4), isTrue); // RTK 4,1 m
      expect(feed(12, sd: 2.7, acc: 4), isTrue, reason: 'RTK 3,8 m, belum jelas lebih baik');
      expect(feed(12, sd: 2.2, acc: 4), isFalse, reason: 'RTK 3,1 m');
      expect(feed(12, sd: 2.7, acc: 4), isFalse);
    });

    test('satu epoch buruk tidak mengganti sumber', () {
      feed(12);
      expect(feed(1, sd: 20), isFalse);
    });

    test('tanpa posisi GPS HP: RTK tetap dipakai', () {
      expect(feed(12, sd: 6, acc: 4), isTrue);
      expect(feed(12, sd: 6, phone: false), isFalse);
    });

    test('RTK tanpa posisi: pilihan terakhir bertahan, tidak kembali ke RTK', () {
      expect(feed(12, sd: 6, acc: 4), isTrue);
      expect(feed(30, acc: 4, q: 0), isTrue);
      expect(feed(1, sd: 2.7, acc: 4), isTrue, reason: 'RTK 3,8 m, belum jelas lebih baik');
      expect(feed(12, sd: 2.2, acc: 4), isFalse);
      expect(feed(30, acc: 4, q: 0), isFalse);
    });

    test('Fix selalu menang', () {
      feed(12, sd: 6, acc: 4);
      expect(feed(1, sd: 0.01, acc: 4, q: 1), isFalse);
    });
  });
}
