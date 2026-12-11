import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/force_full_gnss.dart';
import 'package:geoform_app/widgets/gnss/force_full_gnss_card.dart';

void main() {
  Future<List<GuideAction>> pump(WidgetTester tester,
      List<DeveloperGnssStatus> statuses, {int api = 30}) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <GuideAction>[];
    var call = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ForceFullGnssCard(
            load: () async =>
                (status: statuses[call < statuses.length ? call++ : statuses.length - 1], api: api),
            open: (a) async {
              opened.add(a);
              return true;
            },
          ),
        ),
      ),
    ));
    await tester.pump();
    return opened;
  }

  testWidgets('developer options off: numbered steps and a button to About phone',
      (tester) async {
    final opened = await pump(tester,
        [const DeveloperGnssStatus(developerOptions: false, forceFullGnss: false)]);

    expect(find.text('Turn on Developer options and Force full GNSS'), findsOneWidget);
    expect(find.textContaining('Build number'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    await tester.tap(find.text('Open About phone'));
    expect(opened, [GuideAction.openAboutPhone]);
  });

  testWidgets('on, Android 9-11: says it is on, why, and where to turn it off',
      (tester) async {
    final opened = await pump(tester,
        [const DeveloperGnssStatus(developerOptions: true, forceFullGnss: true)]);
    expect(find.text('Force full GNSS measurements is on'), findsOneWidget);
    expect(find.textContaining('Phone RTK needs it'), findsOneWidget);
    await tester.tap(find.text('Turn off in Developer options'));
    expect(opened, [GuideAction.openDeveloperOptions]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on, Android 12+: not needed, can be turned off', (tester) async {
    await pump(tester,
        [const DeveloperGnssStatus(developerOptions: true, forceFullGnss: true)],
        api: 34);
    expect(find.textContaining('Not needed on this phone'), findsOneWidget);
    expect(find.text('Turn off in Developer options'), findsOneWidget);
  });

  testWidgets('off, Android 12+: short status, steps only when asked',
      (tester) async {
    await pump(tester,
        [const DeveloperGnssStatus(developerOptions: false, forceFullGnss: false)],
        api: 34);
    expect(find.text('Force full GNSS measurements is off'), findsOneWidget);
    expect(find.textContaining('Build number'), findsNothing);
    await tester.tap(find.text('How to turn it on'));
    await tester.pump();
    expect(find.textContaining('Build number'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unreadable, Android 12+: says so', (tester) async {
    await pump(tester,
        [const DeveloperGnssStatus(developerOptions: true, forceFullGnss: null)],
        api: 34);
    expect(find.text('Force full GNSS measurements: unknown'), findsOneWidget);
  });

  testWidgets('with the adb permission the setting can be turned on and off here',
      (tester) async {
    var on = false;
    final asked = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ForceFullGnssCard(
            load: () async => (
              status: DeveloperGnssStatus(
                  developerOptions: true, forceFullGnss: on, canWrite: true),
              api: 33
            ),
            setForceFullGnss: (v) async {
              asked.add(v);
              on = v;
              return {'success': true};
            },
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('Turn on now'));
    await tester.pumpAndSettle();
    expect(find.text('Force full GNSS measurements is on'), findsOneWidget);

    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();
    expect(asked, [true, false]);
    expect(find.text('Turn on now'), findsOneWidget);
  });

  testWidgets('coming back from Settings re-checks and hides the guide once the switch is on',
      (tester) async {
    await pump(tester, [
      const DeveloperGnssStatus(developerOptions: true, forceFullGnss: false),
      const DeveloperGnssStatus(developerOptions: true, forceFullGnss: true),
    ]);
    expect(find.text('Turn on Force full GNSS measurements'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('Turn on Force full GNSS measurements'), findsNothing);
  });
}
