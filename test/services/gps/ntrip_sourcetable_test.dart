import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/ntrip_sourcetable.dart';

const table = '''SOURCETABLE 200 OK\r
Server: NTRIP Caster\r
Content-Type: text/plain\r
\r
CAS;nrtk.big.go.id;2001;InaCORS;BIG;0;IDN;-6.5;106.8;;\r
NET;InaCORS;BIG;B;N;;;;\r
STR;CJKT;Jakarta;RTCM 3.2;1077(1),1087(1),1097(1),1127(1),1005(10);2;GPS+GLO+GAL+BDS;InaCORS;IDN;-6.20;106.85;0;0;Trimble;none;B;N;5000;\r
STR;CBGR;Bogor;RTCM 3.2;1077(1);2;GPS;InaCORS;IDN;-6.60;106.80;0;0;Trimble;none;B;N;5000;\r
STR;VRS_JAWA;Network RTK Jawa;RTCM 3.2;1077(1);2;GPS+GAL;InaCORS;IDN;-7.00;110.00;1;1;Trimble;none;B;N;5000;\r
STR;CMAJ;Majalengka CMR;CMR+;;2;GPS;InaCORS;IDN;-6.83;108.22;0;0;Trimble;none;B;N;5000;\r
STR;CPKU;Pekanbaru;RTCM 3.2;1077(1);2;GPS;InaCORS;IDN;0.51;101.45;0;0;Trimble;none;B;N;5000;\r
ENDSOURCETABLE\r
''';

void main() {
  group('parseSourcetable', () {
    test('membaca STR, mengabaikan CAS/NET', () {
      final r = parseSourcetable(table);
      expect(r.ok, isTrue);
      expect(r.mountpoints.map((m) => m.name),
          ['CJKT', 'CBGR', 'VRS_JAWA', 'CMAJ', 'CPKU']);
      final cjkt = r.mountpoints.first;
      expect(cjkt.lat, -6.20);
      expect(cjkt.isRtcm3, isTrue);
      expect(cjkt.isNetwork, isFalse);
      expect(r.mountpoints[2].isNetwork, isTrue);
      expect(r.mountpoints[2].needsNmea, isTrue);
      expect(r.mountpoints[3].isRtcm3, isFalse);
    });

    test('401 dikenali; baris rusak dilewati', () {
      final r = parseSourcetable(
          'HTTP/1.1 401 Unauthorized\r\n\r\nSTR;X;;RTCM 3;;;;;;abc;def;0;0\r\n');
      expect(r.unauthorized, isTrue);
      expect(r.mountpoints, isEmpty);
    });

    test('bujur 0–360 dinormalkan', () {
      final m = NtripMountpoint.parseStr(
          'STR;A;;RTCM 3.2;;2;GPS;N;IDN;-6.0;250.0;0;0;x;none;B;N;0;')!;
      expect(m.lon, -110.0);
    });
  });

  group('chooseMountpoint', () {
    final all = parseSourcetable(table).mountpoints;

    test('jaringan yang mencakup lokasi diutamakan', () {
      // Semarang (~45 km dari titik acuan VRS_JAWA)
      final c = chooseMountpoint(all, -6.99, 110.42)!;
      expect(c.mountpoint.name, 'VRS_JAWA');
      expect(c.isNetwork, isTrue);
      expect(c.tooFar, isFalse);
    });

    test('di luar jaringan → stasiun tunggal RTCM3 terdekat (bukan CMR)', () {
      final c = chooseMountpoint(all, -6.25, 106.83)!; // dekat CJKT
      expect(c.mountpoint.name, 'CJKT');
      expect(c.distanceKm, lessThan(10));
      expect(c.tooFar, isFalse);
    });

    test('stasiun > 20 km diberi peringatan', () {
      final c = chooseMountpoint(all, 0.0, 101.0)!; // Riau, ~75 km dari CPKU
      expect(c.mountpoint.name, 'CPKU');
      expect(c.tooFar, isTrue);
    });

    test('tidak pindah bila selisih < 5 km atau < 20 %', () {
      // Di tengah CJKT–CBGR (≈44 km): sedikit lebih dekat ke CBGR.
      final c = chooseMountpoint(all, -6.41, 106.825, current: 'CJKT')!;
      expect(c.mountpoint.name, 'CJKT');
    });

    test('pindah bila jauh lebih dekat', () {
      final c = chooseMountpoint(all, -6.58, 106.80, current: 'CJKT')!;
      expect(c.mountpoint.name, 'CBGR');
    });

    test('tidak pernah pindah saat capture titik', () {
      final c = chooseMountpoint(all, -6.58, 106.80,
          current: 'CJKT', capturing: true)!;
      expect(c.mountpoint.name, 'CJKT');
    });

    test('tanpa mountpoint RTCM3 → null', () {
      expect(chooseMountpoint(all.where((m) => !m.isRtcm3).toList(), 0, 0),
          isNull);
    });
  });

  group('sourcetable InaCORS (Desember 2026)', () {
    // Koordinatnya titik sembarang; semua mountpoint minta GGA.
    final ina = parseSourcetable('''SOURCETABLE 200 OK\r
Server: GNSS Spider 7.10.1.168/1.0\r
\r
STR;max-rtcm3;max-rtcm3;RTCM 3;;2;GPS+GLO;;;-6.49;106.85;1;1;Leica GNSS Spider;none;B;Y;9600;\r
STR;Nearest-rtcm3;Nearest-rtcm3;RTCM 3;;2;GPS+GLO+GAL+BDS+QZSS;;;-2.53;112.94;1;0;Leica GNSS Spider;none;B;Y;9600;\r
STR;imax-rtcm3;imax-rtcm3;RTCM 3;;2;GPS+GLO+GAL+BDS+QZSS;;;-2.92;132.30;1;1;Leica GNSS Spider;none;B;Y;9600;\r
STR;vrs-rtcm3;vrs-rtcm3;RTCM 3;;2;GPS+GLO+GAL+BDS+QZSS;;;-6.00;106.00;1;1;Leica GNSS Spider;none;B;Y;9600;\r
ENDSOURCETABLE\r
''').mountpoints;

    test('otomatis = Nearest di mana pun, tanpa jarak palsu', () {
      for (final (lat, lon) in [(-0.5, 117.15), (-6.49, 106.85), (-2.9, 132.3)]) {
        final c = chooseMountpoint(ina, lat, lon)!;
        expect(c.mountpoint.name, 'Nearest-rtcm3');
        expect(c.hasDistance, isFalse);
        expect(c.tooFar, isFalse);
      }
    });

    test('stasiun biasa ber-nmea=1 bukan "nearest": dipilih yang terdekat', () {
      final t = parseSourcetable('''SOURCETABLE 200 OK\r
STR;JAUH;Jauh;RTCM 3.2;;2;GPS;;;-6.20;106.80;1;0;x\r
STR;DEKAT;Dekat;RTCM 3.2;;2;GPS;;;-0.70;117.40;1;0;x\r
ENDSOURCETABLE\r
''').mountpoints;
      final c = chooseMountpoint(t, -0.5, 117.15)!;
      expect(c.mountpoint.name, 'DEKAT');
      expect(c.hasDistance, isTrue);
      expect(c.tooFar, isTrue); // ±36 km
    });

    test('MAX (MAC) dikenali, iMAX tidak', () {
      expect([for (final m in ina) if (m.isMac) m.name], ['max-rtcm3']);
    });

    test('ephemeris: tidak dirinci → null', () {
      expect(ina.map((m) => m.hasEphemeris).toSet(), {null});
      expect(
          NtripMountpoint.parseStr(
                  'STR;A;A;RTCM 3.2;1005(10),1077(1),1019(30);2;GPS;N;IDN;0;0;0;0;x')!
              .hasEphemeris,
          isTrue);
      expect(parseSourcetable(table).mountpoints.first.hasEphemeris, isFalse);
    });
  });

  test('distanceKm', () {
    expect(distanceKm(0, 0, 0, 1), closeTo(111.19, 0.1));
  });
}
