import 'dart:math' as math;
import 'dart:typed_data';

import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/route_result.dart';
import 'package:geoform_app/services/ar/ar_frame.dart';
import 'package:geoform_app/services/ar/ar_mesh.dart';
import 'package:geoform_app/services/ar/local_frame.dart';
import 'package:latlong2/latlong.dart';

final testFrame = LocalFrame(const LatLng(2.15, 117.47));

RoutePoint _at(double east, double north) {
  final p = testFrame.toLatLng(GroundPoint(east, north));
  return RoutePoint(p.latitude, p.longitude);
}

/// 50 m ke utara, belok kanan, lalu 100 m ke timur.
final testRoute = RouteResult(
  points: [_at(0, 0), _at(0, 50), _at(100, 50)],
  instructions: const [
    RouteInstruction(text: 'Continue', distance: 50, time: 0, sign: TurnSign.continueOnStreet, interval: 0),
    RouteInstruction(
        text: 'Turn right onto Jl. Kebun 4', distance: 100, time: 0, sign: TurnSign.turnRight, interval: 1),
    RouteInstruction(text: 'Arrive', distance: 0, time: 0, sign: TurnSign.finish, interval: 2),
  ],
  distance: 150,
  time: 0,
  ascend: 0,
  descend: 0,
);

GeoPoint gpsAt(double east, double north, {double accuracy = 4, double speed = 3, DateTime? at}) {
  final p = testFrame.toLatLng(GroundPoint(east, north));
  return GeoPoint(
      latitude: p.latitude,
      longitude: p.longitude,
      accuracy: accuracy,
      speed: speed,
      timestamp: at ?? DateTime.now());
}

/// Pesan native untuk kamera di pusat ruang AR yang menghadap [azimuth] (derajat dari -Z) dan mendatar.
Map<Object?, Object?> arFrameMap({double azimuth = 0, double pitch = 0, String tracking = 'normal', double aspect = 0.5}) {
  final a = azimuth * math.pi / 180, c = math.cos(a), s = math.sin(a);
  // Menunduk [pitch] derajat; hanya untuk azimuth 0.
  final cp = math.cos(pitch * math.pi / 180), sp = math.sin(pitch * math.pi / 180);
  final f = 1 / math.tan(30 * math.pi / 180);
  return {
    'tracking': tracking,
    'fps': 60.0,
    'planes': Float64List(0),
    'view': Float64List.fromList(pitch == 0
        ? [c, 0, -s, 0, 0, 1, 0, 0, s, 0, c, 0, 0, 0, 0, 1]
        : [1, 0, 0, 0, 0, cp, sp, 0, 0, -sp, cp, 0, 0, 0, 0, 1]),
    'projection': Float64List.fromList([f / aspect, 0, 0, 0, 0, f, 0, 0, 0, 0, -1, -1, 0, 0, -0.1, 0]),
  };
}

ArFrame arFrame({double azimuth = 0}) => ArFrame.fromMap(arFrameMap(azimuth: azimuth))!;
