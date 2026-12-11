import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/raw_gnss_capability.dart';

RawGnssCapabilities caps({
  int api = 33,
  bool raw = true,
  bool carrier = true,
  double adrRatio = 0.9,
  bool l5 = true,
  List<String> constellations = const ['GPS', 'GAL', 'BDS'],
  int epochs = 10,
  int adrSats = 10,
}) =>
    RawGnssCapabilities(
      api: api,
      hasRawMeasurements: raw,
      hasCarrierPhase: carrier,
      adrValidRatio: adrRatio,
      hasL5: l5,
      constellations: constellations,
      epochs: epochs,
      adrSats: adrSats,
    );

void main() {
  group('evaluateRawGnss', () {
    test('bukan Android → ditolak not_android', () {
      final e = evaluateRawGnss(caps(), isAndroid: false);
      expect(e.eligible, isFalse);
      expect(e.blocker, RawGnssBlocker.notAndroid);
    });

    test('API < 24 → api_too_low', () {
      final e = evaluateRawGnss(caps(api: 23), isAndroid: true);
      expect(e.blocker, RawGnssBlocker.apiTooLow);
      expect(e.message, contains('Android 7'));
    });

    test('tidak ada raw measurement → no_raw', () {
      final e = evaluateRawGnss(caps(raw: false, carrier: false, epochs: 0),
          isAndroid: true);
      expect(e.blocker, RawGnssBlocker.noRawMeasurements);
    });

    test('API mendukung tapi belum ada satelit (dalam ruangan) → belum bisa dinilai', () {
      // Galaxy A22 di dalam ruangan: event tiap detik, isinya 0 satelit.
      final e = evaluateRawGnss(
          RawGnssCapabilities.fromMap({
            'api': 33, 'hasRawMeasurements': false, 'measurementsSupported': true,
            'hasCarrierPhase': false, 'adrValidRatio': 0.0, 'epochs': 0, 'sats': 0,
          }),
          isAndroid: true);
      expect(e.blocker, RawGnssBlocker.noSignal);
      expect(e.inconclusive, isTrue);
      expect(e.message, contains('open sky'));
    });

    test('baru 2 satelit tanpa carrier phase → belum bisa dinilai', () {
      RawGnssEligibility at(int sats) => evaluateRawGnss(
          RawGnssCapabilities.fromMap({
            'api': 33, 'hasRawMeasurements': true, 'measurementsSupported': true,
            'hasCarrierPhase': false, 'adrValidRatio': 0.0, 'epochs': 12, 'sats': sats,
          }),
          isAndroid: true);
      expect(at(2).blocker, RawGnssBlocker.noSignal);
      expect(at(12).blocker, RawGnssBlocker.noCarrierPhase);
      expect(at(12).inconclusive, isFalse);
    });

    test('Android 9–11 tanpa carrier phase → minta Force full GNSS', () {
      final e = evaluateRawGnss(caps(api: 29, carrier: false, adrRatio: 0),
          isAndroid: true);
      expect(e.blocker, RawGnssBlocker.needsForceFullTracking);
      expect(e.message, contains('Force full GNSS measurements'));
    });

    test('Android 9–11 carrier phase putus-putus → minta Force full GNSS', () {
      final e = evaluateRawGnss(caps(api: 30, adrRatio: 0.3, adrSats: 2), isAndroid: true);
      expect(e.blocker, RawGnssBlocker.needsForceFullTracking);
    });

    test('Android 12+ tanpa carrier phase → no_carrier_phase', () {
      final e = evaluateRawGnss(caps(api: 33, carrier: false, adrRatio: 0),
          isAndroid: true);
      expect(e.blocker, RawGnssBlocker.noCarrierPhase);
    });

    test('Android 8 tanpa carrier phase → no_carrier_phase (tak ada duty cycle)',
        () {
      final e = evaluateRawGnss(caps(api: 26, carrier: false, adrRatio: 0),
          isAndroid: true);
      expect(e.blocker, RawGnssBlocker.noCarrierPhase);
    });

    test('layak dual-frequency → eligible tanpa catatan', () {
      final e = evaluateRawGnss(caps(), isAndroid: true);
      expect(e.eligible, isTrue);
      expect(e.blocker, isNull);
      expect(e.notes, isEmpty);
    });

    test('layak L1 saja → eligible + catatan l1Only', () {
      final e = evaluateRawGnss(caps(l5: false), isAndroid: true);
      expect(e.eligible, isTrue);
      expect(e.notes, contains(RawGnssNote.l1Only));
    });
  });

  group('carrier phase sebagian (mis. Galaxy A07: ADR 8/28)', () {
    test('rasio rendah tapi ≥ 5 satelit ber-ADR → eligible + catatan', () {
      final e = evaluateRawGnss(
          caps(api: 35, adrRatio: 0.29, adrSats: 8, l5: false),
          isAndroid: true);
      expect(e.eligible, isTrue);
      expect(e.notes, containsAll([RawGnssNote.partialCarrier, RawGnssNote.l1Only]));
      expect(e.message, contains('8 satellites'));
    });

    test('Android 12+ hanya 3 satelit ber-ADR → ditolak, sebut jumlahnya', () {
      final e = evaluateRawGnss(caps(api: 34, adrRatio: 0.1, adrSats: 3),
          isAndroid: true);
      expect(e.eligible, isFalse);
      expect(e.blocker, RawGnssBlocker.noCarrierPhase);
      expect(e.message, contains('3 satellites'));
      expect(e.message, contains('open sky'));
    });

    test('minimum satelit bisa diatur (setelan GPS)', () {
      final c = caps(api: 35, adrRatio: 0.29, adrSats: 8);
      expect(evaluateRawGnss(c, isAndroid: true, minSats: 8).eligible, isTrue);
      final e = evaluateRawGnss(c, isAndroid: true, minSats: 10);
      expect(e.eligible, isFalse);
      expect(e.message, contains('(10 needed)'));
    });

    test('native lama tanpa adrSats → aturan rasio lama', () {
      final c = RawGnssCapabilities.fromMap({
        'api': 33,
        'hasRawMeasurements': true,
        'hasCarrierPhase': true,
        'adrValidRatio': 0.8,
        'epochs': 10,
      });
      expect(c.adrSats, 0);
      expect(evaluateRawGnss(c, isAndroid: true).eligible, isTrue);
    });
  });

  group('RawGnssCapabilities.fromMap', () {
    test('membaca map dari channel native', () {
      final c = RawGnssCapabilities.fromMap({
        'api': 34,
        'hasRawMeasurements': true,
        'hasCarrierPhase': true,
        'adrValidRatio': 0.75,
        'hasL5': false,
        'constellations': ['GPS', 'GLO'],
        'epochs': 12,
      });
      expect(c.api, 34);
      expect(c.adrValidRatio, 0.75);
      expect(c.hasL5, isFalse);
      expect(c.constellations, ['GPS', 'GLO']);
      expect(c.epochs, 12);
    });

    test('map rusak/kosong → nilai aman (tidak layak)', () {
      final c = RawGnssCapabilities.fromMap({'api': 'x'});
      expect(c.api, 0);
      expect(c.hasRawMeasurements, isFalse);
      expect(c.constellations, isEmpty);
    });
  });
}
