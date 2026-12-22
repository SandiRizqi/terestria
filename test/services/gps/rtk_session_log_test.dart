import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/rtk_session_log.dart';
import 'package:geoform_app/services/gps/rtk_solution.dart';

void main() {
  final t0 = DateTime(2026, 12, 22, 9);
  RtkSolution at(num sec,
          {int q = 2, String diag = 'sats 40', int bytes = 0, String msg = ''}) =>
      RtkSolution(
          time: t0.add(Duration(milliseconds: (sec * 1000).round())),
          q: q,
          lat: 0,
          lon: 0,
          h: 0,
          diagnosis: diag,
          rtcmMsgs: const [RtcmMessage(1006, 1), RtcmMessage(1004, 1)],
          baseSats: const {'G01', 'G02'},
          ntrip: NtripStatus('streaming', bytes, msg));

  test('ringkasan setelah 1 menit: mutu, sinyal putus, koreksi', () {
    final log = RtkSessionLog();
    final lines = <String>[];
    for (var i = 0; i <= 60; i++) {
      if (i > 20 && i < 26) continue; // sinyal putus 6 detik
      lines.addAll(log.add(at(i, bytes: i * 10), mountpoint: 'imax-rtcm3'));
    }
    expect(lines, hasLength(1));
    expect(lines.single, contains('float 56'));
    expect(lines.single, contains('signal gaps 1, 6.0 s in total, longest 6.0 s'));
    expect(lines.single,
        contains('corrections 600 bytes from imax-rtcm3, RTCM 1004,1006, 2 base'));
  });

  test('status tanpa sinyal tidak dihitung sebagai data satelit', () {
    final log = RtkSessionLog()..add(at(0));
    for (var s = 3; s <= 30; s += 3) {
      log.add(at(s, q: 0, diag: RtkSessionLog.noSignals));
    }
    expect(log.finish().single,
        allOf(contains('none 0'), contains('signal gaps 1, 30.0 s in total')));
    expect(log.finish(), isEmpty);
  });

  test('ringkasan berikutnya tiap 5 menit, hitungan mulai dari nol', () {
    final log = RtkSessionLog();
    final lines = [for (var i = 0; i <= 361; i++) ...log.add(at(i, bytes: i))];
    expect(lines, hasLength(2));
    expect(lines.last, allOf(contains('last 5.0 min'), contains('corrections 300 bytes')));
  });

  test('mesin mulai ulang: byte tidak negatif', () {
    final log = RtkSessionLog()..add(at(0, bytes: 5000));
    log.add(at(10, bytes: 40));
    expect(log.finish().single, contains('corrections 40 bytes'));
  });

  test('pesan caster dicatat saat berubah, tidak membanjiri log', () {
    final log = RtkSessionLog();
    final lines = [
      for (var i = 0; i < 40; i++)
        ...log.add(at(i, msg: i.isEven ? 'timeout' : 'connecting...'))
    ];
    expect(lines, ['NTRIP: timeout', 'NTRIP: connecting...']);
    expect(log.add(at(41, msg: 'ERROR\r\n${'x' * 300}')).single.length,
        lessThan(140));
  });
}
