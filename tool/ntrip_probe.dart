// Uji akun dan mountpoint NTRIP dari komputer, dengan kode yang sama seperti
// tombol "Test connection" di aplikasi:
//
//   dart run tool/ntrip_probe.dart [lat] [lon] [host] [port]
//
// Tiap mountpoint didengarkan 60 detik agar semua jenis ephemeris terlihat.
// Hentikan dulu Phone RTK di HP: akun bisa dibatasi satu koneksi.
//
// User name dan password diminta saat berjalan (password tidak ditampilkan
// dan tidak disimpan).
import 'dart:io';

import 'package:geoform_app/services/gps/ntrip_probe.dart';

Future<void> main(List<String> args) async {
  final lat = args.isNotEmpty ? double.parse(args[0]) : -0.50;
  final lon = args.length > 1 ? double.parse(args[1]) : 117.15; // Samarinda
  final host = args.length > 2 ? args[2] : 'nrtk.big.go.id';
  final port = args.length > 3 ? int.parse(args[3]) : 2001;

  stdout.write('NTRIP user name: ');
  final user = stdin.readLineSync()?.trim() ?? '';
  stdout.write('NTRIP password (hidden): ');
  var password = '';
  final tty = stdin.hasTerminal;
  if (tty) stdin.echoMode = false;
  try {
    password = stdin.readLineSync() ?? '';
  } finally {
    if (tty) stdin.echoMode = true;
  }
  stdout.writeln('\nTesting $host:$port near $lat, $lon (about 1 minute per mountpoint) …\n');

  for (final mp in const ['Nearest-rtcm3', 'vrs-rtcm3', 'imax-rtcm3', 'max-rtcm3']) {
    final r = await probeMountpoint(
        host: host, port: port, user: user, password: password,
        mountpoint: mp, lat: lat, lon: lon,
        listen: const Duration(seconds: 60), untilComplete: false);
    final types = r.messages.keys.toList()..sort();
    stdout.writeln('$mp: ${r.outcome.name}  (${r.statusLine}, ${r.bytes} bytes)');
    stdout.writeln('   RTCM types    : ${types.isEmpty ? '-' : types.join(', ')}');
    stdout.writeln('   observations  : ${r.hasObservations}');
    stdout.writeln('   base position : ${r.hasBasePosition}');
    final km = r.baseKm;
    stdout.writeln('   base distance : ${km == null ? '-' : '${km.toStringAsFixed(1)} km'}');
    String eph(String name, List<int> t) =>
        '$name ${t.any(r.messages.containsKey) ? 'yes' : 'no'}';
    stdout.writeln('   ephemeris     : ${[
      eph('GPS', [1019]),
      eph('Galileo', [1045, 1046]),
      eph('BeiDou', [1042]),
      eph('QZSS', [1044]),
    ].join(', ')}');
    if (r.outcome == NtripProbeOutcome.unauthorized ||
        r.outcome == NtripProbeOutcome.unreachable) {
      stdout.writeln('   ${r.describe(mp)}');
      break;
    }
  }
}
