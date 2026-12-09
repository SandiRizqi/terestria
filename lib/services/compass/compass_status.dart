import 'compass_state.dart';

/// Batas kalibrasi (spec kompas, tasks/spec-locimap-port.md P1 K1).
const iosSilenceLimit = Duration(seconds: 3);
const iosAccuracyLimit = 30.0;
const androidAccuracyLimit = 45.0;

/// Kuat medan bumi yang wajar tanpa posisi (µT), dan simpangan yang dianggap gangguan.
const fieldMinUt = 25.0, fieldMaxUt = 65.0, interferenceRatio = 0.25;

/// Status kompas dari pembacaan terakhir. [silentWhenUncalibrated]: iOS tidak mengirim heading
/// selama belum terkalibrasi; Android tetap mengirim dengan akurasi rendah atau tidak diketahui.
CompassStatus compassStatus({
  required bool available,
  required bool silentWhenUncalibrated,
  required DateTime now,
  required DateTime startedAt,
  DateTime? lastHeadingAt,
  double? accuracy,
  double? fieldUt,
  double? expectedUt,
}) {
  if (!available) return CompassStatus.unavailable;
  if (silentWhenUncalibrated) {
    final since = lastHeadingAt ?? startedAt;
    if (now.difference(since) > iosSilenceLimit) return CompassStatus.needsCalibration;
    if (accuracy != null && accuracy > iosAccuracyLimit) return CompassStatus.needsCalibration;
  } else if (lastHeadingAt != null && (accuracy == null || accuracy >= androidAccuracyLimit)) {
    return CompassStatus.needsCalibration;
  }
  if (fieldUt != null && isInterference(fieldUt, expectedUt: expectedUt)) return CompassStatus.interference;
  return CompassStatus.ok;
}

/// Kuat medan terukur menyimpang > 25% dari WMM di posisi itu, atau di luar 25–65 µT tanpa posisi.
bool isInterference(double fieldUt, {double? expectedUt}) {
  if (expectedUt != null && expectedUt > 0) {
    return (fieldUt - expectedUt).abs() / expectedUt > interferenceRatio;
  }
  return fieldUt < fieldMinUt || fieldUt > fieldMaxUt;
}
