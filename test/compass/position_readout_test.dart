import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/settings/app_settings.dart';
import 'package:geoform_app/services/compass/position_readout.dart';
import 'package:geoform_app/services/location_service_v2.dart' show LocationProvider;
import 'package:geoform_app/widgets/compass/compass_readouts.dart';
import 'package:geolocator/geolocator.dart';

import 'support/fakes.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K2: nilai yang tidak valid menjadi NA (null) sebelum ditampilkan.

Position _pos({double speed = 2, double accuracy = 9.3, double altitude = 31, double altAcc = 30, int? floor}) =>
    Position(
      latitude: -6.3,
      longitude: 106.7,
      timestamp: DateTime(2026, 11, 19, 22, 56),
      accuracy: accuracy,
      altitude: altitude,
      altitudeAccuracy: altAcc,
      heading: 0,
      headingAccuracy: 0,
      speed: speed,
      speedAccuracy: 0,
      floor: floor,
    );

void main() {
  test('phone fix keeps valid values', () {
    final f = PositionFix.fromPosition(_pos(floor: 3));
    expect(f.speedMps, 2);
    expect(f.horizontalAccuracy, 9.3);
    expect(f.verticalAccuracy, 30);
    expect(f.altitude, 31);
    expect(f.floor, 3);
    expect(f.source, FixSource.phone);
  });

  test('iOS negative speed, zero accuracy and Android altitude without accuracy are NA', () {
    final f = PositionFix.fromPosition(_pos(speed: -1, accuracy: 0, altitude: 0, altAcc: 0));
    expect(f.speedMps, isNull);
    expect(f.horizontalAccuracy, isNull);
    expect(f.verticalAccuracy, isNull);
    expect(f.altitude, isNull);
    expect(f.floor, isNull);
  });

  test('a stopped phone has speed 0, not NA', () {
    expect(PositionFix.fromPosition(_pos(speed: 0)).speedMps, 0);
  });

  test('Emlid speed comes in km/h and has no vertical accuracy', () {
    final f = PositionFix.fromRtk(
        GeoPoint(
            latitude: -6.3, longitude: 106.7, altitude: 12, accuracy: 0.02, speed: 3.6,
            timestamp: DateTime(2026), fixQuality: 'fix'),
        FixSource.emlid);
    expect(f.speedMps, closeTo(1, 1e-9));
    expect(f.verticalAccuracy, isNull);
    expect(f.source, FixSource.emlid);
    expect(f.fixQuality, 'fix');
  });

  test('Phone RTK keeps its source and fix quality', () {
    final f = PositionFix.fromRtk(
        GeoPoint(latitude: -6.3, longitude: 106.7, accuracy: 0.4, timestamp: DateTime(2026), fixQuality: 'float'),
        FixSource.phoneRtk);
    expect(f.source, FixSource.phoneRtk);
    expect(f.fixQuality, 'float');
    expect(f.source.label, 'Phone RTK');
  });

  test('the RTK source follows the location provider', () {
    expect(rtkSourceFor(LocationProvider.emlid), FixSource.emlid);
    expect(rtkSourceFor(LocationProvider.rawGnss), FixSource.phoneRtk);
    expect(rtkSourceFor(LocationProvider.phone), isNull);
    expect(FixSource.phone.label, 'Phone GPS');
    expect(FixSource.emlid.label, 'Emlid');
  });

  test('a fresh RTK fix wins over the phone, a stale one does not', () {
    final now = DateTime(2026, 11, 19, 12);
    final phone = fix(time: now);
    final rtk = fix(time: now.subtract(const Duration(seconds: 2)), source: FixSource.phoneRtk);
    expect(pickFix(phone: phone, rtk: rtk, now: now), same(rtk));
    final old = fix(time: now.subtract(const Duration(seconds: 30)), source: FixSource.emlid);
    expect(pickFix(phone: phone, rtk: old, now: now), same(phone));
    expect(pickFix(rtk: old, now: now), same(old));
    expect(pickFix(now: now), isNull);
  });

  test('speed and lengths follow the unit setting', () {
    expect(speedText(1, LengthUnit.meters), (value: '3.6', unit: 'km/h'));
    expect(speedText(1, LengthUnit.miles), (value: '2.2', unit: 'mph'));
    expect(speedText(null, LengthUnit.kilometers), (value: 'NA', unit: 'km/h'));
    expect(lengthText(30, LengthUnit.feet, decimals: 0), (value: '98', unit: 'ft'));
    expect(lengthText(9.3, LengthUnit.meters), (value: '9.3', unit: 'm'));
  });
}
