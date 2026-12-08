import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';
import 'package:geoform_app/services/gps/rtk_solution.dart';

Map<String, Object?> event({int q = 1}) => {
      't': 1765188000000,
      'q': q,
      'lat': -6.123456789,
      'lon': 106.987654321,
      'h': 35.2,
      'sdn': 0.03,
      'sde': 0.04,
      'sdu': 0.08,
      'ns': 16,
      'age': 1.2,
      'ratio': 4.5,
      'gdop': 2.0,
      'pdop': 1.7,
      'hdop': 0.9,
      'vdop': 1.4,
      'baselineKm': 12.3,
      'nbase': 22,
      'base': {'mountpoint': 'CJKT', 'lat': -6.2, 'lon': 106.8, 'h': 40.0},
      'ntrip': {'state': 'streaming', 'bytes': 120000, 'message': ''},
      'rtcmBps': 512.0,
      'rtcmMsgs': [
        {'type': 1077, 'age': 0.4},
        {'type': 1019, 'age': 8.0},
      ],
      'baseSats': ['G05', 'E11'],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fromEvent membaca semua field', () {
    final s = RtkSolution.fromEvent(event())!;
    expect(s.qualityLabel, 'fix');
    expect(s.lat, -6.123456789);
    expect(s.horizontalAccuracy, closeTo(0.05, 1e-12));
    expect(s.base!.mountpoint, 'CJKT');
    expect(s.ntrip.state, 'streaming');
    expect(s.rtcmMsgs.map((m) => m.type), [1077, 1019]);
    expect(s.hasRtcmEphemeris, isTrue);
    expect(s.baseSats, {'G05', 'E11'});
  });

  test('label kualitas RTKLIB', () {
    expect(RtkSolution.fromEvent(event(q: 2))!.qualityLabel, 'float');
    expect(RtkSolution.fromEvent(event(q: 4))!.qualityLabel, 'dgps');
    expect(RtkSolution.fromEvent(event(q: 5))!.qualityLabel, 'autonomous');
    final none = RtkSolution.fromEvent(event(q: 0))!;
    expect(none.hasPosition, isFalse);
    expect(none.qualityLabel, 'none');
  });

  test('event rusak → null; field hilang → default aman', () {
    expect(RtkSolution.fromEvent('x'), isNull);
    final s = RtkSolution.fromEvent({'q': 5})!;
    expect(s.base, isNull);
    expect(s.ntrip.state, 'off');
    expect(s.hasRtcmEphemeris, isFalse);
  });

  test('startRtk mengirim konfigurasi caster', () async {
    const channel = MethodChannel(RawGnssService.channelName);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    MethodCall? seen;
    messenger.setMockMethodCallHandler(channel, (c) async {
      seen = c;
      return {'running': true};
    });
    await RawGnssService(isAndroid: true).startRtk(
        host: 'nrtk.big.go.id',
        port: 2001,
        mountpoint: 'CJKT',
        user: 'u',
        password: 'p');
    expect(seen!.method, 'startRtk');
    expect((seen!.arguments as Map)['port'], 2001);
    expect((seen!.arguments as Map)['elevationMaskDeg'], 15.0);
    messenger.setMockMethodCallHandler(channel, null);
  });
}
