import 'motion_source.dart';
import 'position_readout.dart';

/// Acuan utara yang dipilih user.
enum NorthReference { trueNorth, magnetic }

/// Kondisi kompas untuk banner (spec kompas, tasks/spec-locimap-port.md P1 K1, K3).
enum CompassStatus { ok, needsCalibration, interference, unavailable }

/// Semua nilai yang digambar panel kompas. Null = NA.
class CompassState {
  const CompassState({
    this.magnetic,
    this.trueHeading,
    this.accuracy,
    this.status = CompassStatus.ok,
    this.north = NorthReference.trueNorth,
    this.position,
    this.positionProblem,
    this.declination,
    this.pressureHpa,
    this.altitude,
    this.altitudeFromBarometer = false,
    this.gravity,
    this.hasAccelerometer = true,
  });

  /// Vektor gravitasi yang dihaluskan (K6); null sampai ada data.
  final Vec3? gravity;

  /// False bila HP tidak punya accelerometer (tab Tilt disembunyikan).
  final bool hasAccelerometer;

  /// Deklinasi magnet (derajat, timur positif) di posisi saat ini (T4).
  final double? declination;

  /// Tekanan udara (T6).
  final double? pressureHpa;

  /// Ketinggian dari barometer yang dikoreksi ke GPS (T6); null = pakai ketinggian GPS.
  final double? altitude;
  final bool altitudeFromBarometer;

  /// Posisi terbaru (Emlid/Phone RTK bila segar, selain itu GPS HP); null = belum ada fix.
  final PositionFix? position;

  /// Alasan posisi tidak ada (izin, layanan lokasi mati).
  final String? positionProblem;

  /// Azimuth terhadap utara magnetik, 0–360.
  final double? magnetic;

  /// Azimuth terhadap utara sejati, 0–360.
  final double? trueHeading;

  /// Galat ± derajat.
  final double? accuracy;
  final CompassStatus status;

  /// Pilihan user; yang tampil bisa berbeda bila nilainya belum ada (lihat [azimuthReference]).
  final NorthReference north;

  /// Acuan yang benar-benar dipakai: pilihan user bila tersedia, selain itu yang lain.
  NorthReference? get azimuthReference {
    final preferred = north == NorthReference.trueNorth ? trueHeading : magnetic;
    if (preferred != null) return north;
    if (trueHeading != null) return NorthReference.trueNorth;
    if (magnetic != null) return NorthReference.magnetic;
    return null;
  }

  double? get azimuth => switch (azimuthReference) {
        NorthReference.trueNorth => trueHeading,
        NorthReference.magnetic => magnetic,
        null => null,
      };

  CompassState copyWith({
    double? Function()? magnetic,
    double? Function()? trueHeading,
    double? Function()? accuracy,
    CompassStatus? status,
    NorthReference? north,
    PositionFix? Function()? position,
    String? Function()? positionProblem,
    double? Function()? declination,
    double? Function()? pressureHpa,
    double? Function()? altitude,
    bool? altitudeFromBarometer,
    Vec3? Function()? gravity,
    bool? hasAccelerometer,
  }) =>
      CompassState(
        magnetic: magnetic == null ? this.magnetic : magnetic(),
        trueHeading: trueHeading == null ? this.trueHeading : trueHeading(),
        accuracy: accuracy == null ? this.accuracy : accuracy(),
        status: status ?? this.status,
        north: north ?? this.north,
        position: position == null ? this.position : position(),
        positionProblem: positionProblem == null ? this.positionProblem : positionProblem(),
        declination: declination == null ? this.declination : declination(),
        pressureHpa: pressureHpa == null ? this.pressureHpa : pressureHpa(),
        altitude: altitude == null ? this.altitude : altitude(),
        altitudeFromBarometer: altitudeFromBarometer ?? this.altitudeFromBarometer,
        gravity: gravity == null ? this.gravity : gravity(),
        hasAccelerometer: hasAccelerometer ?? this.hasAccelerometer,
      );
}
