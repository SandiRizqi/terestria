// Uji akun dan mountpoint NTRIP dari komputer, dengan kode yang sama seperti
// tombol "Test connection" di aplikasi:
//
//   dart run tool/ntrip_probe.dart [lat] [lon] [host] [port]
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
  stdout.writeln('\nTesting $host:$port near $lat, $lon …\n');

  for (final mp in const ['Nearest-rtcm3', 'vrs-rtcm3', 'imax-rtcm3', 'max-rtcm3']) {
    final r = await probeMountpoint(
        host: host, port: port, user: user, password: password,
        mountpoint: mp, lat: lat, lon: lon);
    final types = r.messages.keys.toList()..sort();
    stdout.writeln('$mp: ${r.outcome.name}  (${r.statusLine}, ${r.bytes} bytes)');
    stdout.writeln('   RTCM types    : ${types.isEmpty ? '-' : types.join(', ')}');
    stdout.writeln('   observations  : ${r.hasObservations}');
    stdout.writeln('   base position : ${r.hasBasePosition}');
    stdout.writeln('   ephemeris     : ${r.hasEphemeris}');
    if (r.outcome == NtripProbeOutcome.unauthorized ||
        r.outcome == NtripProbeOutcome.unreachable) {
      stdout.writeln('   ${r.describe(mp)}');
      break;
    }
  }
}
