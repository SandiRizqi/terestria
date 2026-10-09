import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/layer_model.dart';
import 'package:geoform_app/models/notification_model.dart';
import 'package:geoform_app/screens/notifications/notifications_screen.dart';
import 'package:geoform_app/screens/layers/layers_screen.dart';
import 'package:geoform_app/services/layer_service.dart';
import 'package:geoform_app/models/user_model.dart';
import 'package:geoform_app/screens/profile/profile_screen.dart';
import 'package:geoform_app/screens/readiness/field_readiness_screen.dart';
import 'package:geoform_app/screens/settings/gps_settings_screen.dart';
import 'package:geoform_app/screens/settings/settings_screen.dart';
import 'package:geoform_app/services/readiness/field_readiness.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'package:geoform_app/widgets/common/template_parts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fase 5 — layar lain bergaya template: AppBar terang dengan ubin kembali,
/// kartu putih; aksi & teks yang ada tetap jalan.

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Buka [screen] sebagai halaman kedua (supaya ada tombol kembali).
Future<void> _push(WidgetTester tester, Widget screen,
    {bool settle = true}) async {
  _phone(tester);
  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('home'))));
  tester
      .state<NavigatorState>(find.byType(Navigator))
      .push(MaterialPageRoute(builder: (_) => screen));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// AppBar terang (latar halaman) + ubin kembali + judul.
void _expectTemplateAppBar(WidgetTester tester, String title) {
  final appBar = tester.widget<AppBar>(find.byType(AppBar).last);
  expect(appBar.backgroundColor, AppTheme.scaffoldBackground,
      reason: 'AppBar terang, bukan hijau');
  expect(find.widgetWithIcon(TileIconButton, Icons.chevron_left_rounded),
      findsOneWidget,
      reason: 'tombol kembali berbentuk ubin');
  expect(
      find.descendant(of: find.byType(AppBar).last, matching: find.text(title)),
      findsOneWidget);
}

ReadinessInputs _readiness({bool? battery = true, GeoPoint? fix}) =>
    ReadinessInputs(
      isAndroid: true,
      isIOS: false,
      now: DateTime(2026, 9, 29, 8),
      locationServiceOn: true,
      locationAccess: LocationAccess.whileInUse,
      ignoringBatteryOptimizations: battery,
      notificationsAllowed: true,
      manufacturer: 'samsung',
      freeBytes: 3 * 1024 * 1024 * 1024,
      lastFix: fix,
      gpsTested: fix != null,
      basemapName: 'OSM',
      offline: fix == null
          ? OfflineCoverage.noLocation
          : OfflineCoverage.available,
      unsyncedRecords: 0,
      pendingPhotos: 0,
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('T16 Readiness: AppBar template, butir = kartu, Check again',
      (tester) async {
    var gpsTests = 0;
    await _push(
      tester,
      FieldReadinessScreen(
        collect: ({bool testGps = true, GeoPoint? previousFix}) async {
          if (testGps) gpsTests++;
          return _readiness(battery: false);
        },
      ),
    );
    _expectTemplateAppBar(tester, 'Ready for the field');
    expect(find.text('1 item needs attention'), findsOneWidget);
    expect(find.byType(TemplateCard), findsWidgets);
    expect(
        find.ancestor(
            of: find.text('Battery optimization'),
            matching: find.byType(TemplateCard)),
        findsOneWidget);

    await tester.tap(find.byTooltip('Check again'));
    await tester.pumpAndSettle();
    expect(gpsTests, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('T17 Profile: AppBar template, kartu akun, token disamarkan',
      (tester) async {
    await _push(
      tester,
      ProfileScreen(
        loadUser: () async => User(
          id: '1',
          username: 'rizky',
          fullName: 'Rizky Pratama',
          email: 'rizky@example.com',
          token: 'abcd1234567890wxyz',
        ),
      ),
    );
    _expectTemplateAppBar(tester, 'Profile');
    expect(find.text('RP'), findsOneWidget, reason: 'avatar inisial');
    expect(find.text('Rizky Pratama'), findsOneWidget);
    expect(find.text('rizky@example.com'), findsOneWidget);
    expect(find.text('abcd...wxyz'), findsOneWidget);
    expect(find.text('Device Token'), findsOneWidget);
    expect(find.byTooltip('Copy'), findsNWidgets(3));
    expect(
        find.ancestor(
            of: find.text('Username'), matching: find.byType(TemplateCard)),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('T18 Layers', () {
    testWidgets('kosong: AppBar template, ajakan impor, FAB Import',
        (tester) async {
      await _push(tester, const LayersScreen());
      _expectTemplateAppBar(tester, 'Layers');
      expect(find.text('No Layers Yet'), findsOneWidget);
      expect(find.text('Import Layer'), findsOneWidget);
      expect(find.widgetWithText(FloatingActionButton, 'Import'),
          findsOneWidget);
      expect(find.byTooltip('Refresh'), findsOneWidget);
    });

    testWidgets('layer = kartu; switch aktif tersimpan; menu Edit Style/Delete',
        (tester) async {
      await LayerService().saveLayer(LayerModel(
        id: 'l1',
        name: 'Batas kebun',
        filePath: '/tmp/l1.geojson',
        geometryType: 'Polygon',
        style: const LayerStyle(
          fillColor: Colors.teal,
          fillOpacity: 0.3,
          strokeColor: Colors.teal,
          strokeWidth: 2,
          pointSize: 8,
        ),
        isActive: false,
        createdAt: DateTime(2026),
      ));
      await _push(tester, const LayersScreen());
      expect(
          find.ancestor(
              of: find.text('Batas kebun'),
              matching: find.byType(TemplateCard)),
          findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect((await LayerService().loadLayers()).single.isActive, isTrue);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('Edit Style'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('T19 Settings', () {
    testWidgets('Settings: AppBar template + Reset, judul bagian kapital, '
        'kartu bagian template', (tester) async {
      await _push(tester, const SettingsScreen());
      _expectTemplateAppBar(tester, 'Settings');
      expect(find.byTooltip('Reset to Defaults'), findsOneWidget);
      expect(find.text('APPEARANCE'), findsOneWidget);
      expect(find.text('Dark Mode'), findsOneWidget);
      expect(
          find.ancestor(
              of: find.text('Dark Mode'),
              matching: find.byType(TemplateGroupCard)),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('GPS settings: AppBar template + Reset, tombol restart hijau',
        (tester) async {
      await _push(tester, const GpsSettingsScreen());
      _expectTemplateAppBar(tester, 'GPS & Location Accuracy');
      expect(find.byTooltip('Reset to defaults'), findsOneWidget);
      expect(find.text('BASIC'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Restart tracking now'), 500);
      final restart = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Restart tracking now'));
      expect(restart.onPressed, isNotNull);
    });
  });

  testWidgets(
      'T20 Notifications: AppBar template + Mark all/⋮, "N unread", '
      'belum dibaca = kartu bergaris hijau', (tester) async {
    await _push(
      tester,
      NotificationsScreen(
        loadNotifications: () async => [
          NotificationModel(
              id: 'n1',
              title: 'Blok C disetujui',
              body: 'Data Blok C sudah diverifikasi',
              receivedAt: DateTime.now(),
              isRead: false),
          NotificationModel(
              id: 'n2',
              title: 'Basemap baru',
              body: 'Orthophoto 2025 tersedia',
              receivedAt: DateTime.now(),
              isRead: true),
        ],
        loadUnreadCount: () async => 1,
        syncInbox: () async => 0,
      ),
    );
    _expectTemplateAppBar(tester, 'Notifications');
    expect(find.text('1 unread'), findsOneWidget);
    expect(find.byTooltip('Mark all as read'), findsOneWidget);
    TemplateCard cardOf(String title) => tester.widget<TemplateCard>(
        find.ancestor(of: find.text(title), matching: find.byType(TemplateCard)));
    expect(cardOf('Blok C disetujui').selected, isTrue);
    expect(cardOf('Basemap baru').selected, isFalse);
    expect(find.byTooltip('Delete'), findsNWidgets(2));

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Notification Settings'), findsOneWidget);
    expect(find.text('Delete All'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
