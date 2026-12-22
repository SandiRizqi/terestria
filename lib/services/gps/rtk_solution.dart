import 'dart:math' as math;

import 'emlid_parsers.dart' show rtklibQualityLabel;
import 'ntrip_probe.dart' show rtcmEphemerisTypes;

/// Satu solusi Phone RTK per epoch (event `raw_gnss/solution`, SPEC.md §3.1).
class RtkSolution {
  final DateTime time;

  /// Kode RTKLIB: 0 none, 1 fix, 2 float, 4 dgps, 5 single.
  final int q;
  final double lat;
  final double lon;

  /// Tinggi elipsoid WGS84 (m).
  final double h;
  final double sdn;
  final double sde;
  final double sdu;
  final int ns;
  final double age;
  final double ratio;
  final double gdop;
  final double pdop;
  final double hdop;
  final double vdop;
  final double baselineKm;
  final int nbase;
  final RtkBase? base;
  final NtripStatus ntrip;
  final double rtcmBps;
  final List<RtcmMessage> rtcmMsgs;
  final Set<String> baseSats;

  /// Ringkasan mesin: kenapa epoch ini (tidak) punya posisi.
  final String diagnosis;

  /// Posisi hitungan chip HP pada saat yang sama; null = belum ada / basi.
  final PhonePosition? phone;

  const RtkSolution({
    required this.time,
    required this.q,
    required this.lat,
    required this.lon,
    required this.h,
    this.sdn = 0,
    this.sde = 0,
    this.sdu = 0,
    this.ns = 0,
    this.age = 0,
    this.ratio = 0,
    this.gdop = 0,
    this.pdop = 0,
    this.hdop = 0,
    this.vdop = 0,
    this.baselineKm = 0,
    this.nbase = 0,
    this.base,
    this.ntrip = const NtripStatus('off', 0, ''),
    this.rtcmBps = 0,
    this.rtcmMsgs = const [],
    this.baseSats = const {},
    this.diagnosis = '',
    this.phone,
  });

  bool get hasPosition => q != 0;

  /// Label kualitas app: fix / float / dgps / autonomous (sama dengan Emlid).
  String get qualityLabel => q == 0 ? 'none' : rtklibQualityLabel(q);

  /// Akurasi horizontal (m) = √(σN² + σE²).
  double get horizontalAccuracy => math.sqrt(sdn * sdn + sde * sde);

  /// Ephemeris yang dipakai mesin sudah datang lewat RTCM.
  bool get hasRtcmEphemeris =>
      rtcmMsgs.any((m) => rtcmEphemerisTypes.contains(m.type));

  static double _d(Object? v) => v is num ? v.toDouble() : 0;
  static int _i(Object? v) => v is num ? v.toInt() : 0;

  static RtkSolution? fromEvent(Object? e) {
    if (e is! Map) return null;
    final b = e['base'];
    final p = e['phone'];
    final n = e['ntrip'];
    final msgs = e['rtcmMsgs'];
    final sats = e['baseSats'];
    return RtkSolution(
      time: DateTime.fromMillisecondsSinceEpoch(_i(e['t'])),
      q: _i(e['q']),
      lat: _d(e['lat']),
      lon: _d(e['lon']),
      h: _d(e['h']),
      sdn: _d(e['sdn']),
      sde: _d(e['sde']),
      sdu: _d(e['sdu']),
      ns: _i(e['ns']),
      age: _d(e['age']),
      ratio: _d(e['ratio']),
      gdop: _d(e['gdop']),
      pdop: _d(e['pdop']),
      hdop: _d(e['hdop']),
      vdop: _d(e['vdop']),
      baselineKm: _d(e['baselineKm']),
      nbase: _i(e['nbase']),
      base: b is Map
          ? RtkBase(b['mountpoint'] as String?, _d(b['lat']), _d(b['lon']),
              _d(b['h']))
          : null,
      ntrip: n is Map
          ? NtripStatus('${n['state'] ?? 'off'}', _i(n['bytes']),
              '${n['message'] ?? ''}')
          : const NtripStatus('off', 0, ''),
      rtcmBps: _d(e['rtcmBps']),
      rtcmMsgs: msgs is List
          ? [
              for (final m in msgs)
                if (m is Map) RtcmMessage(_i(m['type']), _d(m['age']))
            ]
          : const [],
      baseSats: sats is List ? sats.map((s) => '$s').toSet() : const {},
      diagnosis: '${e['diag'] ?? ''}',
      phone: p is Map
          ? PhonePosition(_d(p['lat']), _d(p['lon']), _d(p['acc']),
              time: p['t'] is num
                  ? DateTime.fromMillisecondsSinceEpoch(_i(p['t']))
                  : null,
              altitude: (p['alt'] as num?)?.toDouble(),
              speed: (p['speed'] as num?)?.toDouble())
          : null,
    );
  }
}

class PhonePosition {
  final double lat;
  final double lon;

  /// Akurasi horizontal yang dilaporkan HP (m).
  final double accuracy;

  /// Kapan posisi ini diterima; null = tidak diketahui.
  final DateTime? time;

  /// Tinggi elipsoid WGS84 (m).
  final double? altitude;

  /// m/s.
  final double? speed;
  const PhonePosition(this.lat, this.lon, this.accuracy,
      {this.time, this.altitude, this.speed});
}

class RtkBase {
  final String? mountpoint;
  final double lat;
  final double lon;
  final double h;
  const RtkBase(this.mountpoint, this.lat, this.lon, this.h);
}

class NtripStatus {
  /// Caster menolak akun (RTKLIB meneruskan baris status HTTP-nya).
  bool get rejected => RegExp(r'\b40[13]\b').hasMatch(message);

  /// Mountpoint tidak ada (caster menjawab sourcetable).
  bool get mountpointMissing => message.startsWith('no mountp');

  /// off / waiting / connecting / streaming / error / closed
  final String state;
  final int bytes;
  final String message;
  const NtripStatus(this.state, this.bytes, this.message);
}

class RtcmMessage {
  final int type;

  /// Detik sejak terakhir diterima.
  final double age;
  const RtcmMessage(this.type, this.age);
}

/// Ephemeris dikirim bergiliran per satelit; baru disebut "tidak ada" setelah
/// koreksi mengalir selama ini.
const ephemerisPatience = Duration(seconds: 90);

/// Penjelasan masalah koreksi untuk user; null = koreksi berjalan normal.
/// RTKLIB: waiting = menunggu sambung/jawaban, connecting = tersambung tetapi
/// belum ada data, pesan `timeout` = 30 dtk tanpa data. [streamingFor] = lama
/// koreksi sudah mengalir.
String? correctionProblem(RtkSolution s,
    {String? mountpoint, Duration? streamingFor}) {
  final n = s.ntrip;
  final mp = mountpoint ?? 'the mountpoint';
  if (n.state == 'off') return null;
  if (n.state == 'streaming') {
    final waited = streamingFor != null && streamingFor > ephemerisPatience;
    if (waited && !s.hasRtcmEphemeris && !s.hasPosition) {
      return '$mp sends no satellite orbit data (ephemeris). Choose another '
          'mountpoint';
    }
    return null;
  }
  if (n.rejected) {
    return 'The caster rejected the user name or password. Check your NTRIP '
        'account';
  }
  if (n.mountpointMissing) return 'Mountpoint $mp does not exist on this caster';
  if (n.message.startsWith('timeout')) {
    return '$mp sends no corrections here. Trying again';
  }
  return 'Connecting to $mp. Waiting for corrections';
}
