import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../../models/geo_data_model.dart';
import '../location_service_v2.dart';

/// Asal posisi kompas: GPS HP, Emlid, atau Phone RTK (mengikuti Location Provider).
enum FixSource {
  phone('Phone GPS'),
  emlid('Emlid'),
  phoneRtk('Phone RTK');

  const FixSource(this.label);
  final String label;
}

/// Sumber RTK untuk provider aktif; null = provider GPS HP biasa.
FixSource? rtkSourceFor(LocationProvider provider) => switch (provider) {
      LocationProvider.emlid => FixSource.emlid,
      LocationProvider.rawGnss => FixSource.phoneRtk,
      LocationProvider.phone => null,
    };

/// Satu posisi untuk kompas (spec kompas, tasks/spec-locimap-port.md P1 K2). Semua nilai yang tidak tersedia atau tidak
/// valid sudah null (= NA) di sini, jadi tampilan tidak perlu tahu aturan tiap platform.
class PositionFix {
  const PositionFix({
    required this.latitude,
    required this.longitude,
    required this.time,
    required this.source,
    this.speedMps,
    this.altitude,
    this.horizontalAccuracy,
    this.verticalAccuracy,
    this.floor,
    this.isMocked = false,
    this.fixQuality,
  });

  final double latitude;
  final double longitude;
  final DateTime time;
  final FixSource source;
  final double? speedMps;
  final double? altitude;
  final double? horizontalAccuracy;
  final double? verticalAccuracy;
  final int? floor;
  final bool isMocked;

  /// Kualitas fix RTK (`fix`, `float`, …); null untuk GPS HP.
  final String? fixQuality;

  /// GPS HP. iOS memberi speed negatif bila tidak valid; akurasi 0 atau negatif = tidak diketahui;
  /// ketinggian 0 tanpa akurasi vertikal = Android tanpa ketinggian.
  factory PositionFix.fromPosition(Position p) {
    final verAcc = positiveOrNull(p.altitudeAccuracy);
    return PositionFix(
      latitude: p.latitude,
      longitude: p.longitude,
      time: p.timestamp,
      source: FixSource.phone,
      speedMps: (p.speed.isNaN || p.speed < 0) ? null : p.speed,
      altitude: (p.altitude.isNaN || (p.altitude == 0 && verAcc == null)) ? null : p.altitude,
      horizontalAccuracy: positiveOrNull(p.accuracy),
      verticalAccuracy: verAcc,
      floor: p.floor,
      isMocked: p.isMocked,
    );
  }

  /// Emlid atau Phone RTK: kecepatan di [GeoPoint] dalam km/jam; tanpa akurasi vertikal dan lantai.
  factory PositionFix.fromRtk(GeoPoint g, FixSource source) => PositionFix(
        latitude: g.latitude,
        longitude: g.longitude,
        time: g.timestamp,
        source: source,
        speedMps: (g.speed == null || g.speed! < 0) ? null : g.speed! / 3.6,
        altitude: g.altitude,
        horizontalAccuracy: positiveOrNull(g.accuracy),
        fixQuality: g.fixQuality,
      );

  Duration age(DateTime now) => now.difference(time);
}

double? positiveOrNull(double? v) => (v == null || v.isNaN || v <= 0) ? null : v;

/// Fix terbaru dari sumber RTK (Emlid/Phone RTK) diutamakan selama masih segar; selain itu GPS HP.
PositionFix? pickFix({PositionFix? phone, PositionFix? rtk, required DateTime now,
    Duration rtkFresh = const Duration(seconds: 5)}) {
  if (rtk != null && rtk.age(now) <= rtkFresh) return rtk;
  return phone ?? rtk;
}

/// Sumber posisi (K2). Stream boleh mengirim error ([PositionProblem]) bila izin ditolak.
abstract class PositionSource {
  Stream<PositionFix> phone();
  /// Titik dari provider RTK aktif; kosong bila provider = GPS HP.
  Stream<PositionFix> rtk();
}

class PositionProblem implements Exception {
  const PositionProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

class DevicePositionSource implements PositionSource {
  const DevicePositionSource();

  @override
  Stream<PositionFix> phone() async* {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const PositionProblem('Turn on location to see your position');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      throw const PositionProblem('Allow location access to see your position');
    }
    yield* Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, distanceFilter: 0),
    ).map(PositionFix.fromPosition);
  }

  @override
  Stream<PositionFix> rtk() {
    final svc = LocationServiceV2();
    final source = rtkSourceFor(svc.currentProvider);
    if (source == null) return const Stream.empty();
    final points = source == FixSource.phoneRtk ? svc.phoneRtk.points : svc.emlidLocationStream;
    return points.map((g) => PositionFix.fromRtk(g, source));
  }
}
