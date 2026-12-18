import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/phone_rtk_controller.dart';
import 'package:geoform_app/services/gps/rtk_solution.dart';
import 'package:geoform_app/widgets/gnss/phone_rtk_label.dart';

void main() {
  String text(PhoneRtkStatus st, {bool streaming = false, String? quality}) =>
      phoneRtkLabel(st, streaming: streaming, quality: quality).text;
  const running = PhoneRtkStatus(state: PhoneRtkState.running);

  test('posisi RTK mengalir → kualitasnya', () {
    expect(text(running, streaming: true, quality: 'float'), 'Phone RTK FLOAT');
    expect(text(running, streaming: true, quality: 'fix'), 'Phone RTK FIX');
  });

  test('posisi dari GPS HP tidak pernah disebut hasil RTK', () {
    // Titik GPS HP membawa kualitas "autonomous".
    for (final st in const [
      PhoneRtkStatus(),
      PhoneRtkStatus(needsAccount: true),
      PhoneRtkStatus(state: PhoneRtkState.starting),
      PhoneRtkStatus(state: PhoneRtkState.error),
      PhoneRtkStatus(state: PhoneRtkState.running, noCorrections: true),
      PhoneRtkStatus(state: PhoneRtkState.running, phoneGap: 80),
      PhoneRtkStatus(state: PhoneRtkState.running, phoneBetter: true),
      running,
    ]) {
      expect(text(st, quality: 'autonomous'), isNot(contains('AUTONOMOUS')));
    }
  });

  test('RTK tanpa posisi tetap disebut menunggu walau GPS HP yang dipilih', () {
    final st = PhoneRtkStatus(
        state: PhoneRtkState.running,
        phoneBetter: true,
        last: RtkSolution(
            time: DateTime(2026), q: 0, lat: 0, lon: 0, h: 0, sdn: 0, sde: 0));
    expect(text(st), 'RTK waiting…');
  });

  test('sebab tiap keadaan dapat dibedakan dan pendek', () {
    final all = [
      text(const PhoneRtkStatus()),
      text(const PhoneRtkStatus(needsAccount: true)),
      text(const PhoneRtkStatus(state: PhoneRtkState.starting)),
      text(const PhoneRtkStatus(state: PhoneRtkState.error)),
      text(const PhoneRtkStatus(
          state: PhoneRtkState.running, noCorrections: true)),
      text(const PhoneRtkStatus(state: PhoneRtkState.running, phoneGap: 80)),
      text(const PhoneRtkStatus(state: PhoneRtkState.running, phoneBetter: true)),
      text(running),
    ];
    expect(all, [
      'Phone RTK OFF',
      'RTK: sign in',
      'RTK connecting…',
      'RTK error',
      'RTK no data',
      'RTK unreliable',
      'Using phone GPS',
      'RTK waiting…',
    ]);
  });
}
