import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/ar/camera_view_gate.dart';
import 'package:geoform_app/screens/settings/ar_core_notice.dart';
import 'package:geoform_app/services/ar/ar_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({CameraViewGate.introKey: true}));

  Future<void> open(WidgetTester t, Widget page) async {
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => page)),
                child: const Text('Open')))));
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
  }

  testWidgets('HP tanpa AR mendapat penjelasan dan bisa kembali', (t) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel(ArPlatform.channelName), (c) async => 'unsupported');
    await open(t, CameraViewGate(builder: (_) => const Text('Camera')));
    expect(find.text('Camera view does not work on this phone'), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('penjelasan hanya muncul pertama kali, sebelum kamera diminta', (t) async {
    SharedPreferences.setMockInitialValues({});
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(ArPlatform.channelName), (c) async {
      calls.add(c.method);
      return 'unsupported';
    });
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await open(t, CameraViewGate(builder: (_) => const Text('Camera')));
    expect(find.text('Look around while walking'), findsOneWidget);
    expect(calls, isEmpty);
    await t.ensureVisible(find.text('Open camera'));
    await t.tap(find.text('Open camera'));
    await t.pumpAndSettle();
    expect(calls, ['availability']);
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(find.text('Open camera'), findsNothing);
  });

  testWidgets('pernyataan ARCore dengan dua tautannya', (t) async {
    final opened = <Uri>[];
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ArCoreNotice(openUrl: (u) async {
      opened.add(u);
      return true;
    }))));
    expect(find.textContaining('runs on Google Play Services for AR (ARCore)'), findsOneWidget);
    await t.tap(find.text('Google Play Services for AR'));
    await t.tap(find.text('Google Privacy Policy'));
    expect(opened, [ArCoreNotice.playServices, ArCoreNotice.privacy]);
  });
}
