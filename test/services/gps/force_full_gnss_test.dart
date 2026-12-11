import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/force_full_gnss.dart';

// Petunjuk jelas bila Developer options atau "Force full GNSS measurements"
// belum aktif (Phone RTK butuh carrier phase kontinu).

void main() {
  test('both on: no guide', () {
    const s = DeveloperGnssStatus(developerOptions: true, forceFullGnss: true);
    expect(forceFullGnssGuide(s, api: 29), isNull);
  });

  test('developer options off: unlock them first, then turn the switch on', () {
    const s = DeveloperGnssStatus(developerOptions: false, forceFullGnss: false);
    final g = forceFullGnssGuide(s, api: 33)!;
    expect(g.action, GuideAction.openAboutPhone);
    expect(g.title, contains('Developer options'));
    expect(g.steps.first, contains('About phone'));
    expect(g.steps.any((x) => x.contains('Build number') && x.contains('7')), isTrue);
    expect(g.steps.any((x) => x.contains('Force full GNSS measurements')), isTrue);
    expect(g.steps.last, contains('Check again'));
  });

  test('developer options on but the switch off: open Developer options', () {
    const s = DeveloperGnssStatus(developerOptions: true, forceFullGnss: false);
    final g = forceFullGnssGuide(s, api: 33)!;
    expect(g.action, GuideAction.openDeveloperOptions);
    expect(g.title, contains('Force full GNSS'));
    expect(g.steps.join(' '), isNot(contains('Build number')));
    expect(g.steps.join(' '), contains('Force full GNSS measurements'));
  });

  test('Android 9–11 needs it; newer Android only benefits from it', () {
    const s = DeveloperGnssStatus(developerOptions: true, forceFullGnss: false);
    expect(forceFullGnssGuide(s, api: 29)!.required, isTrue);
    expect(forceFullGnssGuide(s, api: 33)!.required, isFalse);
  });

  test('a switch the phone does not let us read: ask the user to check it', () {
    const s = DeveloperGnssStatus(developerOptions: true, forceFullGnss: null);
    final g = forceFullGnssGuide(s, api: 34)!;
    expect(g.action, GuideAction.openDeveloperOptions);
    expect(g.unknown, isTrue);
    expect(g.title, contains('Check'));
  });

  test('turn-on button only when the app is allowed to change the setting', () {
    final plain = DeveloperGnssStatus.fromMap(
        {'developerOptions': true, 'forceFullGnss': false});
    final granted = DeveloperGnssStatus.fromMap(
        {'developerOptions': true, 'forceFullGnss': false, 'canWrite': true});
    expect(forceFullGnssGuide(plain, api: 30)!.canTurnOn, isFalse);
    expect(forceFullGnssGuide(granted, api: 30)!.canTurnOn, isTrue);
  });

  test('status from the native map', () {
    expect(DeveloperGnssStatus.fromMap({'developerOptions': true, 'forceFullGnss': false}),
        const DeveloperGnssStatus(developerOptions: true, forceFullGnss: false));
    expect(DeveloperGnssStatus.fromMap({'developerOptions': false}).forceFullGnss, isNull);
  });
}
