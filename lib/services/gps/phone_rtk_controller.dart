import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../models/geo_data_model.dart';
import '../../utils/app_logger.dart';
import '../location_service_v2.dart' show FixQuality, meetsFixRequirement;
import 'ntrip_caster.dart';
import 'ntrip_sourcetable.dart';
import 'raw_gnss_service.dart';
import 'rtk_solution.dart';

/// Desimal koordinat untuk titik RTK (8 = ±1 mm).
const int rtkCoordinateDecimals = 8;

double _round(double v, int d) {
  final f = math.pow(10, d).toDouble();
  return (v * f).round() / f;
}

/// Solusi RTKLIB → GeoPoint app. Titik di bawah syarat kualitas tetap
/// dikirim (marker bergerak) tetapi `recordable: false`, sama seperti Emlid.
GeoPoint geoPointFromRtk(RtkSolution s, FixQuality required) {
  final q = s.qualityLabel;
  return GeoPoint(
    latitude: _round(s.lat, rtkCoordinateDecimals),
    longitude: _round(s.lon, rtkCoordinateDecimals),
    altitude: s.h,
    accuracy: s.horizontalAccuracy > 0 ? s.horizontalAccuracy : null,
    timestamp: s.time,
    fixQuality: q,
    satelliteCount: s.ns,
    recordable: meetsFixRequirement(required, q),
  );
}

const _qualityRank = {'fix': 4, 'float': 3, 'dgps': 2, 'autonomous': 1};

/// Rata-rata titik capture (hanya yang memenuhi syarat). Akurasi = RMS
/// akurasi titik digabung sebaran posisi (tidak dibagi √n: galat antar
/// epoch berkorelasi). Kualitas = yang terburuk di jendela.
GeoPoint? averageRtkPoints(List<GeoPoint> points) {
  final pts = points.where((p) => p.recordable).toList();
  if (pts.isEmpty) return null;
  final n = pts.length;
  final lat = pts.map((p) => p.latitude).reduce((a, b) => a + b) / n;
  final lon = pts.map((p) => p.longitude).reduce((a, b) => a + b) / n;
  final alts = pts.map((p) => p.altitude).whereType<double>().toList();
  final alt = alts.isEmpty ? null : alts.reduce((a, b) => a + b) / alts.length;

  // Sebaran horizontal (m) di sekitar rata-rata.
  const mPerDegLat = 111320.0;
  final mPerDegLon = mPerDegLat * math.cos(lat * math.pi / 180);
  var spread2 = 0.0;
  for (final p in pts) {
    final dy = (p.latitude - lat) * mPerDegLat;
    final dx = (p.longitude - lon) * mPerDegLon;
    spread2 += dx * dx + dy * dy;
  }
  spread2 /= n;
  final accs = pts.map((p) => p.accuracy).whereType<double>().toList();
  final acc2 = accs.isEmpty
      ? 0.0
      : accs.map((a) => a * a).reduce((a, b) => a + b) / accs.length;

  String? worst;
  for (final p in pts) {
    final r = _qualityRank[p.fixQuality] ?? 0;
    if (worst == null || r < (_qualityRank[worst] ?? 0)) worst = p.fixQuality;
  }
  return GeoPoint(
    latitude: _round(lat, rtkCoordinateDecimals),
    longitude: _round(lon, rtkCoordinateDecimals),
    altitude: alt,
    accuracy: math.sqrt(acc2 + spread2),
    timestamp: pts.last.timestamp,
    fixQuality: worst,
    satelliteCount: pts.map((p) => p.satelliteCount ?? 0).reduce(math.min),
  );
}

/// Penjelasan masalah koreksi untuk user; null = koreksi berjalan normal.
/// RTKLIB: waiting = menunggu sambung/jawaban, connecting = tersambung tetapi
/// belum ada data, pesan `timeout` = 30 dtk tanpa data.
String? correctionProblem(RtkSolution s, {String? mountpoint}) {
  final n = s.ntrip;
  final mp = mountpoint ?? 'the mountpoint';
  if (n.state == 'off') return null;
  if (n.state == 'streaming') {
    if (n.bytes > 5000 && !s.hasRtcmEphemeris && !s.hasPosition) {
      return '$mp sends no satellite orbit data (ephemeris) — choose another '
          'mountpoint';
    }
    return null;
  }
  if (n.rejected) {
    return 'The caster rejected the user name or password — check your NTRIP '
        'account';
  }
  if (n.mountpointMissing) return 'Mountpoint $mp does not exist on this caster';
  if (n.message.startsWith('timeout')) {
    return '$mp sends no corrections here — trying again';
  }
  return 'Connecting to $mp — waiting for corrections';
}

enum PhoneRtkState { off, starting, running, error }

class PhoneRtkStatus {
  final PhoneRtkState state;
  final String? message;
  final MountpointChoice? mountpoint;

  /// Mesin jalan tanpa koreksi: solusi single (autonomous) saja.
  final bool noCorrections;
  final RtkSolution? last;
  const PhoneRtkStatus({
    this.state = PhoneRtkState.off,
    this.message,
    this.mountpoint,
    this.noCorrections = false,
    this.last,
  });

  PhoneRtkStatus copyWith({
    PhoneRtkState? state,
    String? message,
    MountpointChoice? mountpoint,
    bool? noCorrections,
    RtkSolution? last,
  }) =>
      PhoneRtkStatus(
        state: state ?? this.state,
        message: message ?? this.message,
        mountpoint: mountpoint ?? this.mountpoint,
        noCorrections: noCorrections ?? this.noCorrections,
        last: last ?? this.last,
      );
}

/// Menjalankan Phone RTK: pilih mountpoint, start mesin native, ubah solusi
/// jadi GeoPoint, dan periksa ulang mountpoint terdekat secara berkala.
class PhoneRtkController {
  PhoneRtkController({
    RawGnssService? service,
    NtripCasterStore? casters,
    this.staleAfter = const Duration(seconds: 5),
    this.recheckEvery = const Duration(minutes: 5),
    this.retryEvery = const Duration(seconds: 20),
  })  : _service = service ?? RawGnssService.instance,
        _casters = casters ?? NtripCasterStore();

  static final PhoneRtkController instance = PhoneRtkController();

  final RawGnssService _service;
  final NtripCasterStore _casters;
  final Duration staleAfter;
  final Duration recheckEvery;

  /// Jeda coba lagi bila akun ada tetapi mountpoint belum bisa dipilih.
  final Duration retryEvery;

  final status = ValueNotifier<PhoneRtkStatus>(const PhoneRtkStatus());
  final _points = StreamController<GeoPoint>.broadcast();

  /// Semua solusi berposisi (termasuk di bawah syarat: recordable=false).
  Stream<GeoPoint> get points => _points.stream;

  FixQuality required = FixQuality.any;

  /// Sedang capture titik (rata-rata): mountpoint tidak boleh diganti.
  bool capturing = false;

  StreamSubscription<RtkSolution>? _sub;
  Timer? _recheck;
  Timer? _retry;
  GeoPoint? _seed;
  GeoPoint? _lastPoint;
  DateTime? _lastAt;
  NtripCasterProfile? _profile;
  List<NtripMountpoint> _table = const [];

  bool get isRunning =>
      status.value.state == PhoneRtkState.running ||
      status.value.state == PhoneRtkState.starting;

  bool get isStreaming =>
      _lastAt != null && DateTime.now().difference(_lastAt!) < staleAfter;

  /// Titik terakhir yang memenuhi syarat kualitas.
  GeoPoint? get lastRecordablePoint =>
      _lastPoint != null && _lastPoint!.recordable && isStreaming ? _lastPoint : null;

  /// [seed] = posisi kasar (GPS HP) untuk memilih mountpoint terdekat.
  Future<void> start({required FixQuality requiredQuality, GeoPoint? seed}) async {
    required = requiredQuality;
    if (isRunning) return;
    _seed = seed;
    status.value = const PhoneRtkStatus(state: PhoneRtkState.starting);
    try {
      final profile = _profile = await _casters.loadProfile();
      final pw = profile.hasUser ? await _casters.password(profile) : null;
      MountpointChoice? choice;
      if (profile.hasUser && pw != null && pw.isNotEmpty) {
        choice = await _pickMountpoint(profile, seed);
      }
      _sub = _service.solutions().listen(_onSolution, onError: (Object e) {
        logWarn('Phone RTK stream error: $e', tag: 'RTK');
      });
      await _startEngine(profile, pw ?? '', choice);
      _recheck = Timer.periodic(recheckEvery, (_) => _maybeSwitchMountpoint());
      if (choice == null && pw != null && pw.isNotEmpty) {
        _retry = Timer.periodic(retryEvery, (_) => _retryCorrections(profile, pw));
      }
    } catch (e) {
      await _sub?.cancel();
      _sub = null;
      status.value = PhoneRtkStatus(
          state: PhoneRtkState.error,
          message: switch (e) {
            RawGnssException(:final message) => message,
            NtripException(:final message) => message,
            _ => 'Could not start Phone RTK: $e',
          });
      rethrow;
    }
  }

  Future<void> _startEngine(
      NtripCasterProfile p, String pw, MountpointChoice? choice) async {
    final withCaster = choice != null;
    final at = _lastPoint ?? _seed;
    await _service.startRtk(
      host: withCaster ? p.host : '',
      port: p.port,
      mountpoint: choice?.mountpoint.name ?? '',
      user: withCaster ? p.user : '',
      password: withCaster ? pw : '',
      lat: at?.latitude,
      lon: at?.longitude,
    );
    status.value = status.value.copyWith(
      state: PhoneRtkState.running,
      mountpoint: choice,
      noCorrections: !withCaster,
    );
    logInfo(
        withCaster
            ? 'Phone RTK started on ${choice.mountpoint.name} '
                '(${choice.hasDistance ? '${choice.distanceKm.toStringAsFixed(1)} km' : 'station chosen by the caster'})'
            : 'Phone RTK started without corrections',
        tag: 'RTK');
  }

  Future<MountpointChoice?> _pickMountpoint(
      NtripCasterProfile p, GeoPoint? seed, {String? current}) async {
    if (p.lockedMountpoint != null && seed == null) {
      return MountpointChoice(
          NtripMountpoint(name: p.lockedMountpoint!, lat: 0, lon: 0), 0, false, false);
    }
    final cached = await _casters.cachedSourcetable();
    _table = cached != null && cached.isFor(p) ? cached.mountpoints : const [];
    if (_table.isEmpty || cached!.isStale(DateTime.now())) {
      try {
        _table = (await _casters.refreshSourcetable(p)).mountpoints;
      } on NtripException catch (e) {
        if (e.code == 'unauthorized') rethrow;
        // Sinyal buruk: cache lama (bila ada) tetap dipakai.
        logWarn('Sourcetable refresh failed: ${e.code} - ${e.message}', tag: 'RTK');
      }
    }
    if (_table.isEmpty && p.isInacors) {
      _table = const [NtripCasterProfile.inacorsNearest];
    }
    if (seed == null) {
      // Tanpa posisi hanya mountpoint "nearest" yang bisa dipilih; GGA menyusul
      // begitu GPS HP mendapat posisi.
      final m = _table.where((m) => m.isRtcm3 && m.isNearest).firstOrNull;
      return m == null ? null : MountpointChoice(m, 0, false, false);
    }
    return resolveMountpoint(p, _table, seed.latitude, seed.longitude,
        current: current, capturing: capturing);
  }

  Future<void> _retryCorrections(NtripCasterProfile p, String pw) async {
    try {
      final choice = await _pickMountpoint(p, _lastPoint ?? _seed);
      if (choice == null || _retry == null) return;
      _retry?.cancel();
      _retry = null;
      await _service.stopRtk();
      await _startEngine(p, pw, choice);
    } catch (e) {
      logWarn('Phone RTK still without corrections: $e', tag: 'RTK');
    }
  }

  Future<void> _maybeSwitchMountpoint() async {
    final p = _profile;
    final cur = status.value.mountpoint;
    final here = _lastPoint;
    if (p == null || cur == null || here == null || !p.autoMountpoint || capturing) {
      return;
    }
    final next = chooseMountpoint(_table, here.latitude, here.longitude,
        current: cur.mountpoint.name, capturing: capturing);
    if (next == null || next.mountpoint.name == cur.mountpoint.name) return;
    logInfo('Phone RTK switching mountpoint ${cur.mountpoint.name} → '
        '${next.mountpoint.name}', tag: 'RTK');
    final pw = await _casters.password(p) ?? '';
    await _service.stopRtk();
    await _startEngine(p, pw, next);
  }

  void _onSolution(RtkSolution s) {
    status.value = status.value.copyWith(last: s);
    if (!s.hasPosition) return;
    final p = geoPointFromRtk(s, required);
    _lastPoint = p;
    _lastAt = DateTime.now();
    _points.add(p);
  }

  /// Kumpulkan titik selama [window] lalu rata-ratakan (hanya yang lolos
  /// syarat). Mountpoint dikunci selama capture.
  Future<GeoPoint?> captureAveraged(
      {Duration window = const Duration(seconds: 10)}) async {
    final got = <GeoPoint>[];
    capturing = true;
    final sub = points.listen(got.add);
    try {
      await Future<void>.delayed(window);
    } finally {
      await sub.cancel();
      capturing = false;
    }
    return averageRtkPoints(got);
  }

  Future<void> stop() async {
    _recheck?.cancel();
    _recheck = null;
    _retry?.cancel();
    _retry = null;
    await _sub?.cancel();
    _sub = null;
    _lastAt = null;
    _lastPoint = null;
    try {
      await _service.stopRtk();
    } catch (_) {}
    status.value = const PhoneRtkStatus();
  }
}
