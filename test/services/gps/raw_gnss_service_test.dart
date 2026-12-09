import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/raw_gnss_capability.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(RawGnssService.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('checkEligibility memanggil capabilities dengan durasi probe', () async {
    MethodCall? seen;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seen = call;
      return {
        'api': 33,
        'hasRawMeasurements': true,
        'hasCarrierPhase': true,
        'adrValidRatio': 0.8,
        'hasL5': true,
        'constellations': ['GPS', 'GAL'],
        'epochs': 9,
      };
    });
    final svc = RawGnssService(isAndroid: true);
    final r = await svc.checkEligibility(probeSeconds: 7);
    expect(seen?.method, 'capabilities');
    expect(seen?.arguments, {'seconds': 7});
    expect(r.eligibility.eligible, isTrue);
    expect(r.capabilities.constellations, ['GPS', 'GAL']);
    expect(svc.lastCheck?.capabilities, same(r.capabilities));
    expect(svc.lastCheck?.eligibility.eligible, isTrue);
  });

  test('lastCheck dinilai ulang dengan minimum satelit terbaru', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => {
          'api': 34,
          'hasRawMeasurements': true,
          'hasCarrierPhase': true,
          'adrValidRatio': 0.3,
          'adrSats': 8,
          'hasL5': false,
          'epochs': 15,
        });
    var min = 5;
    final svc = RawGnssService(isAndroid: true)..minSatsProvider = () => min;
    expect((await svc.checkEligibility()).eligibility.eligible, isTrue);
    min = 10;
    expect(svc.lastCheck!.eligibility.eligible, isFalse);
  });

  test('bukan Android → tidak memanggil native, langsung not_android',
      () async {
    var called = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      called = true;
      return null;
    });
    final r = await RawGnssService(isAndroid: false).checkEligibility();
    expect(called, isFalse);
    expect(r.eligibility.blocker, RawGnssBlocker.notAndroid);
  });

  test('error native diteruskan sebagai RawGnssException dengan kode', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'PERMISSION', message: 'no fine location');
    });
    expect(
      () => RawGnssService(isAndroid: true).checkEligibility(),
      throwsA(isA<RawGnssException>()
          .having((e) => e.code, 'code', 'PERMISSION')),
    );
  });

  test('satellites() memetakan event ke GnssSnapshot', () async {
    const events = EventChannel(RawGnssService.satellitesChannelName);
    messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(onListen: (args, sink) {
          sink.success({
            't': 1000,
            'sats': [
              {'sys': 'GPS', 'prn': 7, 'az': 10, 'el': 20, 'used': true}
            ]
          });
          sink.endOfStream();
        }));
    final snaps = await RawGnssService(isAndroid: true).satellites().toList();
    expect(snaps.single.satellites.single.key, 'GPS7');
    messenger.setMockStreamHandler(events, null);
  });

  test('satellites() kosong di non-Android', () async {
    expect(await RawGnssService(isAndroid: false).satellites().toList(),
        isEmpty);
  });

  test('rtkVersion membaca versi RTKLIB dari native', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'rtkVersion');
      return {'version': 'RTKLIB demo5 b34L'};
    });
    expect(await RawGnssService(isAndroid: true).rtkVersion(), 'RTKLIB demo5 b34L');
  });
}
