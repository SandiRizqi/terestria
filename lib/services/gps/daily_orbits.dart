import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Orbit satelit (broadcast ephemeris) dari berkas harian BKG, pusat data IGS.
/// Berkas hari ini bertambah sepanjang hari; disimpan sementara di cache.
class DailyOrbits {
  DailyOrbits({
    http.Client Function()? client,
    Future<Directory> Function()? cacheDir,
    DateTime Function()? now,
  })  : _client = client ?? http.Client.new,
        _cacheDir = cacheDir ?? getTemporaryDirectory,
        _now = now ?? DateTime.now;

  final http.Client Function() _client;
  final Future<Directory> Function() _cacheDir;
  final DateTime Function() _now;

  static const _root = 'https://igs.bkg.bund.de/root_ftp/IGS/BRDC';

  /// Berkas hari ini dipakai ulang selama ini sebelum diunduh lagi.
  static const _maxAge = Duration(minutes: 90);

  /// `2026345` untuk 11 Des 2026 (tahun + nomor hari, UTC).
  static String dayId(DateTime day) {
    final d = day.toUtc();
    final n = DateTime.utc(d.year, d.month, d.day)
            .difference(DateTime.utc(d.year))
            .inDays +
        1;
    return '${d.year}${'$n'.padLeft(3, '0')}';
  }

  /// [source] S = dari aliran real-time, R = dari stasiun; S terbit lebih awal.
  static Uri urlFor(DateTime day, String source) {
    final id = dayId(day);
    return Uri.parse('$_root/${id.substring(0, 4)}/${id.substring(4)}/'
        'BRDC00WRD_${source}_${id}0000_01D_MN.rnx.gz');
  }

  /// Berkas RINEX nav yang berlaku sekarang (kemarin ikut pada 3 jam pertama
  /// UTC). Unduhan gagal → cache lama bila ada; kosong bila tidak ada sama
  /// sekali. [at] = untuk rekaman lama: berkas pada hari itu.
  Future<List<String>> files({DateTime? at}) async {
    final now = _now().toUtc();
    final want = at?.toUtc() ?? now;
    final dir = Directory('${(await _cacheDir()).path}/orbits');
    await dir.create(recursive: true);
    final days = [
      if (want.hour < 3) want.subtract(const Duration(days: 1)),
      want,
    ];
    final keep = {
      for (final d in [...days, now, now.subtract(const Duration(days: 1))])
        '${dayId(d)}.rnx'
    };
    await for (final f in dir.list()) {
      if (f is File && !keep.contains(f.uri.pathSegments.last)) {
        await f.delete();
      }
    }
    final out = <String>[];
    for (final day in days) {
      final f = File('${dir.path}/${dayId(day)}.rnx');
      if (!await _fresh(f, day, now)) {
        for (final source in const ['S', 'R']) {
          if (await _download(urlFor(day, source), f)) break;
        }
      }
      if (await f.exists()) out.add(f.path);
    }
    return out;
  }

  Future<bool> _fresh(File f, DateTime day, DateTime now) async {
    if (!await f.exists()) return false;
    final saved = (await f.lastModified()).toUtc();
    final complete = DateTime.utc(day.year, day.month, day.day + 1, 1);
    return saved.isAfter(complete) || now.difference(saved) < _maxAge;
  }

  Future<bool> _download(Uri url, File to) async {
    final client = _client();
    final part = File('${to.path}.part');
    try {
      final r = await client
          .send(http.Request('GET', url))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return false;
      await r.stream
          .timeout(const Duration(seconds: 30))
          .transform(gzip.decoder)
          .pipe(part.openWrite());
      final head = await part.openRead(0, 80).expand((b) => b).toList();
      if (!String.fromCharCodes(head).contains('RINEX VERSION')) return false;
      await part.rename(to.path);
      return true;
    } on Exception {
      return false; // dicoba lagi pada putaran berikutnya
    } finally {
      client.close();
      if (await part.exists()) await part.delete();
    }
  }
}
