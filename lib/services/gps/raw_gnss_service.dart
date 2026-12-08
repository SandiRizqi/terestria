import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import 'gnss_status_model.dart';
import 'raw_gnss_capability.dart';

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

  final EventChannel _satellitesChannel;

  RawGnssService(
      {MethodChannel? channel, EventChannel? satellitesChannel, bool? isAndroid})
      : _channel = channel ?? const MethodChannel(channelName),
        _satellitesChannel =
            satellitesChannel ?? const EventChannel(satellitesChannelName),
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
  RawGnssCheck? get lastCheck => _lastCheck;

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
        caps, evaluateRawGnss(caps, isAndroid: _isAndroid), DateTime.now());
    _lastCheck = check;
    return check;
  }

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
