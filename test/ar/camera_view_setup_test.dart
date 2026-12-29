import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/ar/camera_view_setup.dart';
import 'package:geoform_app/services/ar/ar_platform.dart';
import 'package:geoform_app/services/ar/ar_support.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late String availability;
  late List<String> calls;
  Object Function() install = () => false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    availability = 'needsInstall';
    calls = [];
    install = () => false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel(ArPlatform.channelName), (c) async {
      calls.add(c.method);
      if (c.method == 'availability') return availability;
      final r = install();
      if (r is PlatformException) throw r;
      return r;
    });
  });

  Future<void> show(WidgetTester t, Widget child) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [child]))));
    await t.pumpAndSettle();
  }

  Future<void> comeBack(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
  }

  testWidgets('beranda menawarkan penyiapan hanya bila ARCore perlu dipasang', (t) async {
    for (final (answer, shown) in [
      ('needsInstall', true),
      ('supported', false),
      ('unsupported', false),
      ('unknown', false),
    ]) {
      availability = answer;
      await show(t, CameraViewSetupCard(key: ValueKey(answer)));
      expect(find.text('Set up'), shown ? findsOneWidget : findsNothing, reason: answer);
    }
  });

  testWidgets('kartu hilang setelah terpasang, dan tombol peta tersedia saat offline', (t) async {
    await show(t, const CameraViewSetupCard());
    await t.tap(find.text('Set up'));
    await t.pumpAndSettle();
    expect(calls, contains('requestInstall'));
    expect(find.text('Set up'), findsOneWidget, reason: 'pemasangan belum selesai');
    availability = 'supported';
    await comeBack(t);
    expect(find.text('Set up'), findsNothing);
    expect(find.text('Camera view is ready. It works without internet.'), findsOneWidget);
    availability = 'unknown';
    expect(await ArSupport.check(), isTrue);
  });

  testWidgets('"Not now" tidak ditanyakan lagi di beranda', (t) async {
    await show(t, const CameraViewSetupCard());
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(find.text('Set up'), findsNothing);
    await show(t, const CameraViewSetupCard(key: ValueKey('again')));
    expect(find.text('Set up'), findsNothing);
  });

  testWidgets('tanpa internet diberi tahu cara melanjutkan', (t) async {
    install = () => PlatformException(code: 'installFailed');
    await show(t, const CameraViewSetupCard());
    await t.tap(find.text('Set up'));
    await t.pumpAndSettle();
    expect(find.text('Connect to the internet, then try again.'), findsOneWidget);
    expect(find.text('Set up'), findsOneWidget);
  });

  testWidgets('menolak di Google Play bukan galat', (t) async {
    install = () => PlatformException(code: 'installDeclined');
    await show(t, const CameraViewSetupCard());
    await t.tap(find.text('Set up'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('Settings menampilkan status dan tetap bisa menyiapkan setelah "Not now"', (t) async {
    SharedPreferences.setMockInitialValues({CameraViewSetupCard.dismissedKey: true});
    for (final (answer, text) in [
      ('needsInstall', 'Install Google Play Services for AR once. Needs internet.'),
      ('supported', 'Ready. Works without internet.'),
      ('unsupported', 'This phone does not support Camera view.'),
      ('unknown', 'Could not check this phone. Check your internet, then tap to try again.'),
    ]) {
      availability = answer;
      await show(t, CameraViewSetupRow(key: ValueKey(answer)));
      expect(find.text(text), findsOneWidget, reason: answer);
    }
    availability = 'needsInstall';
    await show(t, const CameraViewSetupRow(key: ValueKey('tap')));
    await t.tap(find.text('Set up Camera view'));
    await t.pumpAndSettle();
    expect(calls, contains('requestInstall'));
  });

  testWidgets('kartu muat di layar kecil dengan teks besar', (t) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(2)),
            child: Scaffold(body: ListView(children: const [CameraViewSetupCard()])))));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
