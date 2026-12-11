import 'dart:math' as math;

import 'ntrip_probe.dart' show rtcmEphemerisTypes;

/// Sourcetable NTRIP + pemilihan mountpoint otomatis (SPEC.md asumsi 13).

class NtripMountpoint {
  final String name;
  final String identifier;
  final String format;
  final String navSystem;
  final String network;
  final String country;
  final double lat;
  final double lon;

  /// Caster butuh GGA dari rover (field nmea = 1).
  final bool needsNmea;

  /// 0 = stasiun tunggal, 1 = jaringan (VRS/MAX/iMAX).
  final int solution;

  /// Mountpoint mengirim ephemeris (RTCM 1019/1020/1042/1044–1046) menurut
  /// kolom format-details; null = sourcetable tidak merinci pesannya.
  final bool? hasEphemeris;

  const NtripMountpoint({
    required this.name,
    this.identifier = '',
    this.format = '',
    this.navSystem = '',
    this.network = '',
    this.country = '',
    required this.lat,
    required this.lon,
    this.needsNmea = false,
    this.solution = 0,
    this.hasEphemeris,
  });

  bool get isRtcm3 => format.toUpperCase().replaceAll(' ', '').startsWith('RTCM3');

  /// Mountpoint jaringan: solution=1, atau nama/identifier menyebut
  /// VRS/MAX/iMAX/NRTK sambil meminta GGA.
  bool get isNetwork {
    if (solution == 1) return true;
    final t = '$name $identifier'.toUpperCase();
    return needsNmea &&
        (t.contains('VRS') || t.contains('MAX') || t.contains('NRTK'));
  }

  /// Caster memilih sendiri stasiun terdekat dari GGA rover (mis.
  /// `Nearest-rtcm3` InaCORS): satu base nyata, berlaku di mana saja. Dikenali
  /// dari namanya: banyak caster memberi `nmea=1` pada stasiun biasa.
  bool get isNearest =>
      needsNmea &&
      !isNetwork &&
      RegExp('NEAR|CLOSEST|AUTO').hasMatch('$name $identifier'.toUpperCase());

  /// Koordinat sourcetable hanya bermakna untuk stasiun tetap. Mountpoint
  /// nearest / jaringan ber-GGA mengikuti rover; koordinatnya titik sembarang.
  bool get hasFixedPosition => !needsNmea || (!isNetwork && !isNearest);

  /// Koreksi MAC (nama "MAX", bukan "iMAX"): selisih antar-stasiun RTCM
  /// 1014–1017 tidak didukung RTKLIB, jadi hanya master yang terpakai.
  bool get isMac =>
      isNetwork && RegExp(r'(^|[^I])MAX').hasMatch(name.toUpperCase());

  /// Satu baris `STR;…` → mountpoint; null bila bukan STR / rusak.
  static NtripMountpoint? parseStr(String line) {
    final f = line.split(';');
    if (f.length < 13 || f[0].trim() != 'STR') return null;
    final lat = double.tryParse(f[9].trim());
    final lon = double.tryParse(f[10].trim());
    if (f[1].trim().isEmpty || lat == null || lon == null) return null;

    return NtripMountpoint(
      name: f[1].trim(),
      identifier: f[2].trim(),
      format: f[3].trim(),
      navSystem: f[6].trim(),
      network: f[7].trim(),
      country: f[8].trim(),
      lat: lat,
      // Sebagian caster memakai 0–360.
      lon: lon > 180 ? lon - 360 : lon,
      needsNmea: f[11].trim() == '1',
      solution: int.tryParse(f[12].trim()) ?? 0,
      hasEphemeris: _ephemerisIn(f[4]),
    );
  }

  /// Kolom format-details, mis. `1005(10),1077(1),1019(30)`.
  static bool? _ephemerisIn(String details) {
    final types = RegExp(r'\b1\d{3}\b')
        .allMatches(details)
        .map((m) => int.parse(m[0]!))
        .toSet();
    return types.isEmpty ? null : types.any(rtcmEphemerisTypes.contains);
  }
}

class SourcetableParseResult {
  final List<NtripMountpoint> mountpoints;

  /// Baris status pertama (mis. `SOURCETABLE 200 OK`, `HTTP/1.1 401 …`).
  final String statusLine;
  const SourcetableParseResult(this.mountpoints, this.statusLine);

  bool get ok =>
      statusLine.contains('200') || mountpoints.isNotEmpty;
  bool get unauthorized => statusLine.contains('401');
}

/// Parse balasan caster (NTRIP v1 `SOURCETABLE 200 OK` atau HTTP v2).
SourcetableParseResult parseSourcetable(String response) {
  final lines = response.split(RegExp(r'\r?\n'));
  final status = lines.isEmpty ? '' : lines.first.trim();
  final mps = <NtripMountpoint>[];
  for (final l in lines) {
    final m = NtripMountpoint.parseStr(l);
    if (m != null) mps.add(m);
  }
  return SourcetableParseResult(mps, status);
}

/// Jarak great-circle (km).
double distanceKm(double lat1, double lon1, double lat2, double lon2) =>
    distanceKmBetween(lat1, lon1, lat2, lon2);

double distanceKmBetween(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0088;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLon = rad(lon2 - lon1);
  final a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a.toDouble())));
}

class MountpointChoice {
  final NtripMountpoint mountpoint;

  /// Jarak ke stasiun; 0 bila tidak diketahui (lihat [hasDistance]).
  final double distanceKm;
  final bool isNetwork;

  /// Stasiun tunggal > [farBaseKm]: akurasi HP turun.
  final bool tooFar;

  const MountpointChoice(
      this.mountpoint, this.distanceKm, this.isNetwork, this.tooFar);

  factory MountpointChoice.at(NtripMountpoint m, double lat, double lon) {
    final d = m.hasFixedPosition || m.isNetwork
        ? distanceKmBetween(lat, lon, m.lat, m.lon)
        : 0.0;
    return MountpointChoice(
        m, d, m.isNetwork, m.hasFixedPosition && !m.isNetwork && d > farBaseKm);
  }

  /// Jarak bermakna untuk ditampilkan (stasiun tetap saja).
  bool get hasDistance => mountpoint.hasFixedPosition && distanceKm > 0;
}

/// Jaringan dianggap mencakup lokasi bila titik acuannya ≤ ini.
const double networkCoverageKm = 150;
const double farBaseKm = 20;
const double switchMinGainKm = 5;
const double switchMinGainRatio = 0.2;

/// Pilih mountpoint untuk posisi (lat, lon):
/// 1. mountpoint "nearest" (caster memilih stasiun terdekat dari GGA) — selalu
///    benar di mana pun, mis. InaCORS di luar Jawa yang tak punya jaringan;
/// 2. jaringan RTCM3 yang mencakup lokasi (terdekat), MAC paling akhir;
/// 3. stasiun tunggal RTCM3 terdekat.
/// Bila [current] ada, pindah hanya bila kandidat lebih dekat ≥ 5 km DAN
/// ≥ 20 %, dan tidak pernah saat [capturing] (fix hilang saat ganti base).
/// [current] jaringan dipertahankan selama masih mencakup lokasi.
MountpointChoice? chooseMountpoint(
  List<NtripMountpoint> all,
  double lat,
  double lon, {
  String? current,
  bool capturing = false,
}) {
  final rtcm = all.where((m) => m.isRtcm3).toList();
  if (rtcm.isEmpty) return null;
  final nearest = rtcm.where((m) => m.isNearest).firstOrNull;
  if (nearest != null) return MountpointChoice.at(nearest, lat, lon);

  final scored = rtcm.map((m) => MountpointChoice.at(m, lat, lon)).toList()
    ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
  final covering = scored
      .where((c) => c.isNetwork && c.distanceKm <= networkCoverageKm)
      .toList();
  final noMac = covering.where((c) => !c.mountpoint.isMac).toList();
  final networks = noMac.isNotEmpty ? noMac : covering;
  final best = networks.isNotEmpty
      ? networks.first
      : scored.firstWhere((c) => !c.isNetwork, orElse: () => scored.first);

  final cur = current == null
      ? null
      : scored.where((c) => c.mountpoint.name == current).firstOrNull;
  if (cur == null || cur.mountpoint.name == best.mountpoint.name) return best;
  if (capturing) return cur;
  if (cur.isNetwork && cur.distanceKm <= networkCoverageKm) return cur;
  if (best.isNetwork && !cur.isNetwork) return best; // jaringan selalu lebih baik
  final gain = cur.distanceKm - best.distanceKm;
  if (gain >= switchMinGainKm && gain >= cur.distanceKm * switchMinGainRatio) {
    return best;
  }
  return cur;
}
