import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/navigation/navigation_screen.dart';
import 'package:geoform_app/screens/notifications/notification_map_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/sqlite_db.dart';

const _following = 'Following your location (tap to stop)';
const _compass = MethodChannel('hemanthraj/flutter_compass');
const _permissions = MethodChannel('flutter.baseflow.com/permissions/methods');

String _geoJson(String features) => '{"type":"FeatureCollection","features":[$features]}';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(_compass, (_) async => null);
    m.setMockMethodCallHandler(
        _permissions,
        (c) async => c.method == 'requestPermissions'
            ? {for (final p in c.arguments as List) p: 0}
            : 0);
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(useTestSqlite);
    await tester.pumpWidget(MaterialApp(home: screen));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }

  testWidgets('navigasi mengikuti posisi sejak dibuka, berhenti saat digeser', (tester) async {
    await open(tester, const NavigationScreen());
    expect(find.byTooltip(_following), findsOneWidget);
    await tester.dragFrom(const Offset(150, 450), const Offset(-60, 0));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byTooltip('My location'), findsOneWidget);
    await close(tester);
  });

  testWidgets('peta notifikasi tanpa geometri mengikuti posisi', (tester) async {
    await open(tester, NotificationMapScreen(geoJsonData: _geoJson(''), title: 'A'));
    expect(find.byTooltip(_following), findsOneWidget);
    await close(tester);
  });

  testWidgets('peta notifikasi dengan geometri tetap di geometri itu', (tester) async {
    await open(
        tester,
        NotificationMapScreen(
            geoJsonData: _geoJson('{"type":"Feature","properties":{},"geometry":'
                '{"type":"Point","coordinates":[117.2,1.9]}}'),
            title: 'A'));
    expect(find.byTooltip('My location'), findsOneWidget);
    await close(tester);
  });
}
