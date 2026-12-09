import 'dart:async';

import 'package:geoform_app/screens/compass/compass_screen.dart';
import 'package:geoform_app/services/compass/heading_source.dart';
import 'package:geoform_app/services/compass/motion_source.dart';
import 'package:geoform_app/services/compass/position_readout.dart';

class FakeHeadingSource implements HeadingSource {
  FakeHeadingSource({this.available = true, this.isTrueNorth = false, bool? silent})
      : silentWhenUncalibrated = silent ?? isTrueNorth;
  final bool available;
  final bool isTrueNorth;
  @override
  final bool silentWhenUncalibrated;
  final controller = StreamController<RawHeading>.broadcast();
  int listens = 0;

  bool get hasListener => controller.hasListener;

  @override
  Stream<RawHeading>? events() {
    if (!available) return null;
    listens++;
    return controller.stream;
  }

  void emit(double? heading, {double? accuracy = 15}) =>
      controller.add(RawHeading(heading: heading, accuracy: accuracy, isTrueNorth: isTrueNorth));
}

class FakeAwake implements ScreenAwake {
  FakeAwake({this.on = false});
  bool on;
  final calls = <bool>[];
  @override
  Future<bool> isOn() async => on;
  @override
  Future<void> set(bool value) async {
    calls.add(value);
    on = value;
  }
}

class FakePositionSource implements PositionSource {
  final phoneCtl = StreamController<PositionFix>.broadcast();
  final rtkCtl = StreamController<PositionFix>.broadcast();

  @override
  Stream<PositionFix> phone() => phoneCtl.stream;
  @override
  Stream<PositionFix> rtk() => rtkCtl.stream;
}

PositionFix fix({
  double lat = -6.301483,
  double lon = 106.731317,
  DateTime? time,
  FixSource source = FixSource.phone,
  double? speedMps = 1,
  double? altitude = 31,
  double? hor = 9.3,
  double? ver = 30,
  int? floor,
  bool mocked = false,
}) =>
    PositionFix(
      latitude: lat,
      longitude: lon,
      time: time ?? DateTime.now(),
      source: source,
      speedMps: speedMps,
      altitude: altitude,
      horizontalAccuracy: hor,
      verticalAccuracy: ver,
      floor: floor,
      isMocked: mocked,
    );

class FakeMotionSource implements MotionSource {
  final magCtl = StreamController<Vec3>.broadcast();
  final accCtl = StreamController<Vec3>.broadcast();
  final baroCtl = StreamController<double>.broadcast();

  bool get hasListeners => magCtl.hasListener || accCtl.hasListener || baroCtl.hasListener;

  @override
  Stream<Vec3> magnetometer() => magCtl.stream;
  @override
  Stream<Vec3> accelerometer() => accCtl.stream;
  @override
  Stream<double> barometer() => baroCtl.stream;
}
