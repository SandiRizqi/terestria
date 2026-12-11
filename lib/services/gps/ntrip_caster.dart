import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'ntrip_probe.dart' show NtripProbeOutcome;
import 'ntrip_sourcetable.dart';
import 'raw_gnss_service.dart';

/// Profil caster NTRIP untuk Phone RTK. Password TIDAK ada di sini:
/// disimpan terpisah lewat [SecretStore] (Keystore di Android).
class NtripCasterProfile {
  static const defaultHost = 'nrtk.big.go.id'; // InaCORS
  static const defaultPort = 2001;

  final String host;
  final int port;
  final String user;

  /// Mountpoint terkunci manual; null = pilih otomatis terdekat.
  final String? lockedMountpoint;

  const NtripCasterProfile({
    this.host = defaultHost,
    this.port = defaultPort,
    this.user = '',
    this.lockedMountpoint,
  });

  /// Mountpoint InaCORS bila sourcetable belum pernah bisa diambil (mis. mulai
  /// saat sinyal buruk): caster memilih stasiun terdekat dari posisi HP.
  static const inacorsNearest = NtripMountpoint(
      name: 'Nearest-rtcm3', format: 'RTCM 3', lat: 0, lon: 0, needsNmea: true);

  bool get isInacors => host.trim().toLowerCase() == defaultHost;

  bool get autoMountpoint => lockedMountpoint == null;
  bool get hasUser => user.trim().isNotEmpty;

  NtripCasterProfile copyWith({
    String? host,
    int? port,
    String? user,
    String? lockedMountpoint,
    bool clearLock = false,
  }) =>
      NtripCasterProfile(
        host: host ?? this.host,
        port: port ?? this.port,
        user: user ?? this.user,
        lockedMountpoint: clearLock ? null : (lockedMountpoint ?? this.lockedMountpoint),
      );

  Map<String, dynamic> toJson() => {
        'host': host,
        'port': port,
        'user': user,
        if (lockedMountpoint != null) 'mountpoint': lockedMountpoint,
      };

  factory NtripCasterProfile.fromJson(Map<String, dynamic> j) => NtripCasterProfile(
        host: (j['host'] as String?)?.trim().isNotEmpty == true ? j['host'] as String : defaultHost,
        port: (j['port'] as num?)?.toInt() ?? defaultPort,
        user: j['user'] as String? ?? '',
        lockedMountpoint: j['mountpoint'] as String?,
      );

  /// Kunci rahasia per host+user, agar ganti caster tidak memakai password lain.
  static const secretPrefix = 'ntrip_pw_';
  String get secretName =>
      '$secretPrefix${host.toLowerCase()}_${port}_${_fnv1a(user)}'
          .replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
}

/// Hash stabil (FNV-1a 32-bit); String.hashCode tidak dijamin stabil.
String _fnv1a(String s) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(s)) {
    h = ((h ^ b) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}

/// Rahasia kecil di perangkat.
abstract class SecretStore {
  Future<void> write(String name, String value);
  Future<String?> read(String name);
  Future<void> delete(String name);

  /// Hapus semua yang namanya berawalan [prefix], kecuali [except].
  Future<void> deleteAll(String prefix, {String? except});
}

/// Android Keystore lewat channel raw_gnss (SecureStore.kt).
class KeystoreSecretStore implements SecretStore {
  final RawGnssService service;
  KeystoreSecretStore([RawGnssService? s]) : service = s ?? RawGnssService.instance;

  @override
  Future<void> write(String name, String value) =>
      service.invokeMap('secureWrite', {'name': name, 'value': value});

  @override
  Future<String?> read(String name) async =>
      (await service.invokeMap('secureRead', {'name': name}))?['value'] as String?;

  @override
  Future<void> delete(String name) => service.invokeMap('secureDelete', {'name': name});

  @override
  Future<void> deleteAll(String prefix, {String? except}) async {
    if (!service.isSupportedPlatform) return;
    await service.invokeMap(
        'secureDeleteAll', {'name': prefix, 'except': except});
  }
}

/// Mountpoint yang dipakai: kunci manual bila ada, selain itu otomatis
/// (asumsi 13). Kunci manual yang tak ada di sourcetable tetap dipakai
/// (caster bisa menyembunyikan mountpoint), tanpa jarak.
MountpointChoice? resolveMountpoint(
  NtripCasterProfile profile,
  List<NtripMountpoint> table,
  double lat,
  double lon, {
  String? current,
  bool capturing = false,
}) {
  final locked = profile.lockedMountpoint;
  if (locked != null) {
    final m = table.where((m) => m.name == locked).firstOrNull;
    if (m == null) {
      return MountpointChoice(
          NtripMountpoint(name: locked, lat: lat, lon: lon), 0, false, false);
    }
    return MountpointChoice.at(m, lat, lon);
  }
  return chooseMountpoint(table, lat, lon, current: current, capturing: capturing);
}

class CachedSourcetable {
  final String host;
  final int port;
  final DateTime fetchedAt;
  final List<NtripMountpoint> mountpoints;
  const CachedSourcetable(this.host, this.port, this.fetchedAt, this.mountpoints);

  bool isFor(NtripCasterProfile p) => p.host == host && p.port == port;
  bool isStale(DateTime now) => now.difference(fetchedAt) > NtripCasterStore.cacheMaxAge;
}

enum NtripAccountState {
  none,

  /// Caster menerima user dan password.
  verified,

  /// Tersimpan, tetapi belum pernah dibuktikan (tanpa internet, versi lama).
  unverified,

  /// Jawaban terakhir caster: ditolak.
  rejected,
}

class NtripAccount {
  final NtripAccountState state;
  final DateTime? checkedAt;
  const NtripAccount(this.state, [this.checkedAt]);
}

class NtripException implements Exception {
  /// unauthorized | network | timeout | empty
  final String code;
  final String message;
  const NtripException(this.code, this.message);
  @override
  String toString() => message;
}

/// Simpan/muat profil caster, password, dan cache sourcetable.
class NtripCasterStore {
  static const _profileKey = 'phone_rtk.caster';
  static const _accountKey = 'phone_rtk.account';
  static const _tableKey = 'phone_rtk.sourcetable';
  static const cacheMaxAge = Duration(days: 7);

  final SecretStore secrets;
  NtripCasterStore({SecretStore? secrets}) : secrets = secrets ?? KeystoreSecretStore();

  Future<NtripCasterProfile> loadProfile() async {
    final raw = (await SharedPreferences.getInstance()).getString(_profileKey);
    if (raw == null) return const NtripCasterProfile();
    try {
      return NtripCasterProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const NtripCasterProfile();
    }
  }

  /// Simpan profil. [password] null = tidak diubah; '' = hapus.
  Future<void> saveProfile(NtripCasterProfile p, {String? password}) async {
    await (await SharedPreferences.getInstance())
        .setString(_profileKey, jsonEncode(p.toJson()));
    if (password == null) return;
    if (password.isEmpty) {
      await secrets.delete(p.secretName);
    } else {
      await secrets.write(p.secretName, password);
    }
  }

  /// Keluar dari akun: user, mountpoint terkunci, dan semua password caster di
  /// HP ini (juga milik user sebelumnya) dihapus. Host dan port tetap.
  Future<void> signOut() async {
    final p = await loadProfile();
    await saveProfile(NtripCasterProfile(host: p.host, port: p.port));
    await (await SharedPreferences.getInstance()).remove(_accountKey);
    await secrets.deleteAll(NtripCasterProfile.secretPrefix);
  }

  /// Simpan akun [p] sesuai hasil uji koreksi. Akun yang ditolak tidak pernah
  /// disimpan; yang belum terbukti hanya bila [evenUnverified]. False = akun
  /// tersimpan sebelumnya tidak berubah.
  Future<bool> signIn(
      NtripCasterProfile p, String password, NtripProbeOutcome outcome,
      {bool evenUnverified = false, DateTime? now}) async {
    final accepted = switch (outcome) {
      NtripProbeOutcome.ok || NtripProbeOutcome.noData => true,
      NtripProbeOutcome.unauthorized => false,
      _ => null,
    };
    if (accepted == false || (accepted == null && !evenUnverified)) return false;
    // Keystore bisa gagal: password baru ditulis dulu, yang lama dihapus
    // paling akhir, jadi akun lama tetap bisa dipakai.
    await secrets.write(p.secretName, password);
    await saveProfile(p);
    await secrets.deleteAll(NtripCasterProfile.secretPrefix,
        except: p.secretName);
    await markAccount(
        p,
        accepted == true
            ? NtripAccountState.verified
            : NtripAccountState.unverified,
        now: now);
    return true;
  }

  /// Catat jawaban caster untuk akun [p]; tanpa rahasia.
  Future<void> markAccount(NtripCasterProfile p, NtripAccountState state,
          {DateTime? now}) async =>
      (await SharedPreferences.getInstance()).setString(
          _accountKey,
          jsonEncode({
            'account': p.secretName,
            'state': state.name,
            'checkedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
          }));

  /// Status akun tersimpan. Status milik akun lain diabaikan.
  Future<NtripAccount> account() async {
    final p = await loadProfile();
    if (!p.hasUser) return const NtripAccount(NtripAccountState.none);
    final raw = (await SharedPreferences.getInstance()).getString(_accountKey);
    try {
      final j = jsonDecode(raw ?? '{}') as Map<String, dynamic>;
      if (j['account'] == p.secretName) {
        return NtripAccount(NtripAccountState.values.byName(j['state'] as String),
            DateTime.parse(j['checkedAt'] as String));
      }
    } catch (_) {}
    return const NtripAccount(NtripAccountState.unverified);
  }

  Future<String?> password(NtripCasterProfile p) => secrets.read(p.secretName);

  Future<CachedSourcetable?> cachedSourcetable() async {
    final raw = (await SharedPreferences.getInstance()).getString(_tableKey);
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return CachedSourcetable(
        j['host'] as String,
        (j['port'] as num).toInt(),
        DateTime.parse(j['fetchedAt'] as String),
        [
          for (final l in (j['lines'] as List).cast<String>())
            if (NtripMountpoint.parseStr(l) case final m?) m,
        ],
      );
    } catch (_) {
      return null;
    }
  }

  /// Ambil sourcetable dari caster dan simpan ke cache. [typedPassword]:
  /// password akun yang belum disimpan (sebagian caster meminta login).
  Future<CachedSourcetable> refreshSourcetable(
    NtripCasterProfile p, {
    Duration timeout = const Duration(seconds: 15),
    DateTime? now,
    String? typedPassword,
  }) async {
    final pw = typedPassword ?? await password(p) ?? '';
    final body = await fetchSourcetable(p.host, p.port, p.user, pw, timeout: timeout);
    final parsed = parseSourcetable(body);
    if (parsed.unauthorized) {
      throw const NtripException('unauthorized', 'Caster rejected the user name or password.');
    }
    if (parsed.mountpoints.isEmpty) {
      throw const NtripException('empty', 'The caster returned no mountpoints.');
    }
    final at = now ?? DateTime.now();
    final lines = body
        .split(RegExp(r'\r?\n'))
        .where((l) => NtripMountpoint.parseStr(l) != null)
        .toList();
    await (await SharedPreferences.getInstance()).setString(
        _tableKey,
        jsonEncode({
          'host': p.host,
          'port': p.port,
          'fetchedAt': at.toIso8601String(),
          'lines': lines,
        }));
    return CachedSourcetable(p.host, p.port, at, parsed.mountpoints);
  }
}

/// NTRIP v1: `GET / HTTP/1.0` + Basic auth, baca sampai ENDSOURCETABLE
/// atau koneksi ditutup. Password tidak pernah dicatat.
Future<String> fetchSourcetable(
  String host,
  int port,
  String user,
  String password, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  Socket socket;
  try {
    socket = await Socket.connect(host, port, timeout: timeout);
  } on SocketException {
    throw NtripException('network', 'Could not reach $host:$port.');
  }
  final buf = StringBuffer();
  final done = Completer<void>();
  final sub = socket.cast<List<int>>().transform(const Latin1Decoder()).listen(
    (chunk) {
      buf.write(chunk);
      if (buf.toString().contains('ENDSOURCETABLE') && !done.isCompleted) done.complete();
    },
    onError: (_) {
      if (!done.isCompleted) done.complete();
    },
    onDone: () {
      if (!done.isCompleted) done.complete();
    },
    cancelOnError: true,
  );
  final auth = user.isEmpty ? '' : 'Authorization: Basic ${base64Encode(utf8.encode('$user:$password'))}\r\n';
  socket.write('GET / HTTP/1.0\r\n'
      'User-Agent: NTRIP Terestria/1.0\r\n'
      'Ntrip-Version: Ntrip/1.0\r\n'
      '$auth'
      '\r\n');
  try {
    await done.future.timeout(timeout);
  } on TimeoutException {
    if (buf.isEmpty) {
      throw NtripException('timeout', 'No answer from $host:$port.');
    }
  } finally {
    await sub.cancel();
    socket.destroy();
  }
  return buf.toString();
}
