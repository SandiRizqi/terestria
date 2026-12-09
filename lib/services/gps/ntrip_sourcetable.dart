import 'dart:math' as math;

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

  /// Mountpoint mengirim ephemeris (RTCM 1019/1020/1042/1044/1046).
  final bool hasEphemeris;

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
    this.hasEphemeris = false,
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

  /// Satu baris `STR;…` → mountpoint; null bila bukan STR / rusak.
  static NtripMountpoint? parseStr(String line) {
    final f = line.split(';');
    if (f.length < 13 || f[0].trim() != 'STR') return null;
    final lat = double.tryParse(f[9].trim());
    final lon = double.tryParse(f[10].trim());
    if (f[1].trim().isEmpty || lat == null || lon == null) return null;

    // Cek apakah mountpoint mengirim ephemeris (RTCM 1019/1020/1042/1044/1046)
    // Format field (index 3): "RTCM 3", "RTCM 3 (1005/1019)", dll
    final format = f[3].trim();
    final hasEphemeris = _checkEphemerisInFormat(format);

    return NtripMountpoint(
      name: f[1].trim(),
      identifier: f[2].trim(),
      format: format,
      navSystem: f[6].trim(),
      network: f[7].trim(),
      country: f[8].trim(),
      lat: lat,
      // Sebagian caster memakai 0–360.
      lon: lon > 180 ? lon - 360 : lon,
      needsNmea: f[11].trim() == '1',
      solution: int.tryParse(f[12].trim()) ?? 0,
      hasEphemeris: hasEphemeris,
    );
  }

  /// Cek apakah format mengandung ephemeris info
  static bool _checkEphemerisInFormat(String format) {
    final f = format.toUpperCase();
    // Jika ada "NONE" atau "BASE" kemungkinan tidak kirim ephemeris
    if (f.contains('NONE') || f.contains('BASE')) return false;
    // Jika format RTCM 3 dan tidak ada indikasi tanpa ephemeris, asumsi ada
    if (f.startsWith('RTCM 3')) return true;
    return false;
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
double distanceKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0088;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLon = rad(lon2 - lon1);
  final a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a.toDouble())));
}

class MountpointChoice {
  final NtripMountpoint mountpoint;
  final double distanceKm;
  final bool isNetwork;

  /// Stasiun tunggal > [farBaseKm]: akurasi HP turun.
  final bool tooFar;

  /// Mountpoint tidak mengirim ephemeris (RTCM 1019/1020/1042/1044/1046).
  final bool noEphemeris;

  const MountpointChoice(
      this.mountpoint, this.distanceKm, this.isNetwork, this.tooFar, {
      this.noEphemeris = false,
    });
}

/// Jaringan dianggap mencakup lokasi bila titik acuannya ≤ ini.
const double networkCoverageKm = 150;
const double farBaseKm = 20;
const double switchMinGainKm = 5;
const double switchMinGainRatio = 0.2;

/// Pilih mountpoint untuk posisi (lat, lon):
/// 1. jaringan RTCM3 yang mencakup lokasi (terdekat), bila ada;
/// 2. bila tidak, stasiun tunggal RTCM3 terdekat.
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
  MountpointChoice choice(NtripMountpoint m) {
    final d = distanceKm(lat, lon, m.lat, m.lon);
    final tooFar = !m.isNetwork && d > farBaseKm;
    final noEphemeris = !m.hasEphemeris;
    return MountpointChoice(m, d, m.isNetwork, tooFar, noEphemeris: noEphemeris);
  }

  final scored = rtcm.map(choice).toList()
    ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
  final networks =
      scored.where((c) => c.isNetwork && c.distanceKm <= networkCoverageKm);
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
