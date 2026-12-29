import 'ar_frame.dart';

enum ArStatusKind { move, light, gps, compass, route, safety, battery }

/// Satu pesan di Camera view: apa yang terjadi dan apa yang bisa dilakukan user (spec §6).
typedef ArStatus = ({ArStatusKind kind, String text});

const _gpsMaxAge = Duration(seconds: 10);
const arDrivingKmh = 15.0;

/// Pesan yang paling menghalangi, atau null bila semuanya baik.
ArStatus? arStatus({
  required DateTime now,
  ArTracking? tracking,
  ArTrackingIssue? issue,
  DateTime? gpsAt,
  double? gpsAccuracy,
  bool headingKnown = true,
  double? compassAccuracy,
  bool headingFromWalking = false,
  bool calculating = false,
  double? metersFromRoute,
  bool justOpened = false,
  bool openForLong = false,
}) {
  if (tracking == null || issue == ArTrackingIssue.initializing) {
    return (kind: ArStatusKind.move, text: 'Move your phone slowly to start');
  }
  if (tracking != ArTracking.normal) {
    return switch (issue) {
      ArTrackingIssue.light => (kind: ArStatusKind.light, text: 'Not enough light for the camera'),
      ArTrackingIssue.motion => (kind: ArStatusKind.move, text: 'Move your phone more slowly'),
      _ => (kind: ArStatusKind.move, text: 'Tracking lost. Point at the ground ahead'),
    };
  }
  if (gpsAt == null || now.difference(gpsAt) > _gpsMaxAge) {
    return (kind: ArStatusKind.gps, text: 'Waiting for GPS');
  }
  if (calculating) return (kind: ArStatusKind.route, text: 'Finding a new route');
  if (!headingKnown) return (kind: ArStatusKind.compass, text: 'Waiting for the compass');
  if (!headingFromWalking && compassAccuracy != null && compassAccuracy >= 30) {
    return (kind: ArStatusKind.compass, text: 'Calibrate the compass: move the phone in a figure 8');
  }
  if (gpsAccuracy != null && gpsAccuracy > 15) {
    return (kind: ArStatusKind.gps, text: 'Low GPS accuracy, ±${gpsAccuracy.round()} m. Positions may be off');
  }
  if (metersFromRoute != null) {
    return (kind: ArStatusKind.route, text: 'You are ${metersFromRoute.round()} m from the route');
  }
  if (justOpened) return (kind: ArStatusKind.safety, text: 'Look around while walking');
  if (openForLong) return (kind: ArStatusKind.battery, text: 'Camera view uses more battery. Close it when you can');
  return null;
}

/// True setelah kecepatan di atas [arDrivingKmh] selama 3 detik: Camera view hanya untuk berjalan kaki.
class DrivingGuard {
  DateTime? _since;

  bool add(double? kmh, DateTime at) {
    if (kmh == null || kmh <= arDrivingKmh) {
      _since = null;
      return false;
    }
    return at.difference(_since ??= at) >= const Duration(seconds: 3);
  }
}
