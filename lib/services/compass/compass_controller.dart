import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../utils/angles.dart';
import '../../widgets/map/tools/measure_math.dart' show haversineMeters;
import 'compass_state.dart';
import 'barometric_altitude.dart';
import 'compass_status.dart';
import 'heading_source.dart';
import 'motion_source.dart';
import 'position_readout.dart';
import 'wmm.dart';

/// Heading mentah → magnetik dan sejati (spec kompas, tasks/spec-locimap-port.md P1 §3). iOS mengirim sejati, Android
/// magnetik; yang lain dihitung dari [declination] (derajat, timur positif) bila diketahui.
({double? magnetic, double? trueHeading}) normalizeHeading(RawHeading raw, {double? declination}) {
  final h = raw.heading;
  if (h == null || h < 0 || h.isNaN) return (magnetic: null, trueHeading: null);
  final value = normalize360(h);
  if (raw.isTrueNorth) {
    return (
      magnetic: declination == null ? null : normalize360(value - declination),
      trueHeading: value,
    );
  }
  return (
    magnetic: value,
    trueHeading: declination == null ? null : normalize360(value + declination),
  );
}

double distanceKm(double lat1, double lon1, double lat2, double lon2) =>
    haversineMeters(lat1, lon1, lat2, lon2) / 1000;

/// Menggabungkan sensor menjadi satu [CompassState] (tasks/plan-locimap-port.md P1). Sensor hanya
/// didengarkan antara [start] dan [stop] (P2).
class CompassController extends ChangeNotifier {
  CompassController({
    HeadingSource? heading,
    PositionSource? position,
    MotionSource? motion,
    this.minInterval = const Duration(milliseconds: 50),
    DateTime Function()? clock,
  })  : _heading = heading ?? const FlutterCompassHeadingSource(),
        _position = position ?? const DevicePositionSource(),
        _motion = motion ?? const SensorsPlusMotionSource(),
        _clock = clock ?? DateTime.now;

  final HeadingSource _heading;
  final PositionSource _position;
  final MotionSource _motion;
  StreamSubscription<Vec3>? _magSub;
  StreamSubscription<double>? _baroSub;
  StreamSubscription<Vec3>? _accSub;
  final _baro = BarometricAltitude();
  Timer? _statusTimer;
  DateTime? _startedAt, _lastHeadingAt, _okSince;
  double? _fieldUt;
  bool _headingAvailable = true;

  /// Banner kalibrasi/gangguan hilang setelah status baik selama ini (spec K3).
  static const statusHold = Duration(seconds: 2);
  StreamSubscription<PositionFix>? _phoneSub, _rtkSub;
  PositionFix? _phoneFix, _rtkFix;
  final DateTime Function() _clock;

  /// Jeda minimum antar pembaruan tampilan (20 per detik).
  final Duration minInterval;

  CompassState _state = const CompassState();
  CompassState get state => _state;

  final _smoother = AngleSmoother();
  StreamSubscription<RawHeading>? _headingSub;
  RawHeading? _lastRaw;
  DateTime? _lastNotify;
  Timer? _trailing;
  bool _running = false;
  bool _disposed = false;

  bool get isRunning => _running;

  /// Deklinasi saat ini (derajat, timur positif) dan tempat/tanggal perhitungannya.
  double? _declination;
  MagneticField? _field;
  PositionFix? _fieldAt;
  DateTime? _fieldDay;

  /// Medan magnet WMM di posisi terakhir (dipakai deteksi gangguan, T5).
  MagneticField? get expectedField => _field;

  void start() {
    if (_running || _disposed) return;
    _running = true;
    _phoneSub = _position.phone().listen((f) {
      _phoneFix = f;
      _applyPosition();
    }, onError: (Object e) {
      _set(_state.copyWith(positionProblem: () => e is PositionProblem ? e.message : 'Location is not available'),
          force: true);
    });
    _rtkSub = _position.rtk().listen((f) {
      _rtkFix = f;
      _applyPosition();
    }, onError: (Object _) {});
    _startedAt = _clock();
    _lastHeadingAt = null;
    _okSince = null;
    _magSub = _motion.magnetometer().listen((v) {
      final f = v.length;
      _fieldUt = _fieldUt == null ? f : _fieldUt! + 0.2 * (f - _fieldUt!);
      _updateStatus();
    }, onError: (Object _) => _fieldUt = null);
    _baroSub = _motion.barometer().listen((hpa) {
      _baro.addPressure(hpa);
      _applyAltitude(pressure: hpa);
    }, onError: (Object _) {
      // Tanpa barometer: tekanan NA, ketinggian dari GPS.
      _baroSub?.cancel();
      _set(_state.copyWith(pressureHpa: () => null, altitude: () => null, altitudeFromBarometer: false));
    });
    _accSub = _motion.accelerometer().listen((v) {
      final g = _state.gravity;
      const a = 0.2;
      final next = g == null ? v : Vec3(g.x + a * (v.x - g.x), g.y + a * (v.y - g.y), g.z + a * (v.z - g.z));
      _set(_state.copyWith(gravity: () => next, hasAccelerometer: true));
    }, onError: (Object _) {
      _accSub?.cancel();
      _set(_state.copyWith(gravity: () => null, hasAccelerometer: false), force: true);
    });
    _statusTimer = Timer.periodic(const Duration(milliseconds: 500), (_) => _updateStatus());
    final events = _heading.events();
    _headingAvailable = events != null;
    if (events == null) {
      _set(_state.copyWith(status: CompassStatus.unavailable, magnetic: () => null, trueHeading: () => null));
      return;
    }
    _headingSub = events.listen(_onHeading);
  }

  void stop() {
    _running = false;
    _trailing?.cancel();
    _trailing = null;
    _headingSub?.cancel();
    _headingSub = null;
    _phoneSub?.cancel();
    _rtkSub?.cancel();
    _phoneSub = _rtkSub = null;
    _magSub?.cancel();
    _magSub = null;
    _baroSub?.cancel();
    _baroSub = null;
    _accSub?.cancel();
    _accSub = null;
    _baro.reset();
    _statusTimer?.cancel();
    _statusTimer = null;
    _smoother.reset();
  }

  void setNorth(NorthReference north) => _set(_state.copyWith(north: north), force: true);

  void _applyPosition() {
    final fix = pickFix(phone: _phoneFix, rtk: _rtkFix, now: _clock());
    _state = _state.copyWith(position: () => fix, positionProblem: () => null);
    if (fix != null) {
      _updateDeclination(fix);
      _baro.addGps(fix.altitude, fix.verticalAccuracy);
      _applyAltitude(notify: false);
    }
    _applyHeading();
    _set(_state);
  }

  void _applyAltitude({double? pressure, bool notify = true}) {
    final alt = _baro.altitude;
    _state = _state.copyWith(
      pressureHpa: pressure == null ? null : () => pressure,
      altitude: () => alt,
      altitudeFromBarometer: alt != null,
    );
    if (notify) _set(_state);
  }

  /// Deklinasi dihitung ulang bila posisi bergeser > 10 km atau tanggal berganti (spec K1).
  void _updateDeclination(PositionFix fix) {
    final now = _clock();
    final day = DateTime(now.year, now.month, now.day);
    final at = _fieldAt;
    if (at != null && _fieldDay == day && distanceKm(at.latitude, at.longitude, fix.latitude, fix.longitude) <= 10) {
      return;
    }
    _field = Wmm.instance.at(fix.latitude, fix.longitude,
        altitudeKm: (fix.altitude ?? 0) / 1000, decimalYear: decimalYear(now));
    _fieldAt = fix;
    _fieldDay = day;
    _declination = _field!.declination;
    _state = _state.copyWith(declination: () => _declination);
  }

  void _onHeading(RawHeading raw) {
    _lastRaw = raw;
    _lastHeadingAt = _clock();
    _applyHeading();
    _updateStatus();
  }

  /// Status dengan jeda: masalah langsung tampil, hilang setelah baik selama [statusHold].
  void _updateStatus() {
    final now = _clock();
    final raw = compassStatus(
      available: _headingAvailable,
      silentWhenUncalibrated: _heading.silentWhenUncalibrated,
      now: now,
      startedAt: _startedAt ?? now,
      lastHeadingAt: _lastHeadingAt,
      accuracy: _lastRaw?.accuracy,
      fieldUt: _fieldUt,
      expectedUt: _field == null ? null : _field!.totalNt / 1000,
    );
    var shown = raw;
    if (raw == CompassStatus.ok && _state.status != CompassStatus.ok && _state.status != CompassStatus.unavailable) {
      _okSince ??= now;
      if (now.difference(_okSince!) < statusHold) shown = _state.status;
    } else {
      _okSince = null;
    }
    if (shown != _state.status) _set(_state.copyWith(status: shown), force: true);
  }

  void _applyHeading({bool force = false}) {
    final raw = _lastRaw;
    if (raw == null) return;
    final h = raw.heading;
    final smoothed = (h == null || h < 0 || h.isNaN) ? null : _smoother.add(h);
    final n = normalizeHeading(
        RawHeading(heading: smoothed, accuracy: raw.accuracy, isTrueNorth: raw.isTrueNorth),
        declination: _declination);
    _set(
        _state.copyWith(
          magnetic: () => n.magnetic,
          trueHeading: () => n.trueHeading,
          accuracy: () => raw.accuracy,
        ),
        force: force);
  }

  void _set(CompassState next, {bool force = false}) {
    _state = next;
    final now = _clock();
    final last = _lastNotify;
    if (!force && last != null && now.difference(last) < minInterval) {
      // Pembaruan terakhir dalam jeda tetap tampil setelah jedanya lewat.
      _trailing ??= Timer(minInterval - now.difference(last), () {
        _trailing = null;
        _notify();
      });
      return;
    }
    _notify();
  }

  void _notify() {
    _trailing?.cancel();
    _trailing = null;
    _lastNotify = _clock();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}
