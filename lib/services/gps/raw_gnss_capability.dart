/// Kemampuan HP untuk Phone RTK (spec §1 butir 1) dan penilaiannya.
///
/// Data diambil dari probe native `capabilities()` (RawGnssPlugin.kt): API
/// level + hasil mendengarkan `GnssMeasurement` beberapa detik. Penilaian di
/// sini murni agar alasan penolakan teruji tanpa perangkat.
library;

/// Alasan provider Phone RTK tidak bisa dipakai.
enum RawGnssBlocker {
  notAndroid,
  apiTooLow,
  noRawMeasurements,
  noCarrierPhase,
  needsForceFullTracking,
}

/// Catatan yang tidak memblokir.
enum RawGnssNote { l1Only }

/// Android 7 (API 24) = API raw GNSS pertama.
const int rawGnssMinApi = 24;

/// Android 9–11 (API 28–30) menjalankan GNSS duty cycling; carrier phase baru
/// kontinu bila Developer option "Force full GNSS measurements" menyala.
/// Android 12+ (API 31) bisa meminta full tracking dari app.
const int dutyCycleFromApi = 28;
const int fullTrackingRequestApi = 31;

/// Rasio minimum measurement dengan ADR valid agar carrier phase dianggap
/// kontinu (bukan sisa duty cycling).
const double minAdrValidRatio = 0.5;

class RawGnssCapabilities {
  final int api;
  final bool hasRawMeasurements;
  final bool hasCarrierPhase;

  /// Porsi measurement (0–1) selama probe yang ADR-nya VALID.
  final double adrValidRatio;
  final bool hasL5;

  /// Kode konstelasi: GPS, GLO, GAL, BDS, QZS, IRN, SBS.
  final List<String> constellations;

  /// Jumlah epoch measurement yang diterima selama probe.
  final int epochs;

  const RawGnssCapabilities({
    required this.api,
    required this.hasRawMeasurements,
    required this.hasCarrierPhase,
    required this.adrValidRatio,
    required this.hasL5,
    required this.constellations,
    required this.epochs,
  });

  factory RawGnssCapabilities.fromMap(Map<dynamic, dynamic> m) {
    int asInt(Object? v) => v is num ? v.toInt() : 0;
    double asDouble(Object? v) => v is num ? v.toDouble() : 0;
    bool asBool(Object? v) => v == true;
    final cons = m['constellations'];
    return RawGnssCapabilities(
      api: asInt(m['api']),
      hasRawMeasurements: asBool(m['hasRawMeasurements']),
      hasCarrierPhase: asBool(m['hasCarrierPhase']),
      adrValidRatio: asDouble(m['adrValidRatio']),
      hasL5: asBool(m['hasL5']),
      constellations:
          cons is List ? cons.map((e) => e.toString()).toList() : const [],
      epochs: asInt(m['epochs']),
    );
  }
}

class RawGnssEligibility {
  final bool eligible;
  final RawGnssBlocker? blocker;
  final List<RawGnssNote> notes;

  /// Penjelasan untuk user (bahasa Inggris, teks UI).
  final String message;

  const RawGnssEligibility._(
      this.eligible, this.blocker, this.notes, this.message);
}

RawGnssEligibility evaluateRawGnss(RawGnssCapabilities c,
    {required bool isAndroid}) {
  RawGnssEligibility no(RawGnssBlocker b, String msg) =>
      RawGnssEligibility._(false, b, const [], msg);

  if (!isAndroid) {
    return no(RawGnssBlocker.notAndroid,
        'Phone RTK needs raw GNSS data, which only Android provides.');
  }
  if (c.api < rawGnssMinApi) {
    return no(RawGnssBlocker.apiTooLow,
        'Phone RTK needs Android 7 or newer. This phone runs API ${c.api}.');
  }
  if (!c.hasRawMeasurements || c.epochs == 0) {
    return no(RawGnssBlocker.noRawMeasurements,
        'This phone does not share raw GNSS measurements, so RTK is not possible.');
  }
  final dutyCycled =
      c.api >= dutyCycleFromApi && c.api < fullTrackingRequestApi;
  final carrierOk = c.hasCarrierPhase && c.adrValidRatio >= minAdrValidRatio;
  if (!carrierOk) {
    if (dutyCycled) {
      return no(
          RawGnssBlocker.needsForceFullTracking,
          'Carrier phase is not continuous. Turn on Developer options > '
          '"Force full GNSS measurements", then check again.');
    }
    return no(RawGnssBlocker.noCarrierPhase,
        'This phone does not report carrier phase, so it cannot reach RTK accuracy.');
  }
  final notes = <RawGnssNote>[if (!c.hasL5) RawGnssNote.l1Only];
  return RawGnssEligibility._(
      true,
      null,
      notes,
      notes.isEmpty
          ? 'This phone supports Phone RTK (dual-frequency).'
          : 'This phone supports Phone RTK on L1 only. Fixes take longer and '
              'are less reliable than on dual-frequency phones.');
}
