import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'ntrip_sourcetable.dart' show distanceKm;

/// Uji sambungan ke satu mountpoint NTRIP (murni Dart; dipakai tombol "Test
/// connection" dan `tool/ntrip_probe.dart`).
///
/// Sourcetable tidak bisa dipakai memeriksa akun: caster seperti InaCORS
/// memberikannya tanpa login. Yang diuji di sini aliran koreksi sebenarnya.

enum NtripProbeOutcome {
  /// Koreksi mengalir.
  ok,

  /// Tersambung & akun diterima, tetapi tidak ada data sampai batas waktu.
  noData,
  unauthorized,
  mountpointNotFound,
  unreachable,
  unexpected,
}

class NtripProbeResult {
  final NtripProbeOutcome outcome;

  /// Jumlah pesan per tipe RTCM.
  final Map<int, int> messages;
  final int bytes;

  /// Baris pertama jawaban caster.
  final String statusLine;

  /// Jarak dari posisi uji ke stasiun base (RTCM 1005/1006).
  final double? baseKm;
  const NtripProbeResult(this.outcome,
      {this.messages = const {},
      this.bytes = 0,
      this.statusLine = '',
      this.baseKm});

  String get _base => baseKm == null
      ? ''
      : ' Base station is ${baseKm!.toStringAsFixed(0)} km away.';

  bool get ok => outcome == NtripProbeOutcome.ok;

  bool get hasObservations => messages.keys.any(isObservationType);
  bool get hasBasePosition =>
      messages.containsKey(1005) || messages.containsKey(1006);
  bool get hasEphemeris => messages.keys.any(rtcmEphemerisTypes.contains);

  /// Penjelasan untuk user.
  String describe(String mountpoint) => switch (outcome) {
        NtripProbeOutcome.ok when hasEphemeris =>
          'Connected to $mountpoint. Corrections are arriving.$_base',
        NtripProbeOutcome.ok =>
          'Connected to $mountpoint and corrections are arriving, but no '
              'satellite orbit data (ephemeris) yet. If Phone RTK shows no '
              'position, choose another mountpoint.$_base',
        NtripProbeOutcome.noData =>
          'The account works, but $mountpoint sent no corrections. The area '
              'may not be covered — choose another mountpoint.',
        NtripProbeOutcome.unauthorized =>
          'The caster rejected the user name or password.',
        NtripProbeOutcome.mountpointNotFound =>
          'Mountpoint $mountpoint does not exist on this caster.',
        NtripProbeOutcome.unreachable =>
          'Could not reach the caster. Check the internet connection, host '
              'and port.',
        NtripProbeOutcome.unexpected =>
          'Unexpected answer from the caster: $statusLine',
      };
}

/// Ephemeris RTCM yang dipakai mesin: GPS, BeiDou, QZSS, Galileo F/NAV & I/NAV.
/// GLONASS (1020) tidak dihitung: mesin tidak memakainya untuk HP.
const rtcmEphemerisTypes = {1019, 1042, 1044, 1045, 1046};

bool isObservationType(int t) =>
    (t >= 1001 && t <= 1004) ||
    (t >= 1009 && t <= 1012) ||
    (t >= 1071 && t <= 1137 && t % 10 >= 1 && t % 10 <= 7);

/// Kalimat NMEA GGA untuk posisi kasar (derajat).
String ggaSentence(double lat, double lon, DateTime utc) {
  String two(int v) => v.toString().padLeft(2, '0');
  String dm(double v, int degWidth) {
    final a = v.abs();
    // Dibulatkan dulu dalam 1e-4 menit agar menit tak pernah jadi 60.
    final units = (a * 60 * 10000).round();
    final deg = units ~/ 600000;
    final min = (units % 600000) / 10000;
    return '${deg.toString().padLeft(degWidth, '0')}'
        '${min.toStringAsFixed(4).padLeft(7, '0')}';
  }

  final t = utc.toUtc();
  final body = 'GPGGA,${two(t.hour)}${two(t.minute)}${two(t.second)}.00,'
      '${dm(lat, 2)},${lat < 0 ? 'S' : 'N'},'
      '${dm(lon, 3)},${lon < 0 ? 'W' : 'E'},'
      '1,08,1.0,50.0,M,0.0,M,,';
  final sum = body.codeUnits.fold(0, (a, b) => a ^ b);
  return '\$$body*${sum.toRadixString(16).toUpperCase().padLeft(2, '0')}\r\n';
}

/// Pemindai frame RTCM3 (CRC-24Q dicek) → tipe pesan.
class RtcmTypeScanner {
  final _buf = BytesBuilder(copy: false);

  /// Posisi stasiun base terakhir (derajat) dari pesan 1005/1006.
  ({double lat, double lon})? base;

  /// [p] = isi pesan 1005/1006: ECEF X/Y/Z 38-bit bertanda, satuan 0,1 mm.
  static ({double lat, double lon})? _station(List<int> p) {
    if (p.length < 19) return null;
    double ecef(int bit) {
      var v = 0;
      for (var i = bit; i < bit + 38; i++) {
        v = (v << 1) | ((p[i >> 3] >> (7 - (i & 7))) & 1);
      }
      return (v >= 1 << 37 ? v - (1 << 38) : v) * 1e-4;
    }

    final x = ecef(34), y = ecef(74), z = ecef(114);
    final r = math.sqrt(x * x + y * y);
    if (r < 1 && z.abs() < 1) return null;
    const a = 6378137.0, e2 = 0.00669437999014;
    var lat = math.atan2(z, r * (1 - e2));
    for (var i = 0; i < 5; i++) {
      final n = a / math.sqrt(1 - e2 * math.pow(math.sin(lat), 2));
      lat = math.atan2(z + e2 * n * math.sin(lat), r);
    }
    return (lat: lat * 180 / math.pi, lon: math.atan2(y, x) * 180 / math.pi);
  }

  static int crc24q(List<int> b, int from, int to) {
    var c = 0;
    for (var i = from; i < to; i++) {
      c ^= b[i] << 16;
      for (var k = 0; k < 8; k++) {
        c <<= 1;
        if (c & 0x1000000 != 0) c ^= 0x1864CFB;
      }
    }
    return c & 0xFFFFFF;
  }

  List<int> add(List<int> data) {
    _buf.add(data);
    final b = _buf.takeBytes();
    final out = <int>[];
    var i = 0;
    while (i < b.length) {
      if (b[i] != 0xD3) {
        i++;
        continue;
      }
      if (i + 3 > b.length) break;
      final end = i + 3 + (((b[i + 1] & 3) << 8) | b[i + 2]) + 3;
      if (end > b.length) break;
      final crc = (b[end - 3] << 16) | (b[end - 2] << 8) | b[end - 1];
      if (crc24q(b, i, end - 3) != crc) {
        i++;
        continue;
      }
      if (end - i >= 8) {
        final type = (b[i + 3] << 4) | (b[i + 4] >> 4);
        out.add(type);
        if (type == 1005 || type == 1006) {
          base = _station(b.sublist(i + 3, end - 3)) ?? base;
        }
      }
      i = end;
    }
    _buf.add(Uint8List.sublistView(b, i));
    return out;
  }
}

/// Minta [mountpoint] seperti rover (NTRIP v1), kirim GGA ([lat], [lon]), dan
/// baca sampai koreksi lengkap (observasi + posisi base + ephemeris) atau
/// [listen] habis ([untilComplete] false: selalu sampai habis, untuk melihat
/// semua jenis pesan). Tidak pernah melempar; password tidak pernah dicatat.
Future<NtripProbeResult> probeMountpoint({
  required String host,
  required int port,
  required String user,
  required String password,
  required String mountpoint,
  required double lat,
  required double lon,
  Duration connectTimeout = const Duration(seconds: 12),
  Duration listen = const Duration(seconds: 25),
  bool untilComplete = true,
}) async {
  final Socket socket;
  try {
    socket = await Socket.connect(host, port, timeout: connectTimeout);
  } catch (_) {
    return const NtripProbeResult(NtripProbeOutcome.unreachable);
  }

  final done = Completer<NtripProbeResult>();
  final messages = <int, int>{};
  final scanner = RtcmTypeScanner();
  final head = <int>[];
  var status = '';
  var streaming = false;
  var bytes = 0;
  Timer? gga;

  NtripProbeResult result(NtripProbeOutcome o) =>
      NtripProbeResult(o,
          messages: messages,
          bytes: bytes,
          statusLine: status,
          baseKm: scanner.base == null
              ? null
              : distanceKm(lat, lon, scanner.base!.lat, scanner.base!.lon));
  void finish(NtripProbeOutcome o) {
    if (!done.isCompleted) done.complete(result(o));
  }

  void finishStreaming() => finish(messages.keys.any(isObservationType)
      ? NtripProbeOutcome.ok
      : NtripProbeOutcome.noData);

  void sendGga() {
    try {
      socket.write(ggaSentence(lat, lon, DateTime.now().toUtc()));
    } catch (_) {}
  }

  void onData(List<int> data) {
    for (final t in scanner.add(data)) {
      messages[t] = (messages[t] ?? 0) + 1;
    }
    bytes += data.length;
    if (!untilComplete) return;
    final r = result(NtripProbeOutcome.ok);
    if (r.hasObservations && r.hasBasePosition && r.hasEphemeris) {
      finish(NtripProbeOutcome.ok);
    }
  }

  final sub = socket.listen((data) {
    if (streaming) return onData(data);
    head.addAll(data);
    final text = latin1.decode(head);
    final eol = text.indexOf('\r\n');
    if (eol < 0) return;
    status = text.substring(0, eol).trim();
    if (status.startsWith('SOURCETABLE')) {
      return finish(NtripProbeOutcome.mountpointNotFound);
    }
    if (status.contains(' 401') || status.contains(' 403')) {
      return finish(NtripProbeOutcome.unauthorized);
    }
    if (status.contains(' 404')) {
      return finish(NtripProbeOutcome.mountpointNotFound);
    }
    if (!status.contains('200')) return finish(NtripProbeOutcome.unexpected);
    streaming = true;
    sendGga();
    gga = Timer.periodic(const Duration(seconds: 5), (_) => sendGga());
    // Sisa setelah baris status (header lain diabaikan pemindai RTCM).
    if (head.length > eol + 2) onData(head.sublist(eol + 2));
  }, onError: (_) {
    streaming ? finishStreaming() : finish(NtripProbeOutcome.unexpected);
  }, onDone: () {
    streaming ? finishStreaming() : finish(NtripProbeOutcome.unexpected);
  });

  final auth = base64Encode(utf8.encode('$user:$password'));
  try {
    socket.write('GET /$mountpoint HTTP/1.0\r\n'
        'User-Agent: NTRIP Terestria/1.0\r\n'
        'Authorization: Basic $auth\r\n'
        '\r\n');
  } catch (_) {
    finish(NtripProbeOutcome.unreachable);
  }
  final timer = Timer(listen, () {
    streaming ? finishStreaming() : finish(NtripProbeOutcome.unexpected);
  });
  final r = await done.future;
  timer.cancel();
  gga?.cancel();
  await sub.cancel();
  socket.destroy();
  return r;
}
