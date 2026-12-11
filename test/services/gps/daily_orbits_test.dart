import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/daily_orbits.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _rnx = '     3.04           N: GNSS NAV DATA    M: Mixed            '
    'RINEX VERSION / TYPE\n';

void main() {
  late Directory cache;
  late List<String> asked;
  late http.Response Function(Uri) reply;
  late DateTime now;
  late DailyOrbits orbits;

  http.Response ok(Uri _) =>
      http.Response.bytes(gzip.encode(utf8.encode(_rnx)), 200);

  setUp(() {
    cache = Directory.systemTemp.createTempSync('orbits');
    asked = [];
    reply = ok;
    now = DateTime.now().toUtc();
    now = DateTime.utc(now.year, now.month, now.day, 12);
    orbits = DailyOrbits(
      client: () => MockClient((r) async {
        asked.add(r.url.pathSegments.last);
        return reply(r.url);
      }),
      cacheDir: () async => cache,
      now: () => now,
    );
  });
  tearDown(() => cache.deleteSync(recursive: true));

  test('alamat berkas: tahun dan nomor hari UTC', () {
    expect(
        DailyOrbits.urlFor(DateTime.utc(2026, 12, 11, 4), 'S').toString(),
        'https://igs.bkg.bund.de/root_ftp/IGS/BRDC/2026/345/'
        'BRDC00WRD_S_20263450000_01D_MN.rnx.gz');
    expect(DailyOrbits.dayId(DateTime.utc(2028, 12, 31)), '2028366');
  });

  test('diunduh sekali, dibuka, lalu dipakai dari cache', () async {
    final files = await orbits.files();
    expect(File(files.single).readAsStringSync(), _rnx);
    File(files.single).setLastModifiedSync(now);
    expect(await orbits.files(), files);
    expect(asked, hasLength(1));
    File(files.single)
        .setLastModifiedSync(now.subtract(const Duration(hours: 2)));
    await orbits.files();
    expect(asked, hasLength(2), reason: 'berkas hari ini bertambah isinya');
  });

  test('awal hari UTC: berkas kemarin ikut; yang lebih lama dihapus', () async {
    now = DateTime.utc(now.year, now.month, now.day, 1);
    final old = File('${cache.path}/orbits/2020001.rnx')
      ..createSync(recursive: true);
    final files = await orbits.files();
    expect(files, hasLength(2));
    expect(files.first,
        contains(DailyOrbits.dayId(now.subtract(const Duration(days: 1)))));
    expect(old.existsSync(), isFalse);
  });

  test('berkas S belum ada → R; isi bukan RINEX ditolak', () async {
    reply = (u) => u.path.contains('_S_') ? http.Response('', 404) : ok(u);
    expect(await orbits.files(), hasLength(1));
    expect(asked.map((a) => a[10]), ['S', 'R']);
    cache.listSync(recursive: true).whereType<File>().forEach((f) => f.deleteSync());
    reply = (_) => http.Response('<html>login</html>', 200);
    expect(await orbits.files(), isEmpty);
    expect(cache.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('rekaman lama: berkas pada hari itu, cache hari ini dipertahankan', () async {
    final today = (await orbits.files()).single;
    final files = await orbits.files(at: DateTime.utc(2026, 3, 1, 9));
    expect(files.single, endsWith('2026060.rnx'));
    expect(File(today).existsSync(), isTrue);
  });

  test('tanpa internet: cache lama tetap dipakai', () async {
    final f = (await orbits.files()).single;
    File(f).setLastModifiedSync(now.subtract(const Duration(hours: 4)));
    reply = (_) => throw const SocketException('offline');
    expect(await orbits.files(), [f]);
  });
}
