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
}) =>
    RawGnssCapabilities(
      api: api,
      hasRawMeasurements: raw,
      hasCarrierPhase: carrier,
      adrValidRatio: adrRatio,
      hasL5: l5,
      constellations: constellations,
      epochs: epochs,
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

    test('Android 9–11 tanpa carrier phase → minta Force full GNSS', () {
      final e = evaluateRawGnss(caps(api: 29, carrier: false, adrRatio: 0),
          isAndroid: true);
      expect(e.blocker, RawGnssBlocker.needsForceFullTracking);
      expect(e.message, contains('Force full GNSS measurements'));
    });

    test('Android 9–11 carrier phase putus-putus → minta Force full GNSS', () {
      final e = evaluateRawGnss(caps(api: 30, adrRatio: 0.3), isAndroid: true);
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
