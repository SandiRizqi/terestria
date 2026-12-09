import 'dart:io';

import 'package:flutter_compass/flutter_compass.dart';

/// Satu pembacaan heading mentah dari platform.
class RawHeading {
  const RawHeading({this.heading, this.accuracy, required this.isTrueNorth});

  /// Derajat dari utara; null atau negatif = tidak valid.
  final double? heading;

  /// Galat ± derajat; null = tidak diketahui.
  final double? accuracy;

  /// iOS mengirim utara sejati, Android utara magnetik (spec kompas, tasks/spec-locimap-port.md P1 §3).
  final bool isTrueNorth;
}

/// Sumber heading (spec kompas, tasks/spec-locimap-port.md P1 K1). [events] null = HP tanpa sensor kompas.
abstract class HeadingSource {
  Stream<RawHeading>? events();

  /// iOS tidak mengirim heading selama kompas belum terkalibrasi (spec §3).
  bool get silentWhenUncalibrated;
}

/// `flutter_compass` 0.8: iOS `CLHeading.trueHeading` (diam selama belum terkalibrasi), Android
/// rotation vector (utara magnetik, akurasi 15/30/45°).
class FlutterCompassHeadingSource implements HeadingSource {
  const FlutterCompassHeadingSource();

  @override
  bool get silentWhenUncalibrated => Platform.isIOS;

  @override
  Stream<RawHeading>? events() {
    final stream = FlutterCompass.events;
    if (stream == null) return null;
    final isTrue = Platform.isIOS;
    return stream.map((e) => RawHeading(heading: e.heading, accuracy: e.accuracy, isTrueNorth: isTrue));
  }
}
