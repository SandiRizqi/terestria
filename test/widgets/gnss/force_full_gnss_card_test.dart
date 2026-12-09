import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/gps/force_full_gnss.dart';
import 'package:geoform_app/widgets/gnss/force_full_gnss_card.dart';

void main() {
  Future<List<GuideAction>> pump(WidgetTester tester,
      List<DeveloperGnssStatus> statuses) async {
    final opened = <GuideAction>[];
    var call = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ForceFullGnssCard(
            load: () async =>
                (status: statuses[call < statuses.length ? call++ : statuses.length - 1], api: 30),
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

  testWidgets('everything on: nothing shown', (tester) async {
    await pump(tester, [const DeveloperGnssStatus(developerOptions: true, forceFullGnss: true)]);
    expect(find.byType(FilledButton), findsNothing);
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
