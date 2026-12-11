import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/widgets/gnss/phone_rtk_reminder.dart';

void main() {
  Future<int> leaveMap(WidgetTester t,
      {required bool running, required bool tracking}) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var off = 0;
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => remindPhoneRtkStillOn(context,
                        running: running,
                        tracking: tracking,
                        onTurnOff: () async => off++),
                    child: const Text('keluar peta'))))));
    await t.tap(find.text('keluar peta'));
    await t.pumpAndSettle();
    if (find.text('Turn off').evaluate().isNotEmpty) {
      await t.tap(find.text('Turn off'));
      await t.pumpAndSettle();
    }
    expect(t.takeException(), isNull);
    return off;
  }

  testWidgets('menyala tanpa tracking → peringatan dengan Turn off', (t) async {
    expect(await leaveMap(t, running: true, tracking: false), 1);
  });
  testWidgets('sedang tracking → diam', (t) async {
    expect(await leaveMap(t, running: true, tracking: true), 0);
  });
  testWidgets('sudah mati → diam', (t) async {
    expect(await leaveMap(t, running: false, tracking: false), 0);
  });
}
