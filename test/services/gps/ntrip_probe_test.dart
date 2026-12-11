import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/ntrip_probe.dart';

/// Frame RTCM3 berisi tipe pesan [type] (isi lain nol).
List<int> frame(int type, {int len = 20}) {
  final p = List<int>.filled(len, 0);
  p[0] = type >> 4;
  p[1] = (type & 0xF) << 4;
  final f = [0xD3, len >> 8, len & 0xFF, ...p];
  final c = RtcmTypeScanner.crc24q(f, 0, f.length);
  return [...f, c >> 16, (c >> 8) & 0xFF, c & 0xFF];
}

/// Frame 1005 contoh standar RTCM (stasiun 2003, Amerika Serikat).
final station1005 = [
  for (var i = 0; i < _hex1005.length; i += 2)
    int.parse(_hex1005.substring(i, i + 2), radix: 16)
];
const _hex1005 = 'D300133ED7D30202980EDEEF34B4BD62AC0941986F33360B98';

/// Caster seperti InaCORS: sourcetable terbuka, 401 bila akun salah, dan data
/// baru mengalir setelah GGA.
Future<ServerSocket> caster(List<int> types, {List<String>? gga}) async {
  final srv = await ServerSocket.bind('127.0.0.1', 0);
  final good = base64Encode(utf8.encode('u:p#1'));
  srv.listen((s) {
    final buf = StringBuffer();
    var sent = false;
    s.listen((d) {
      buf.write(latin1.decode(d));
      final t = buf.toString();
      if (!t.contains('\r\n\r\n') || sent) return;
      if (!t.startsWith('GET /Nearest-rtcm3 ')) {
        sent = true;
        s.write('SOURCETABLE 200 OK\r\n\r\nENDSOURCETABLE\r\n');
      } else if (!t.contains('Basic $good')) {
        sent = true;
        s.write('HTTP/1.0 401 Unauthorized\r\n\r\n');
        s.close();
      } else if (!t.contains('GGA')) {
        if (!t.contains('\u0000')) s.write('ICY 200 OK\r\n\r\n');
        buf.write('\u0000'); // sudah dijawab
      } else {
        sent = true;
        gga?.add(t.substring(t.indexOf(r'$GPGGA')).trim());
        for (final type in types) {
          s.add(type == 1005 ? station1005 : frame(type));
        }
      }
    }, onError: (_) {});
  });
  return srv;
}

Future<NtripProbeResult> probe(ServerSocket s,
        {String password = 'p#1', String mp = 'Nearest-rtcm3'}) =>
    probeMountpoint(
        host: '127.0.0.1',
        port: s.port,
        user: 'u',
        password: password,
        mountpoint: mp,
        lat: -2.53,
        lon: 112.94,
        listen: const Duration(milliseconds: 600));

void main() {
  test('GGA: derajat-menit, belahan bumi, checksum', () {
    final g = ggaSentence(-2.53, 112.94, DateTime.utc(2026, 12, 11, 1, 2, 3));
    expect(g, startsWith(r'$GPGGA,010203.00,0231.8000,S,11256.4000,E,1,08,'));
    final body = g.substring(1, g.indexOf('*'));
    final sum = body.codeUnits.fold(0, (a, b) => a ^ b);
    expect(g.trim().split('*').last,
        sum.toRadixString(16).toUpperCase().padLeft(2, '0'));
    // Pembulatan tidak boleh menghasilkan menit 60.
    expect(ggaSentence(1.99999999, 0, DateTime.utc(2026)), contains(',0200.0000,N,'));
  });

  test('CRC-24Q: contoh frame 1005 dari standar RTCM', () {
    final s = RtcmTypeScanner();
    expect(s.add(station1005), [1005]);
    // ECEF di standar: 1114104.5999, -4850729.7108, 3975521.4643
    expect(s.base!.lat, closeTo(38.80476, 1e-4));
    expect(s.base!.lon, closeTo(-77.06476, 1e-4));
  });

  test('pemindai: frame terpotong dan sampah di antaranya', () {
    final s = RtcmTypeScanner();
    final all = [0xD3, 1, 2, ...frame(1077), 9, 9, ...frame(1019)];
    final got = <int>[];
    for (final b in all) {
      got.addAll(s.add([b]));
    }
    // Penanda palsu di depan menahan sampai panjangnya terpenuhi.
    got.addAll(s.add(List.filled(1100, 0)));
    expect(got, [1077, 1019]);
  });

  test('caster ber-GGA: GGA dikirim, koreksi lengkap → ok', () async {
    final gga = <String>[];
    final s = await caster([1005, 1077, 1019], gga: gga);
    addTearDown(s.close);
    final r = await probe(s);
    expect(r.outcome, NtripProbeOutcome.ok);
    expect(r.hasEphemeris, isTrue);
    expect(gga.single, contains('0231.8000,S,11256.4000,E'));
    expect(r.describe('X'), contains('arriving'));
    expect(r.baseKm, greaterThan(10000));
    expect(r.describe('X'), contains('km away'));
  });

  test('untilComplete false: mendengarkan sampai waktu habis', () async {
    final s = await caster([1005, 1077, 1019]);
    addTearDown(s.close);
    final t = Stopwatch()..start();
    await probeMountpoint(
        host: '127.0.0.1', port: s.port, user: 'u', password: 'p#1',
        mountpoint: 'Nearest-rtcm3', lat: -2.5, lon: 112.9,
        listen: const Duration(milliseconds: 400), untilComplete: false);
    expect(t.elapsedMilliseconds, greaterThan(380));
  });

  test('koreksi tanpa ephemeris → ok dengan peringatan', () async {
    final s = await caster([1005, 1077]);
    addTearDown(s.close);
    final r = await probe(s);
    expect(r.ok, isTrue);
    expect(r.hasEphemeris, isFalse);
    expect(r.describe('X'), contains('ephemeris'));
  });

  test('tersambung tetapi tanpa data → noData, bukan akun salah', () async {
    final s = await caster([]);
    addTearDown(s.close);
    final r = await probe(s);
    expect(r.outcome, NtripProbeOutcome.noData);
    expect(r.describe('X'), contains('account works'));
  });

  test('password salah / mountpoint salah / server mati', () async {
    final s = await caster([1077]);
    expect((await probe(s, password: 'x')).outcome, NtripProbeOutcome.unauthorized);
    expect((await probe(s, mp: 'nope')).outcome,
        NtripProbeOutcome.mountpointNotFound);
    await s.close();
    expect((await probe(s)).outcome, NtripProbeOutcome.unreachable);
  });
}
