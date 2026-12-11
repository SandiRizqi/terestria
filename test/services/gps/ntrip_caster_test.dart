import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/ntrip_caster.dart';
import 'package:geoform_app/services/gps/ntrip_probe.dart';
import 'package:geoform_app/services/gps/ntrip_sourcetable.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemorySecrets implements SecretStore {
  final Map<String, String> map = {};
  @override
  Future<void> delete(String name) async => map.remove(name);
  @override
  Future<String?> read(String name) async => map[name];
  @override
  Future<void> write(String name, String value) async => map[name] = value;
  @override
  Future<void> deleteAll(String prefix, {String? except}) async =>
      map.removeWhere((k, _) => k.startsWith(prefix) && k != except);
}

const table = 'SOURCETABLE 200 OK\r\n'
    'STR;CJKT;Jakarta;RTCM 3.2;1077(1);2;GPS;InaCORS;IDN;-6.20;106.85;0;0;T;none;B;N;5000;\r\n'
    'ENDSOURCETABLE\r\n';

/// Keystore yang menolak menulis.
class _ReadOnlySecrets extends MemorySecrets {
  _ReadOnlySecrets(this.inner);
  final MemorySecrets inner;
  @override
  Map<String, String> get map => inner.map;
  @override
  Future<void> write(String name, String value) async =>
      throw StateError('keystore');
}

/// Caster palsu lokal: catat request, balas [reply].
Future<(ServerSocket, Future<String>)> fakeCaster(String reply) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final request = server.first.then((s) async {
    final req = StringBuffer();
    await for (final chunk in s) {
      req.write(latin1.decode(chunk));
      if (req.toString().endsWith('\r\n\r\n')) break;
    }
    s.write(reply);
    await s.flush();
    await s.close();
    return req.toString();
  });
  return (server, request);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('profil default = InaCORS, mountpoint otomatis', () async {
    final p = await NtripCasterStore(secrets: MemorySecrets()).loadProfile();
    expect(p.host, 'nrtk.big.go.id');
    expect(p.port, 2001);
    expect(p.autoMountpoint, isTrue);
  });

  test('password di SecretStore, bukan di SharedPreferences', () async {
    final secrets = MemorySecrets();
    final store = NtripCasterStore(secrets: secrets);
    const p = NtripCasterProfile(user: 'surveyor1', lockedMountpoint: 'CJKT');
    await store.saveProfile(p, password: 'rahasia!');

    final prefs = await SharedPreferences.getInstance();
    final all = prefs.getKeys().map((k) => '${prefs.get(k)}').join();
    expect(all, isNot(contains('rahasia')));
    expect(await store.password(p), 'rahasia!');

    final loaded = await store.loadProfile();
    expect(loaded.user, 'surveyor1');
    expect(loaded.lockedMountpoint, 'CJKT');

    await store.saveProfile(loaded); // null = tidak diubah
    expect(await store.password(loaded), 'rahasia!');
    await store.saveProfile(loaded, password: '');
    expect(await store.password(loaded), isNull);
  });

  test('signOut: user, kunci mountpoint, dan semua password hilang; caster tetap',
      () async {
    final secrets = MemorySecrets()..map['lain'] = 'bukan caster';
    final store = NtripCasterStore(secrets: secrets);
    // Password user sebelumnya yang tertinggal saat ganti user.
    await store.saveProfile(
        const NtripCasterProfile(user: 'lama'), password: 'a');
    await store.saveProfile(
        const NtripCasterProfile(
            host: 'caster.test', port: 2101, user: 'u', lockedMountpoint: 'X'),
        password: 'b');
    await store.signOut();
    final p = await store.loadProfile();
    expect((p.host, p.port, p.user, p.lockedMountpoint),
        ('caster.test', 2101, '', null));
    expect(secrets.map, {'lain': 'bukan caster'});
  });

  group('signIn', () {
    final now = DateTime.utc(2026, 12, 11, 5);
    late MemorySecrets secrets;
    late NtripCasterStore store;
    const old = NtripCasterProfile(user: 'lama');
    const next = NtripCasterProfile(user: 'baru');
    setUp(() async {
      secrets = MemorySecrets();
      store = NtripCasterStore(secrets: secrets);
      await store.signIn(old, 'pw-lama', NtripProbeOutcome.ok, now: now);
    });

    test('koreksi mengalir atau akun diterima tanpa data → tersimpan', () async {
      for (final o in [NtripProbeOutcome.ok, NtripProbeOutcome.noData]) {
        expect(await store.signIn(next, 'pw-baru', o, now: now), isTrue);
        expect((await store.loadProfile()).user, 'baru');
        expect(secrets.map.values, ['pw-baru'], reason: 'password lama dihapus');
        final a = await store.account();
        expect((a.state, a.checkedAt), (NtripAccountState.verified, now));
      }
    });

    test('ditolak atau belum terbukti → akun lama utuh', () async {
      for (final o in [
        NtripProbeOutcome.unauthorized,
        NtripProbeOutcome.unreachable,
        NtripProbeOutcome.mountpointNotFound,
        NtripProbeOutcome.unexpected,
      ]) {
        expect(await store.signIn(next, 'salah', o, now: now), isFalse);
        expect((await store.loadProfile()).user, 'lama');
        expect(await store.password(old), 'pw-lama');
        expect((await store.account()).state, NtripAccountState.verified);
      }
    });

    test('penyimpanan password gagal → akun lama utuh', () async {
      final broken = NtripCasterStore(secrets: _ReadOnlySecrets(secrets));
      await expectLater(
          broken.signIn(next, 'pw-baru', NtripProbeOutcome.ok, now: now),
          throwsStateError);
      expect((await store.loadProfile()).user, 'lama');
      expect(await store.password(old), 'pw-lama');
      expect((await store.account()).state, NtripAccountState.verified);
    });

    test('tetap disimpan tanpa bukti bila diminta; yang ditolak tidak pernah',
        () async {
      expect(
          await store.signIn(next, 'x', NtripProbeOutcome.unreachable,
              evenUnverified: true, now: now),
          isTrue);
      expect((await store.account()).state, NtripAccountState.unverified);
      expect(
          await store.signIn(old, 'x', NtripProbeOutcome.unauthorized,
              evenUnverified: true, now: now),
          isFalse);
      expect((await store.loadProfile()).user, 'baru');
    });

    test('status milik akun: ganti user di luar signIn → belum terbukti',
        () async {
      await store.saveProfile(next, password: 'x');
      expect((await store.account()).state, NtripAccountState.unverified);
    });

    test('akun dari versi lama: ada, belum terbukti; sesudah keluar: none',
        () async {
      SharedPreferences.setMockInitialValues({
        'phone_rtk.caster': '{"host":"nrtk.big.go.id","port":2001,"user":"lama"}'
      });
      expect((await store.account()).state, NtripAccountState.unverified);
      await store.signOut();
      expect((await store.account()).state, NtripAccountState.none);
    });

    test('tidak ada password di status tersimpan', () async {
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().map((k) => '${prefs.get(k)}').join(),
          isNot(contains('pw-lama')));
    });
  });

  test('secretName aman dan berbeda per user/host', () {
    const a = NtripCasterProfile(user: 'a@b.c');
    const b = NtripCasterProfile(user: 'other');
    expect(a.secretName, matches(RegExp(r'^[A-Za-z0-9_.-]{1,64}$')));
    expect(a.secretName, isNot(b.secretName));
  });

  test('fetchSourcetable kirim Basic auth dan baca STR', () async {
    final (server, request) = await fakeCaster(table);
    final body = await fetchSourcetable('127.0.0.1', server.port, 'u', 'p');
    expect(body, contains('STR;CJKT'));
    final req = await request;
    expect(req, startsWith('GET / HTTP/1.0'));
    expect(req, contains('Authorization: Basic ${base64Encode(utf8.encode('u:p'))}'));
    await server.close();
  });

  test('refreshSourcetable menyimpan cache; 401 → unauthorized', () async {
    final secrets = MemorySecrets();
    final store = NtripCasterStore(secrets: secrets);
    var (server, _) = await fakeCaster(table);
    var p = NtripCasterProfile(host: '127.0.0.1', port: server.port, user: 'u');
    final t = await store.refreshSourcetable(p, now: DateTime(2026, 12, 8));
    expect(t.mountpoints.single.name, 'CJKT');
    await server.close();

    final cached = (await store.cachedSourcetable())!;
    expect(cached.isFor(p), isTrue);
    expect(cached.mountpoints.single.name, 'CJKT');
    expect(cached.isStale(DateTime(2026, 12, 20)), isTrue);

    (server, _) = await fakeCaster('HTTP/1.0 401 Unauthorized\r\n\r\n');
    p = p.copyWith(port: server.port);
    await expectLater(
        store.refreshSourcetable(p),
        throwsA(isA<NtripException>()
            .having((e) => e.code, 'code', 'unauthorized')));
    await server.close();
  });

  test('caster tak terjangkau → network', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();
    await expectLater(
        fetchSourcetable('127.0.0.1', port, '', '',
            timeout: const Duration(seconds: 2)),
        throwsA(isA<NtripException>().having((e) => e.code, 'code', 'network')));
  });

  group('resolveMountpoint', () {
    final mps = [
      const NtripMountpoint(name: 'CJKT', format: 'RTCM 3.2', lat: -6.20, lon: 106.85),
      const NtripMountpoint(name: 'CBGR', format: 'RTCM 3.2', lat: -6.60, lon: 106.80),
    ];
    test('otomatis → terdekat', () {
      final c = resolveMountpoint(const NtripCasterProfile(), mps, -6.58, 106.80)!;
      expect(c.mountpoint.name, 'CBGR');
    });
    test('kunci manual menang walau lebih jauh', () {
      final c = resolveMountpoint(
          const NtripCasterProfile(lockedMountpoint: 'CJKT'), mps, -6.58, 106.80)!;
      expect(c.mountpoint.name, 'CJKT');
      expect(c.distanceKm, greaterThan(40));
      expect(c.tooFar, isTrue);
    });
    test('kunci manual di luar sourcetable tetap dipakai', () {
      final c = resolveMountpoint(
          const NtripCasterProfile(lockedMountpoint: 'HIDDEN'), mps, -6.58, 106.80)!;
      expect(c.mountpoint.name, 'HIDDEN');
    });
  });
}
