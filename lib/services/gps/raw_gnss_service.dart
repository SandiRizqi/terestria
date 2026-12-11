import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import '../gps_settings_service.dart';
import 'gnss_status_model.dart';
import 'force_full_gnss.dart';
import 'raw_gnss_capability.dart';
import 'rtk_solution.dart';

/// Error dari plugin native raw GNSS. [code]: `PERMISSION`,
/// `LOCATION_DISABLED`, `UNAVAILABLE`, atau kode lain dari RawGnssPlugin.kt.
class RawGnssException implements Exception {
  final String code;
  final String message;
  const RawGnssException(this.code, this.message);
  @override
  String toString() => 'RawGnssException($code): $message';
}

class RawGnssCheck {
  final RawGnssCapabilities capabilities;
  final RawGnssEligibility eligibility;
  final DateTime checkedAt;
  const RawGnssCheck(this.capabilities, this.eligibility, this.checkedAt);
}

/// Klien Dart untuk `RawGnssPlugin.kt` (Phone RTK, SPEC.md).
class RawGnssService {
  static const channelName = 'io.github.sandirizqi.terestria/raw_gnss';

  final MethodChannel _channel;
  final bool _isAndroid;

  static const satellitesChannelName = '$channelName/satellites';
  static const solutionChannelName = '$channelName/solution';

  final EventChannel _satellitesChannel;
  final EventChannel _solutionChannel;

  RawGnssService(
      {MethodChannel? channel,
      EventChannel? satellitesChannel,
      EventChannel? solutionChannel,
      bool? isAndroid})
      : _channel = channel ?? const MethodChannel(channelName),
        _satellitesChannel =
            satellitesChannel ?? const EventChannel(satellitesChannelName),
        _solutionChannel =
            solutionChannel ?? const EventChannel(solutionChannelName),
        _isAndroid = isAndroid ?? Platform.isAndroid;

  Stream<GnssSnapshot>? _satellites;

  /// Snapshot satelit 1 Hz. Native mulai mendengar GNSS saat ada listener dan
  /// berhenti saat semua listener batal (hemat baterai). Kosong di non-Android.
  Stream<GnssSnapshot> satellites() {
    if (!_isAndroid) return const Stream.empty();
    return _satellites ??= _satellitesChannel
        .receiveBroadcastStream()
        .map(GnssSnapshot.fromEvent)
        .handleError((Object e) {
      if (e is PlatformException) {
        throw RawGnssException(e.code, e.message ?? e.code);
      }
      throw e;
    }).asBroadcastStream(onCancel: (sub) {
      sub.cancel();
      _satellites = null;
    });
  }

  static final RawGnssService instance = RawGnssService();

  bool get isSupportedPlatform => _isAndroid;

  RawGnssCheck? _lastCheck;

  /// Hasil cek terakhir, dinilai ulang dengan minimum satelit yang berlaku
  /// sekarang (setelan bisa berubah setelah cek).
  RawGnssCheck? get lastCheck {
    final c = _lastCheck;
    if (c == null) return null;
    return RawGnssCheck(
        c.capabilities,
        evaluateRawGnss(c.capabilities,
            isAndroid: _isAndroid, minSats: _minSats()),
        c.checkedAt);
  }

  /// Minimum satelit ber-carrier phase (GPS settings → Phone RTK).
  int Function() _minSats =
      () => GpsSettingsService().settings.phoneRtkMinSatellites;

  @visibleForTesting
  set minSatsProvider(int Function() f) => _minSats = f;

  /// Probe native [probeSeconds] detik lalu nilai kelayakan HP.
  Future<RawGnssCheck> checkEligibility({int probeSeconds = 15}) async {
    final RawGnssCapabilities caps;
    if (!_isAndroid) {
      caps = const RawGnssCapabilities(
          api: 0,
          hasRawMeasurements: false,
          hasCarrierPhase: false,
          adrValidRatio: 0,
          hasL5: false,
          constellations: [],
          epochs: 0);
    } else {
      caps = RawGnssCapabilities.fromMap(
          await invokeMap('capabilities', {'seconds': probeSeconds}) ?? {});
    }
    final check = RawGnssCheck(
        caps,
        evaluateRawGnss(caps, isAndroid: _isAndroid, minSats: _minSats()),
        DateTime.now());
    _lastCheck = check;
    return check;
  }

  /// Status Developer options & "Force full GNSS measurements" beserta API
  /// Android; null di luar Android.
  Future<({DeveloperGnssStatus status, int api})?> developerSettings() async {
    if (!_isAndroid) return null;
    final m = await invokeMap('developerSettings') ?? const {};
    final api = m['api'];
    return (
      status: DeveloperGnssStatus.fromMap(m),
      api: api is num ? api.toInt() : 0,
    );
  }

  /// Set "Force full GNSS measurements". Hanya bisa bila izin
  /// WRITE_SECURE_SETTINGS sudah diberikan lewat adb (lihat
  /// [DeveloperGnssStatus.canWrite]).
  /// Mengembalikan {success: bool, was: bool?, now: bool, error?: String}.
  Future<Map<dynamic, dynamic>?> setForceFullGnss(bool enabled) async {
    if (!_isAndroid) return null;
    return await invokeMap('setForceFullGnss', {'enabled': enabled});
  }

  /// Buka layar Settings untuk [action]. False bila tidak ada yang terbuka.
  Future<bool> openSettings(GuideAction action) async {
    if (!_isAndroid) return false;
    final m = await invokeMap('openSettings', {
      'screen': action == GuideAction.openAboutPhone ? 'about' : 'developer',
    });
    return m?['opened'] == true;
  }

  Stream<RtkSolution>? _solutions;

  /// Solusi RTK per epoch selama mesin berjalan (startRtk). Broadcast.
  Stream<RtkSolution> solutions() {
    if (!_isAndroid) return const Stream.empty();
    return _solutions ??= _solutionChannel
        .receiveBroadcastStream()
        .map(RtkSolution.fromEvent)
        .where((s) => s != null)
        .cast<RtkSolution>()
        .asBroadcastStream(onCancel: (sub) {
      sub.cancel();
      _solutions = null;
    });
  }

  /// Mulai mesin RTK. Tanpa [host]/[mountpoint] = tanpa koreksi (single).
  /// [lat]/[lon] = posisi kasar agar caster ber-GGA langsung mengirim data.
  Future<void> startRtk({
    String host = '',
    int port = 2101,
    String mountpoint = '',
    String user = '',
    String password = '',
    bool sendGga = true,
    double elevationMaskDeg = 15,
    double? lat,
    double? lon,
  }) =>
      invokeMap('startRtk', {
        'host': host,
        'port': port,
        'mountpoint': mountpoint,
        'user': user,
        'password': password,
        'sendGga': sendGga,
        'elevationMaskDeg': elevationMaskDeg,
        'lat': lat,
        'lon': lon,
      });

  Future<void> stopRtk() => invokeMap('stopRtk');

  /// Orbit satelit dari berkas RINEX nav; hanya mengisi yang belum dikirim
  /// caster.
  Future<void> loadOrbits(List<String> paths) =>
      invokeMap('loadOrbits', {'paths': paths});

  /// Olah ulang rekaman [obs] terhadap [base], tulis posisi ke [out] (CSV).
  /// Mesin real-time harus berhenti. Return {epochs, fix, float, dgps}.
  Future<Map<dynamic, dynamic>> reprocess({
    required String obs,
    required String base,
    required String out,
    List<String> orbits = const [],
    double elevationMaskDeg = 15,
  }) async =>
      await invokeMap('reprocess', {
        'obs': obs,
        'base': base,
        'out': out,
        'orbits': orbits,
        'elevationMaskDeg': elevationMaskDeg,
      }) ??
      const {};

  Future<double> reprocessProgress() async =>
      ((await invokeMap('reprocessProgress'))?['progress'] as num?)
          ?.toDouble() ??
      0;

  Future<void> cancelReprocess() => invokeMap('cancelReprocess');

  /// Jaga mesin RTK tetap menerima data mentah saat app ditinggalkan. False
  /// bila Android menolak (mis. diminta saat app sudah di background).
  Future<bool> keepAlive(bool on) async =>
      (await invokeMap('keepAlive', {'on': on}))?['on'] == true;

  /// Notifikasi "Phone RTK is still on" (hanya bila service-nya jalan).
  /// Hilang pada [keepAlive] berikutnya.
  Future<void> remindStillOn() => invokeMap('remindStillOn');

  /// Tombol "Turn off" di notifikasi Phone RTK.
  set onTurnOffRequested(Future<void> Function() f) =>
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'turnOffRequested') await f();
      });

  Future<bool> rtkRunning() async =>
      (await invokeMap('rtkRunning'))?['running'] == true;

  /// Versi RTKLIB di mesin native (cek JNI termuat).
  Future<String?> rtkVersion() async =>
      (await invokeMap('rtkVersion'))?['version'] as String?;

  /// Panggil metode native; [PlatformException] → [RawGnssException].
  Future<Map<dynamic, dynamic>?> invokeMap(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<Map<dynamic, dynamic>>(method, args);
    } on PlatformException catch (e) {
      throw RawGnssException(e.code, e.message ?? e.code);
    } on MissingPluginException {
      throw const RawGnssException(
          'UNAVAILABLE', 'Raw GNSS is not available in this build.');
    }
  }
}
