import 'dart:math' as math;
import 'dart:ui' show Offset;

/// Model murni layar GNSS Status (SPEC.md §3.1b): parse event satelit dari
/// RawGnssPlugin dan hitung ringkasan untuk skyplot, bar SNR, dan tabel.

/// Urutan baku konstelasi di UI.
const List<String> constellationOrder = [
  'GPS',
  'GLO',
  'GAL',
  'BDS',
  'QZS',
  'IRN',
  'SBS',
];

const Map<String, String> constellationLabel = {
  'GPS': 'GPS',
  'GLO': 'GLONASS',
  'GAL': 'Galileo',
  'BDS': 'BeiDou',
  'QZS': 'QZSS',
  'IRN': 'NavIC',
  'SBS': 'SBAS',
};

double? _d(Object? v) => v is num ? v.toDouble() : null;
int? _i(Object? v) => v is num ? v.toInt() : null;

class GnssSignal {
  final String band;
  final double cn0;
  final bool adrValid;
  final bool cycleSlip;
  final double lockSec;

  const GnssSignal({
    required this.band,
    required this.cn0,
    required this.adrValid,
    required this.cycleSlip,
    required this.lockSec,
  });

  static GnssSignal? fromMap(Object? m) {
    if (m is! Map) return null;
    final band = m['band'];
    final cn0 = _d(m['cn0']);
    if (band is! String || cn0 == null) return null;
    return GnssSignal(
      band: band,
      cn0: cn0,
      adrValid: m['adrValid'] == true,
      cycleSlip: m['cycleSlip'] == true,
      lockSec: _d(m['lockSec']) ?? 0,
    );
  }
}

class GnssSatellite {
  final String sys;
  final int prn;
  final double az;
  final double el;
  final bool used;
  final bool hasEph;

  /// Juga diterima dari base (Fase 2, dari RTKLIB).
  final bool inBase;
  final List<GnssSignal> signals;

  const GnssSatellite({
    required this.sys,
    required this.prn,
    required this.az,
    required this.el,
    required this.used,
    required this.hasEph,
    this.inBase = false,
    this.signals = const [],
  });

  String get key => '$sys$prn';

  double? get maxCn0 => signals.isEmpty
      ? null
      : signals.map((s) => s.cn0).reduce(math.max);

  static GnssSatellite? fromMap(Object? m) {
    if (m is! Map) return null;
    final sys = m['sys'];
    final prn = _i(m['prn']);
    if (sys is! String || prn == null) return null;
    final sigs = m['signals'];
    return GnssSatellite(
      sys: sys,
      prn: prn,
      az: _d(m['az']) ?? 0,
      el: _d(m['el']) ?? 0,
      used: m['used'] == true,
      hasEph: m['hasEph'] == true,
      inBase: m['inBase'] == true,
      signals: sigs is List
          ? sigs.map(GnssSignal.fromMap).whereType<GnssSignal>().toList()
          : const [],
    );
  }
}

class ConstellationSummary {
  final int tracked;
  final int used;

  /// Rata-rata C/N0 semua sinyal; null bila tak ada sinyal.
  final double? meanCn0;
  const ConstellationSummary(this.tracked, this.used, this.meanCn0);
}

class GnssSnapshot {
  final DateTime? time;
  final List<GnssSatellite> satellites;

  const GnssSnapshot(this.time, this.satellites);

  static const empty = GnssSnapshot(null, []);

  factory GnssSnapshot.fromEvent(Object? e) {
    if (e is! Map) return empty;
    final t = _i(e['t']);
    final sats = e['sats'];
    return GnssSnapshot(
      t == null ? null : DateTime.fromMillisecondsSinceEpoch(t),
      sats is List
          ? sats.map(GnssSatellite.fromMap).whereType<GnssSatellite>().toList()
          : const [],
    );
  }

  int get trackedCount => satellites.length;
  int get usedCount => satellites.where((s) => s.used).length;
  int get dualFrequencyCount =>
      satellites.where((s) => s.signals.length >= 2).length;

  /// [systems] kosong = semua.
  List<GnssSatellite> filtered(Set<String> systems) => systems.isEmpty
      ? satellites
      : satellites.where((s) => systems.contains(s.sys)).toList();

  Map<String, ConstellationSummary> byConstellation() {
    final groups = <String, List<GnssSatellite>>{};
    for (final s in satellites) {
      groups.putIfAbsent(s.sys, () => []).add(s);
    }
    int rank(String sys) {
      final i = constellationOrder.indexOf(sys);
      return i < 0 ? constellationOrder.length : i;
    }

    final keys = groups.keys.toList()
      ..sort((a, b) => rank(a).compareTo(rank(b)));
    return {
      for (final k in keys)
        k: () {
          final list = groups[k]!;
          final cn0s = [for (final s in list) ...s.signals.map((g) => g.cn0)];
          return ConstellationSummary(
            list.length,
            list.where((s) => s.used).length,
            cn0s.isEmpty ? null : cn0s.reduce((a, b) => a + b) / cn0s.length,
          );
        }()
    };
  }
}

enum Cn0Level { weak, fair, strong }

/// <25 dB-Hz lemah, 25–35 cukup, >35 kuat.
Cn0Level cn0Level(double cn0) => cn0 < 25
    ? Cn0Level.weak
    : cn0 <= 35
        ? Cn0Level.fair
        : Cn0Level.strong;

/// Posisi satelit di skyplot (pusat = zenit, tepi = horizon, utara ke atas).
Offset skyplotOffset(double azDeg, double elDeg, double radius) {
  final el = elDeg.clamp(0, 90).toDouble();
  final r = radius * (90 - el) / 90;
  final az = azDeg * math.pi / 180;
  return Offset(r * math.sin(az), -r * math.cos(az));
}
