import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/gnss_status_model.dart';

Map<String, dynamic> sat(String sys, int prn,
        {double az = 0,
        double el = 45,
        bool used = true,
        bool eph = true,
        List<Map<String, dynamic>> signals = const []}) =>
    {
      'sys': sys,
      'prn': prn,
      'az': az,
      'el': el,
      'used': used,
      'hasEph': eph,
      'signals': signals,
    };

Map<String, dynamic> sig(String band, double cn0,
        {bool adr = true, bool slip = false, double lock = 10}) =>
    {
      'band': band,
      'cn0': cn0,
      'adrValid': adr,
      'cycleSlip': slip,
      'lockSec': lock,
    };

void main() {
  group('GnssSnapshot.fromEvent', () {
    test('membaca satelit & sinyal', () {
      final s = GnssSnapshot.fromEvent({
        't': 1765180800000,
        'sats': [
          sat('GPS', 5, az: 120, el: 60, signals: [sig('L1', 40), sig('L5', 36)]),
          sat('GAL', 11, used: false, signals: [sig('E1', 22, adr: false)]),
        ],
      });
      expect(s.satellites, hasLength(2));
      final g = s.satellites.first;
      expect(g.sys, 'GPS');
      expect(g.prn, 5);
      expect(g.az, 120);
      expect(g.signals.map((e) => e.band), ['L1', 'L5']);
      expect(g.maxCn0, 40);
      expect(s.satellites[1].signals.single.adrValid, isFalse);
      expect(s.time, DateTime.fromMillisecondsSinceEpoch(1765180800000));
    });

    test('event rusak → snapshot kosong, item rusak dilewati', () {
      expect(GnssSnapshot.fromEvent(null).satellites, isEmpty);
      final s = GnssSnapshot.fromEvent({
        'sats': [
          'bukan map',
          {'sys': 'GPS'}, // prn hilang
          sat('BDS', 30),
        ]
      });
      expect(s.satellites.map((e) => e.key), ['BDS30']);
    });
  });

  group('ringkasan konstelasi', () {
    final s = GnssSnapshot.fromEvent({
      'sats': [
        sat('GPS', 1, signals: [sig('L1', 40)]),
        sat('GPS', 2, used: false, signals: [sig('L1', 20)]),
        sat('GAL', 3, signals: [sig('E1', 30), sig('E5a', 34)]),
        sat('GLO', 4, used: false, signals: const []),
      ]
    });

    test('tracked / used / rata-rata C/N0 per konstelasi, urut baku', () {
      final sum = s.byConstellation();
      expect(sum.keys, ['GPS', 'GLO', 'GAL']);
      expect(sum['GPS']!.tracked, 2);
      expect(sum['GPS']!.used, 1);
      expect(sum['GPS']!.meanCn0, 30);
      expect(sum['GAL']!.meanCn0, 32);
      expect(sum['GLO']!.meanCn0, isNull);
    });

    test('total', () {
      expect(s.trackedCount, 4);
      expect(s.usedCount, 2);
    });

    test('filter konstelasi', () {
      expect(s.filtered({'GAL'}).map((e) => e.key), ['GAL3']);
      expect(s.filtered(const {}).length, 4);
    });

    test('sinyal dual-frequency terhitung', () {
      expect(s.dualFrequencyCount, 1);
    });
  });

  group('cn0Level', () {
    test('ambang 25 dan 35 dB-Hz', () {
      expect(cn0Level(24.9), Cn0Level.weak);
      expect(cn0Level(25), Cn0Level.fair);
      expect(cn0Level(35), Cn0Level.fair);
      expect(cn0Level(35.1), Cn0Level.strong);
    });
  });

  group('skyplotOffset', () {
    test('zenit di pusat; horizon di tepi; utara ke atas, timur ke kanan', () {
      expect(skyplotOffset(0, 90, 100), const Offset(0, 0));
      final north = skyplotOffset(0, 0, 100);
      expect(north.dx, closeTo(0, 1e-9));
      expect(north.dy, closeTo(-100, 1e-9));
      final east = skyplotOffset(90, 0, 100);
      expect(east.dx, closeTo(100, 1e-9));
      expect(east.dy, closeTo(0, 1e-9));
      final south45 = skyplotOffset(180, 45, 100);
      expect(south45.dy, closeTo(50, 1e-9));
    });

    test('elevasi negatif dijepit ke horizon', () {
      expect(skyplotOffset(0, -10, 100).dy, closeTo(-100, 1e-9));
    });
  });
}
