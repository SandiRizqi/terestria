import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/screens/data_collection/data_collection_screen.dart';
import 'package:geoform_app/screens/navigation/navigation_screen.dart';
import 'package:geoform_app/services/ar/ar_platform.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/sqlite_db.dart';

/// Tombol Camera view di layar Navigation dan peta pengumpulan data yang sungguhan.

const _permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
const _compass = MethodChannel('hemanthraj/flutter_compass');
const _ar = MethodChannel(ArPlatform.channelName);

final _project = Project(
  id: 'p1',
  name: 'Sensus Blok C',
  description: '',
  geometryType: GeometryType.point,
  formFields: [FormFieldModel(id: 'a', label: 'Plot', type: FieldType.text)],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  isSynced: true,
);

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late String availability;

  setUp(() {
    availability = 'supported';
    SharedPreferences.setMockInitialValues({'bg_location_rationale_declined': true});
    messenger.setMockMethodCallHandler(_compass, (_) async => null);
    messenger.setMockMethodCallHandler(_ar, (_) async => availability);
    messenger.setMockMethodCallHandler(
        _permissions,
        (c) async =>
            c.method == 'requestPermissions' ? {for (final p in c.arguments as List) p: 0} : 0);
  });
  tearDown(() {
    for (final c in [_compass, _ar, _permissions]) {
      messenger.setMockMethodCallHandler(c, null);
    }
  });

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(useTestSqlite);
    await tester.pumpWidget(MaterialApp(home: screen));
    // Peta pengumpulan data menunggu GPS paling lama 12 detik; di test tidak ada GPS.
    for (var i = 0; i < 16; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 1));
      final cont = find.widgetWithText(TextButton, 'Continue');
      if (cont.evaluate().isNotEmpty) {
        await tester.tap(cont);
        await tester.pump();
      }
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 20));
  }

  Future<void> tapCamera(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Camera view'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('Navigation tanpa rute: diminta memilih tujuan, kamera tidak dibuka', (tester) async {
    await open(tester, const NavigationScreen());
    // Cara memilih tujuan sudah terlihat sebelum tombol apa pun ditekan.
    expect(find.text('Press and hold the map to choose a destination'), findsOneWidget);
    await tapCamera(tester);
    expect(find.text('Press and hold the map to choose a destination first. Camera view shows the route to it.'), findsOneWidget);
    expect(find.text('Open camera'), findsNothing);
    await close(tester);
  });

  testWidgets('peta pengumpulan data membuka penjelasan Camera view, lalu bisa kembali', (tester) async {
    await open(tester, DataCollectionScreen(project: _project));
    await tapCamera(tester);
    expect(find.text('Open camera'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Open camera'), findsNothing);
    expect(find.byTooltip('Camera view'), findsOneWidget);
    await close(tester);
  });

  testWidgets('HP tanpa AR: tombol tidak ada di kedua layar', (tester) async {
    availability = 'unsupported';
    await open(tester, const NavigationScreen());
    expect(find.byTooltip('Heading up'), findsOneWidget);
    expect(find.byTooltip('Camera view'), findsNothing);
    await open(tester, DataCollectionScreen(project: _project));
    expect(find.byTooltip('Compass'), findsOneWidget);
    expect(find.byTooltip('Camera view'), findsNothing);
    await close(tester);
  });
}
