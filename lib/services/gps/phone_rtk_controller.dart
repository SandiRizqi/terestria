import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/geo_data_model.dart';
import '../../utils/app_logger.dart';
import '../location_service_v2.dart' show FixQuality, meetsFixRequirement;
import 'ntrip_caster.dart';
import '../gps_settings_service.dart';
import '../tracking/tracking_session_manager.dart';
import 'daily_orbits.dart';
import 'gps_filter_pipeline.dart';
import 'ntrip_sourcetable.dart';
import 'phone_agreement.dart';
import 'raw_gnss_recordings.dart';
import 'raw_gnss_service.dart';
import 'rtk_session_log.dart';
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
    recordable: meetsFixRequirement(required, q, accuracy: s.horizontalAccuracy),
  );
}

const _qualityRank = {'fix': 4, 'float': 3, 'dgps': 2, 'autonomous': 1};

double _mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;

double _median(List<double> v) {
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

double _sd(List<double> v) {
  final m = _mean(v);
  return math.sqrt(_mean([for (final x in v) (x - m) * (x - m)]));
}

/// Buang epoch lebih dari 3 σ kokoh (1,4826 × MAD) dari median, horizontal
/// atau tinggi. Butuh ≥ 10 epoch, dan hasilnya dipakai hanya bila sepertiganya
/// tersisa. Lantai 5 cm: epoch yang hampir sama tidak saling membuang.
List<T> _trimOutliers<T>(List<T> pts, List<double Function(T)> axes) {
  if (pts.length < 10) return pts;
  var kept = pts;
  for (final axis in axes) {
    final v = pts.map(axis).toList();
    final mid = _median(v);
    final mad = _median([for (final x in v) (x - mid).abs()]);
    final limit = math.max(3 * 1.4826 * mad, 0.05);
    kept = kept.where((p) => (axis(p) - mid).abs() <= limit).toList();
  }
  return kept.length * 3 >= pts.length ? kept : pts;
}

/// Rata-rata titik capture (hanya yang memenuhi syarat), tahan terhadap epoch
/// yang meleset. Kualitas terbaik saja bila itu ≥ sepertiga epoch; kalau tidak,
/// kualitas di bawahnya ikut (satu Fix di antara Float bisa Fix palsu).
/// Akurasi = RMS akurasi epoch digabung sebaran posisi (tidak dibagi √n: galat
/// antar epoch berkorelasi).
GeoPoint? averageRtkPoints(List<GeoPoint> points) {
  final ok = points.where((p) => p.recordable).toList();
  if (ok.isEmpty) return null;
  int rank(GeoPoint p) => _qualityRank[p.fixQuality] ?? 0;
  var floor = ok.map(rank).reduce(math.max);
  while (ok.where((p) => rank(p) >= floor).length * 3 < ok.length) {
    floor--;
  }

  const mPerDegLat = 111320.0;
  final lat0 = ok.first.latitude, lon0 = ok.first.longitude;
  final mPerDegLon = mPerDegLat * math.cos(lat0 * math.pi / 180);
  double north(GeoPoint p) => (p.latitude - lat0) * mPerDegLat;
  double east(GeoPoint p) => (p.longitude - lon0) * mPerDegLon;
  final pts = _trimOutliers(ok.where((p) => rank(p) >= floor).toList(), [
    north,
    east,
    if (ok.every((p) => p.altitude != null)) (GeoPoint p) => p.altitude!,
  ]);

  final n = pts.map(north).toList(), e = pts.map(east).toList();
  final alts = pts.map((p) => p.altitude).whereType<double>().toList();
  final accs = pts.map((p) => p.accuracy).whereType<double>().toList();
  final sdN = _sd(n), sdE = _sd(e);
  final acc2 = accs.isEmpty ? 0.0 : _mean([for (final a in accs) a * a]);
  return GeoPoint(
    latitude: _round(lat0 + _mean(n) / mPerDegLat, rtkCoordinateDecimals),
    longitude: _round(lon0 + _mean(e) / mPerDegLon, rtkCoordinateDecimals),
    altitude: alts.isEmpty ? null : _mean(alts),
    accuracy: math.sqrt(acc2 + sdN * sdN + sdE * sdE),
    timestamp: pts.last.timestamp,
    fixQuality: pts.reduce((a, b) => rank(a) <= rank(b) ? a : b).fixQuality,
    satelliteCount: pts.map((p) => p.satelliteCount ?? 0).reduce(math.min),
    samples: pts.length,
    sdNorth: _round(sdN, 3),
    sdEast: _round(sdE, 3),
    sdUp: alts.isEmpty ? null : _round(_sd(alts), 3),
  );
}

enum PhoneRtkState { off, starting, running, error }

class PhoneRtkStatus {
  final PhoneRtkState state;
  final String? message;
  final MountpointChoice? mountpoint;

  /// Mesin jalan tanpa koreksi: tidak ada posisi RTK sama sekali (ephemeris
  /// datang dari caster); app memakai GPS HP. [message] = sebabnya.
  final bool noCorrections;

  /// Mesin tidak dinyalakan karena belum ada akun NTRIP: tanpa koreksi tidak
  /// mungkin ada posisi RTK, hanya menghabiskan baterai.
  final bool needsAccount;
  final RtkSolution? last;

  /// Sejak kapan koreksi mengalir; null = tidak tersambung.
  final DateTime? streamingSince;

  /// Jarak (m) ke posisi GPS HP bila keduanya terus tidak cocok; posisi RTK
  /// tidak dipakai selama itu. null = cocok.
  final double? phoneGap;

  /// GPS HP sedang lebih akurat daripada Float/DGPS; posisi RTK tidak dipakai.
  final bool phoneBetter;
  const PhoneRtkStatus({
    this.state = PhoneRtkState.off,
    this.message,
    this.mountpoint,
    this.noCorrections = false,
    this.needsAccount = false,
    this.last,
    this.streamingSince,
    this.phoneGap,
    this.phoneBetter = false,
  });

  Duration? streamingFor(DateTime now) =>
      streamingSince == null ? null : now.difference(streamingSince!);

  PhoneRtkStatus withSolution(RtkSolution s, DateTime now,
          {double? phoneGap, bool phoneBetter = false}) =>
      PhoneRtkStatus(
        phoneGap: phoneGap,
        phoneBetter: phoneBetter,
        state: state,
        message: message,
        mountpoint: mountpoint,
        noCorrections: noCorrections,
        last: s,
        streamingSince: switch (s.ntrip.state) {
          'streaming' => streamingSince ?? now,
          'connecting' => streamingSince, // jeda data sesaat
          _ => null,
        },
      );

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
        streamingSince: streamingSince,
        phoneGap: phoneGap,
        phoneBetter: phoneBetter,
      );
}

/// Menjalankan Phone RTK: pilih mountpoint, start mesin native, ubah solusi
/// jadi GeoPoint, dan periksa ulang mountpoint terdekat secara berkala.
class PhoneRtkController {
  PhoneRtkController({
    RawGnssService? service,
    NtripCasterStore? casters,
    RawGnssRecordings? recordings,
    bool Function()? recordEnabled,
    DailyOrbits? orbits,
    this.orbitsEvery = const Duration(hours: 2),
    this.staleAfter = const Duration(seconds: 5),
    this.recheckEvery = const Duration(minutes: 5),
    this.retryEvery = const Duration(seconds: 20),
    bool Function()? isTracking,
    this.remindEvery = const Duration(minutes: 30),
  })  : _service = service ?? RawGnssService.instance,
        _casters = casters ?? NtripCasterStore(),
        _recordings = recordings ??
            RawGnssRecordings(service: service ?? RawGnssService.instance),
        _orbits = orbits ?? DailyOrbits(),
        _recordEnabled = recordEnabled ??
            (() => GpsSettingsService().settings.phoneRtkRecord),
        _isTracking = isTracking ??
            (() => TrackingSessionManager.instance.recordingCount > 0);

  static final PhoneRtkController instance = PhoneRtkController();

  final RawGnssService _service;
  final NtripCasterStore _casters;
  final RawGnssRecordings _recordings;
  final bool Function() _recordEnabled;
  final DailyOrbits _orbits;
  final Duration orbitsEvery;
  Timer? _orbitsTimer;

  /// Rekaman yang dimulai di sini; rekaman manual user tidak dihentikan.
  bool _recording = false;
  final Duration staleAfter;
  final Duration recheckEvery;

  /// Jeda coba lagi bila akun ada tetapi mountpoint belum bisa dipilih.
  final Duration retryEvery;

  /// Jeda peringatan "masih menyala" setelah app ditinggalkan. Mesin tidak
  /// pernah dimatikan otomatis (keputusan user 2026-12-11).
  final Duration remindEvery;
  final bool Function() _isTracking;
  Timer? _backgroundTimer;

  final status = ValueNotifier<PhoneRtkStatus>(const PhoneRtkStatus());
  final _points = StreamController<GeoPoint>.broadcast();

  /// Semua solusi berposisi (termasuk di bawah syarat: recordable=false).
  Stream<GeoPoint> get points => _points.stream;

  final _phonePoints = StreamController<GeoPoint>.broadcast();

  /// Posisi hitungan chip GPS HP: yang dibandingkan dengan RTK di sini juga
  /// yang dipakai sebagai gantinya. Lokasi gabungan Google punya akurasi lain.
  Stream<GeoPoint> get phonePoints => _phonePoints.stream;

  /// Posisi chip terakhir (mentah); null = belum ada atau basi.
  GeoPoint? get phonePoint {
    final p = _phonePoint;
    if (p == null) return null;
    return DateTime.now().difference(p.timestamp) < staleAfter ? p : null;
  }

  GeoPoint? _phonePoint;
  GpsFilterPipeline? _phoneFilter;
  final _sessionLog = RtkSessionLog();

  /// Setelan GPS berubah: penyaring posisi chip dibangun ulang.
  void reloadPhoneFilter() => _phoneFilter = null;

  static const _enabledKey = 'phone_rtk.enabled';

  /// Pilihan user On/Off (tersimpan). Off: [start] tidak menyalakan apa pun,
  /// dari layar mana pun dipanggil.
  final enabled = ValueNotifier<bool>(true);

  Future<bool> loadEnabled() async => enabled.value =
      (await SharedPreferences.getInstance()).getBool(_enabledKey) ?? true;

  /// Off langsung menghentikan mesin. On hanya mengizinkan; pemanggil yang
  /// memanggil [start].
  Future<void> setEnabled(bool on) async {
    enabled.value = on;
    await (await SharedPreferences.getInstance()).setBool(_enabledKey, on);
    if (!on) await stop();
  }

  FixQuality required = FixQuality.any;

  /// Sedang capture titik (rata-rata): mountpoint tidak boleh diganti.
  bool capturing = false;

  StreamSubscription<RtkSolution>? _sub;
  Timer? _recheck;
  Timer? _retry;
  final _agreement = PhoneAgreement();
  final _preference = PhonePreference();
  GeoPoint? _seed;
  GeoPoint? _lastPoint;
  DateTime? _lastAt;
  NtripCasterProfile? _profile;
  String? _pw;

  /// Naik setiap start/stop; pekerjaan async sesi lama berhenti bila berbeda.
  int _session = 0;

  /// Mesin sedang dipindah (retry / ganti mountpoint).
  bool _switching = false;
  List<NtripMountpoint> _table = const [];

  bool get isRunning =>
      status.value.state == PhoneRtkState.running ||
      status.value.state == PhoneRtkState.starting;

  bool get isStreaming =>
      _lastAt != null && DateTime.now().difference(_lastAt!) < staleAfter;

  /// Titik terakhir yang memenuhi syarat kualitas.
  GeoPoint? get lastRecordablePoint =>
      _lastPoint != null && _lastPoint!.recordable && isStreaming ? _lastPoint : null;

  /// [seed] = posisi kasar (GPS HP) untuk memilih mountpoint terdekat; boleh
  /// menyusul. [stop] kapan pun membatalkan start yang masih menunggu.
  Future<void> start(
      {required FixQuality requiredQuality, FutureOr<GeoPoint?> seed}) async {
    required = requiredQuality;
    if (isRunning) return;
    final session = ++_session;
    status.value = const PhoneRtkStatus(state: PhoneRtkState.starting);
    try {
      if (!await loadEnabled()) {
        if (session == _session) status.value = const PhoneRtkStatus();
        return;
      }
      if (session != _session) return;
      final at = await seed;
      final profile = await _casters.loadProfile();
      final pw = profile.hasUser ? await _casters.password(profile) : null;
      if (session != _session) return;
      _seed = at;
      _profile = profile;
      _pw = pw;
      if (pw == null || pw.isEmpty) {
        status.value = const PhoneRtkStatus(needsAccount: true);
        logInfo('Phone RTK not started: no NTRIP account', tag: 'RTK');
        return;
      }
      final choice = await _pickMountpoint(profile, at);
      if (session != _session) return;
      _sub = _service.solutions().listen(_onSolution, onError: (Object e) {
        logWarn('Phone RTK stream error: $e', tag: 'RTK');
      });
      await _startEngine(session, choice);
      if (session != _session) return;
      unawaited(_loadOrbits(session));
      _orbitsTimer = Timer.periodic(orbitsEvery, (_) => _loadOrbits(session));
      _service.onTurnOffRequested = () => setEnabled(false);
      await _keepAlive(true);
      if (session != _session) return;
      await _startRecording(session);
      if (session != _session) return;
      _recheck = Timer.periodic(recheckEvery, (_) => _maybeSwitchMountpoint());
      if (choice == null) {
        _retry = Timer.periodic(retryEvery, (_) => _retryCorrections());
      }
    } catch (e) {
      if (session != _session) return;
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

  /// Nyalakan mesin native untuk [session]; tanpa efek bila sudah dibatalkan.
  Future<void> _startEngine(int session, MountpointChoice? choice) async {
    if (session != _session) return;
    final p = _profile!;
    final withCaster = choice != null;
    final at = _lastPoint ?? _seed;
    await _service.startRtk(
      host: withCaster ? p.host : '',
      port: p.port,
      mountpoint: choice?.mountpoint.name ?? '',
      user: withCaster ? p.user : '',
      password: withCaster ? _pw ?? '' : '',
      lat: at?.latitude,
      lon: at?.longitude,
    );
    if (session != _session) return;
    status.value = status.value.copyWith(
      state: PhoneRtkState.running,
      mountpoint: choice,
      noCorrections: !withCaster,
      message: withCaster
          ? null
          : 'no mountpoint could be chosen yet, trying again',
    );
    logInfo(
        withCaster
            ? 'Phone RTK started on ${choice.mountpoint.name} '
                '(${choice.hasDistance ? '${choice.distanceKm.toStringAsFixed(1)} km' : 'station chosen by the caster'})'
            : 'Phone RTK started without corrections',
        tag: 'RTK');
  }

  /// Orbit harian mempercepat posisi pertama: caster mengirim orbit satu per
  /// satu, dan tidak selalu untuk semua satelit. Tanpa internet: dilewati.
  Future<void> _loadOrbits(int session) async {
    try {
      final files = await _orbits.files();
      if (files.isEmpty || session != _session) return;
      await _service.loadOrbits(files);
    } catch (e) {
      logWarn('Daily satellite orbits not available: $e', tag: 'RTK');
    }
  }

  Future<void> _keepAlive(bool on) async {
    _backgroundTimer?.cancel();
    _backgroundTimer = null;
    try {
      final kept = await _service.keepAlive(on);
      if (on && !kept) {
        logWarn('Phone RTK will pause when the app is in the background',
            tag: 'RTK');
      }
    } catch (e) {
      logWarn('Phone RTK background service: $e', tag: 'RTK');
    }
  }

  /// Dipanggil dari siklus hidup app (main.dart).
  void onAppBackground() {
    if (!isRunning) return;
    _backgroundTimer?.cancel();
    _backgroundTimer = Timer.periodic(remindEvery, (_) {
      if (_isTracking()) return;
      logInfo('Phone RTK still on in the background', tag: 'RTK');
      unawaited(_service.remindStillOn().catchError((Object e) {
        logWarn('Phone RTK reminder: $e', tag: 'RTK');
      }));
    });
  }

  void onAppForeground() {
    if (isRunning) unawaited(_keepAlive(true));
  }

  /// Rekam data mentah + koreksi selama Phone RTK jalan (untuk diolah ulang).
  /// Gagal merekam tidak menghentikan Phone RTK.
  Future<void> _startRecording(int session) async {
    if (!_recordEnabled()) return;
    try {
      if ((await _recordings.status()).recording || session != _session) return;
      _recording = (await _recordings.start()).recording;
      if (session != _session) await _stopRecording();
    } catch (e) {
      logWarn('Phone RTK is not being recorded: $e', tag: 'RTK');
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording) return;
    _recording = false;
    try {
      await _recordings.stop();
    } catch (e) {
      logWarn('Recording could not be finished: $e', tag: 'RTK');
    }
  }

  /// Akun, caster, atau mountpoint tersimpan berbeda dari yang dipakai mesin?
  Future<bool> configChanged() async {
    final p = await _casters.loadProfile();
    final pw = p.hasUser ? await _casters.password(p) : null;
    final used = _profile;
    return used == null ||
        (pw ?? '') != (_pw ?? '') ||
        p.host != used.host ||
        p.port != used.port ||
        p.user != used.user ||
        p.lockedMountpoint != used.lockedMountpoint;
  }

  /// Jalankan [action] dengan mesin berhenti: caster bisa membatasi satu
  /// koneksi per akun. Setelahnya mesin jalan lagi dengan akun tersimpan,
  /// kecuali user mematikannya selama itu.
  Future<T> whilePaused<T>(Future<T> Function() action) async {
    if (!isRunning) return action();
    final at = _lastPoint ?? _seed;
    await stop();
    final session = _session;
    try {
      return await action();
    } finally {
      if (session == _session) {
        unawaited(start(requiredQuality: required, seed: at).catchError((Object e) {
          logWarn('Phone RTK could not resume: $e', tag: 'RTK');
        }));
      }
    }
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

  Future<void> _retryCorrections() async {
    final p = _profile;
    if (p == null || capturing || _switching) return;
    final session = _session;
    _switching = true;
    try {
      final choice = await _pickMountpoint(p, _lastPoint ?? _seed);
      if (choice == null || capturing || session != _session) return;
      _retry?.cancel();
      _retry = null;
      await _service.stopRtk();
      await _startEngine(session, choice);
    } catch (e) {
      logWarn('Phone RTK still without corrections: $e', tag: 'RTK');
    } finally {
      _switching = false;
    }
  }

  Future<void> _maybeSwitchMountpoint() async {
    final p = _profile;
    final cur = status.value.mountpoint;
    final here = _lastPoint;
    if (p == null || cur == null || here == null || !p.autoMountpoint ||
        capturing || _switching) {
      return;
    }
    final next = chooseMountpoint(_table, here.latitude, here.longitude,
        current: cur.mountpoint.name, capturing: capturing);
    if (next == null || next.mountpoint.name == cur.mountpoint.name) return;
    logInfo('Phone RTK switching mountpoint ${cur.mountpoint.name} → '
        '${next.mountpoint.name}', tag: 'RTK');
    final session = _session;
    _switching = true;
    try {
      await _service.stopRtk();
      await _startEngine(session, next);
    } catch (e) {
      logWarn('Phone RTK could not switch mountpoint: $e', tag: 'RTK');
    } finally {
      _switching = false;
    }
  }

  DateTime? _loggedAt;
  int? _loggedQ;

  /// Ringkasan ke log saat status berubah atau tiap 10 detik.
  void _logSolution(RtkSolution s) {
    final now = DateTime.now();
    if (s.q == _loggedQ &&
        _loggedAt != null &&
        now.difference(_loggedAt!) < const Duration(seconds: 10)) {
      return;
    }
    _loggedAt = now;
    _loggedQ = s.q;
    logInfo(
        'Phone RTK ${s.qualityLabel}'
        '${s.hasPosition ? ' ±${s.horizontalAccuracy.toStringAsFixed(2)} m ns=${s.ns} base ${s.baselineKm.toStringAsFixed(1)} km' : ''}'
        ' | ${s.ntrip.state} | ${s.diagnosis}',
        tag: 'RTK');
  }

  /// Jawaban caster terakhir yang sudah dicatat pada sesi ini.
  NtripAccountState? _marked;

  void _markAccount(NtripStatus n) {
    final p = _profile;
    final state = n.state == 'streaming'
        ? NtripAccountState.verified
        : n.rejected
            ? NtripAccountState.rejected
            : null;
    if (p == null || !p.hasUser || state == null || state == _marked) return;
    _marked = state;
    unawaited(_casters.markAccount(p, state).catchError((Object e) {
      logWarn('NTRIP account status not saved: $e', tag: 'RTK');
    }));
  }

  @visibleForTesting
  void onSolutionForTest(RtkSolution s) => _onSolution(s);

  void _onSolution(RtkSolution s) {
    _logSolution(s);
    _sessionLog
        .add(s, mountpoint: status.value.mountpoint?.mountpoint.name)
        .forEach(_logLine);
    _useSolution(s);
    _usePhonePosition(s.phone);
  }

  void _logLine(String line) => logInfo(line, tag: 'RTK');

  /// Disaring seperti GPS HP biasa (lonjakan dan diam tidak direkam), tetapi
  /// akurasinya tetap angka HP: sama dengan yang dibandingkan dan di banner.
  void _usePhonePosition(PhonePosition? p) {
    final time = p?.time;
    if (p == null || time == null || time == _phonePoint?.timestamp) return;
    _phonePoint = GeoPoint(
      latitude: _round(p.lat, 7),
      longitude: _round(p.lon, 7),
      altitude: p.altitude,
      accuracy: p.accuracy,
      speed: p.speed == null ? null : _round(p.speed! * 3.6, 1),
      timestamp: time,
    );
    final filter = _phoneFilter ??=
        GpsFilterPipeline(GpsSettingsService().settings.toFilterConfig());
    final point = filter.process(
      latitude: p.lat,
      longitude: p.lon,
      accuracy: p.accuracy,
      speed: p.speed ?? -1,
      timestamp: time,
      altitude: p.altitude,
    );
    if (point != null) _phonePoints.add(point.copyWith(accuracy: p.accuracy));
  }

  void _useSolution(RtkSolution s) {
    _markAccount(s.ntrip);
    _agreement.add(s);
    final gap = _agreement.gap;
    if ((gap == null) != (status.value.phoneGap == null)) {
      logInfo(
          gap == null
              ? 'Phone RTK agrees with the phone GPS again'
              : 'Phone RTK is ${gap.toStringAsFixed(0)} m from the phone GPS, '
                  'not used',
          tag: 'RTK');
    }
    // Titik yang sedang dirata-rata tidak berganti sumber di tengah jalan.
    if (!capturing) _preference.add(s);
    final phoneBetter = _preference.phoneBetter;
    if (phoneBetter != status.value.phoneBetter) {
      logInfo(
          'Using ${phoneBetter ? 'phone GPS' : 'Phone RTK'}: RTK '
          '±${s.horizontalAccuracy.toStringAsFixed(1)} m, phone '
          '±${s.phone?.accuracy.toStringAsFixed(1) ?? '?'} m',
          tag: 'RTK');
    }
    status.value = status.value.withSolution(s, DateTime.now(),
        phoneGap: gap, phoneBetter: phoneBetter);
    if (gap != null || phoneBetter) {
      _lastAt = null; // isStreaming false → seluruh app memakai GPS HP
      return;
    }
    if (!s.hasPosition) return;
    final p = geoPointFromRtk(s, required);
    _lastPoint = p;
    _lastAt = DateTime.now();
    _points.add(p);
  }

  /// Kumpulkan titik selama [window] lalu rata-ratakan (hanya yang lolos
  /// syarat). Mountpoint dikunci selama capture.
  Future<GeoPoint?> captureAveraged(
      {required Duration window}) async {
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
    _session++;
    _recheck?.cancel();
    _recheck = null;
    _retry?.cancel();
    _retry = null;
    await _sub?.cancel();
    _sub = null;
    _lastAt = null;
    _lastPoint = null;
    _marked = null;
    _phonePoint = null;
    _phoneFilter = null;
    _sessionLog.finish().forEach(_logLine);
    _agreement.reset();
    _preference.reset();
    _orbitsTimer?.cancel();
    _orbitsTimer = null;
    await _keepAlive(false);
    await _stopRecording();
    try {
      await _service.stopRtk();
    } catch (_) {}
    status.value = const PhoneRtkStatus();
  }
}
