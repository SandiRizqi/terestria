import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:geoform_app/models/basemap_model.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/layer_model.dart';
import 'package:geoform_app/models/notification_model.dart';
import 'package:geoform_app/screens/notifications/notifications_screen.dart';
import 'package:geoform_app/screens/basemap/cache_management_screen.dart';
import 'package:geoform_app/screens/layers/layers_screen.dart';
import 'package:geoform_app/screens/location/location_provider_screen.dart';
import 'package:geoform_app/services/analysis_report_service.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/layer_service.dart';
import 'package:geoform_app/models/user_model.dart';
import 'package:geoform_app/screens/analysis/analysis_companies_screen.dart';
import 'package:geoform_app/screens/analysis/analysis_files_screen.dart';
import 'package:geoform_app/screens/analysis/analysis_types_screen.dart';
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

  testWidgets('T17 Profile: AppBar template, kartu akun, token login tidak ditampilkan',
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
    expect(find.text('User Token'), findsNothing);
    expect(find.text('Device Token'), findsOneWidget);
    expect(find.byTooltip('Copy'), findsNWidgets(2));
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

    // Hapus layer langsung dari menu ⋮ kartu (LociMap 7dca30b sempat
    // kehilangan menu ini saat desain ulang; terestria masih punya — dijaga).
    testWidgets('menu ⋮ di kartu layer → Delete → konfirmasi → hilang',
        (tester) async {
      await LayerService().saveLayer(LayerModel(
        id: 'l2',
        name: 'Titik TPH',
        filePath: '/tmp/l2.geojson',
        geometryType: 'Point',
        style: const LayerStyle(
          fillColor: Colors.red,
          fillOpacity: 0.3,
          strokeColor: Colors.red,
          strokeWidth: 2,
          pointSize: 8,
        ),
        isActive: true,
        createdAt: DateTime(2026),
      ));
      await _push(tester, const LayersScreen());
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete "Titik TPH"? This cannot be undone.'),
          findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      expect(await LayerService().loadLayers(), isEmpty);
      expect(find.text('Titik TPH'), findsNothing);
    });
  });

  group('T19 Settings', () {
    testWidgets('Settings: AppBar template + Reset, judul bagian kapital, '
        'kartu bagian template', (tester) async {
      await _push(tester, const SettingsScreen());
      _expectTemplateAppBar(tester, 'Settings');
      expect(find.byTooltip('Reset to Defaults'), findsOneWidget);
      expect(find.text('APPEARANCE'), findsOneWidget);
      expect(find.text('System'), findsOneWidget); // pilihan System / Light / Dark
      expect(find.text('Theme'), findsOneWidget);
      expect(
          find.ancestor(
              of: find.text('Theme'),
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

  testWidgets('Notifications: daftar sampai tepi bawah layar, baris terakhir di atas garis home iPhone',
      (tester) async {
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    await _push(
        tester,
        NotificationsScreen(
          loadNotifications: () async => [
            for (var i = 0; i < 20; i++)
              NotificationModel(
                  id: 'n$i', title: 'Judul $i', body: 'Isi', receivedAt: DateTime.now(), isRead: true),
          ],
          loadUnreadCount: () async => 0,
          syncInbox: () async => 0,
        ));
    expect(tester.getRect(find.byType(ListView)).bottom, 740);
    // Panjang daftar lazy masih perkiraan pada geseran pertama.
    for (var i = 0; i < 3; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pumpAndSettle();
    }
    final last = find.ancestor(of: find.text('Judul 19'), matching: find.byType(TemplateCard));
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(740 - 34));
  });

  for (final (name, screen) in [
    ('Settings', const SettingsScreen() as Widget),
    ('GPS settings', const GpsSettingsScreen()),
    ('Location Provider', const LocationProviderScreen()),
  ]) {
    testWidgets('$name: bergulir sampai tepi bawah layar iPhone', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.padding = const FakeViewPadding(bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(bottom: 34);
      await _push(tester, screen, settle: false);
      await tester.pump(const Duration(milliseconds: 500));
      final scroll = find.byWidgetPredicate((w) =>
          (w is ListView && w.scrollDirection == Axis.vertical) || w is SingleChildScrollView && w.scrollDirection == Axis.vertical);
      expect(tester.getRect(scroll.first).bottom, 740);
      final w = tester.widget(scroll.first);
      final padding = (w is ListView ? w.padding : (w as SingleChildScrollView).padding)! as EdgeInsets;
      expect(padding.bottom, greaterThanOrEqualTo(34));

      // Location Provider punya timer berkala yang baru berhenti sesudah layarnya ditutup.
      await tester.pumpWidget(const SizedBox());
      ConnectivityService().stopMonitoring();
      await tester.pump(const Duration(seconds: 10));
    });
  }

  group('T21 Analysis', () {
    AnalysisReportService service(Object Function(String endpoint) body) =>
        AnalysisReportService(
          getter: (endpoint, {queryParameters}) async =>
              http.Response(jsonEncode(body(endpoint)), 200),
        );

    Map<String, Object> page(List<Map<String, Object>> data) => {
          'success': true,
          'page': 1,
          'page_size': 10,
          'total_pages': 1,
          'total_count': data.length,
          'data': data,
        };

    testWidgets('jenis analisis: AppBar template, kotak cari, kartu',
        (tester) async {
      await _push(
        tester,
        AnalysisTypesScreen(
          service: service((_) => {
                'success': true,
                'data': [
                  {'id': 1, 'name': 'Kerapatan', 'code': 'krp', 'company_count': 3},
                ],
              }),
        ),
      );
      _expectTemplateAppBar(tester, 'Analysis Report');
      expect(find.byType(TemplateSearchField), findsOneWidget);
      expect(
          find.ancestor(
              of: find.text('Kerapatan'), matching: find.byType(TemplateCard)),
          findsOneWidget);
      expect(find.text('3 PT'), findsOneWidget);
    });

    testWidgets('PT: AppBar template (nama jenis), kartu PT', (tester) async {
      await _push(
        tester,
        AnalysisCompaniesScreen(
          typeCode: 'krp',
          typeName: 'Kerapatan',
          service: service((_) => page([
                {
                  'company_id': 20,
                  'comp_name': 'PT NPN',
                  'comp_code': 'C1',
                  'comp_group': 'TAP',
                  'file_count': 5,
                },
              ])),
        ),
      );
      _expectTemplateAppBar(tester, 'Kerapatan');
      expect(find.byType(TemplateSearchField), findsOneWidget);
      expect(
          find.ancestor(
              of: find.text('PT NPN'), matching: find.byType(TemplateCard)),
          findsOneWidget);
    });

    testWidgets('file: AppBar template (nama PT), kartu + Add as Basemap/Share',
        (tester) async {
      await _push(
        tester,
        AnalysisFilesScreen(
          typeCode: 'krp',
          companyId: 20,
          title: 'PT NPN',
          service: service((_) => page([
                {
                  'id': 1,
                  'title': 'Peta_G03.pdf',
                  'block_code': 'G03',
                  'file_name': 'Peta_G03.pdf',
                  'file_size': 1048576,
                  'content_type': 'application/pdf',
                  'download_url': 'https://signed/1',
                },
              ])),
        ),
      );
      _expectTemplateAppBar(tester, 'PT NPN');
      expect(
          find.ancestor(
              of: find.text('Peta_G03.pdf'),
              matching: find.byType(TemplateCard)),
          findsOneWidget);
      expect(find.text('Add as Basemap'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Cache management: PDF sharp-zoom tiles can be cleared',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'basemaps': jsonEncode([
        Basemap(
                id: 'pdf1',
                name: 'Estate PDF',
                type: BasemapType.pdf,
                urlTemplate: 'overlay://pdf1')
            .toJson(),
      ]),
    });
    await _push(
      tester,
      CacheManagementScreen(
        loadCacheInfo: (basemap) async => CacheInfo(
          sizeInBytes: basemap.id == 'pdf1' ? 2 * 1024 * 1024 : 0,
          tileCount: basemap.id == 'pdf1' ? 40 : 0,
        ),
      ),
      settle: false,
    );
    await tester.pump(const Duration(seconds: 1));
    final card = find.ancestor(
        of: find.text('Estate PDF'), matching: find.byType(TemplateCard));
    await tester.scrollUntilVisible(card, 200,
        scrollable: find.byType(Scrollable).first);
    expect(
        find.descendant(of: card, matching: find.byTooltip('Clear Cache')),
        findsOneWidget);
    expect(
        find.descendant(
            of: card,
            matching: find.textContaining('rendered again from the PDF')),
        findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets(
      'T22 Cache management: AppBar template + Debug/Refresh, ringkasan hijau '
      'rata, basemap = kartu', (tester) async {
    await _push(
      tester,
      CacheManagementScreen(
        loadCacheInfo: (basemap) async => CacheInfo(
          sizeInBytes: basemap.id == 'satellite' ? 5 * 1024 * 1024 : 0,
          tileCount: basemap.id == 'satellite' ? 120 : 0,
        ),
      ),
      settle: false,
    );
    await tester.pump(const Duration(seconds: 1));
    _expectTemplateAppBar(tester, 'Cache Management');
    expect(find.byTooltip('Debug Cache'), findsOneWidget);
    expect(find.byTooltip('Refresh'), findsOneWidget);
    expect(
        find.ancestor(
            of: find.text('Total Cache Storage'),
            matching: find.byWidgetPredicate((w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color ==
                    AppTheme.primaryGreen)),
        findsOneWidget);
    expect(
        find.ancestor(
            of: find.text('Satellite'), matching: find.byType(TemplateCard)),
        findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets(
      'T23 Location provider: AppBar template + Save, provider = kartu, '
      'pilih RTK menampilkan pengaturan Emlid', (tester) async {
    await _push(tester, const LocationProviderScreen(), settle: false);
    await tester.pump(const Duration(milliseconds: 500));
    _expectTemplateAppBar(tester, 'Location Provider');
    expect(find.byTooltip('Save Settings'), findsOneWidget);
    expect(find.text('LOCATION SOURCE'), findsOneWidget);
    TemplateCard providerCard(String title) => tester.widget<TemplateCard>(
        find.ancestor(of: find.text(title), matching: find.byType(TemplateCard)));
    expect(providerCard('Phone GPS').selected, isTrue);
    expect(providerCard('RTK GPS').selected, isFalse);

    await tester.tap(find.text('RTK GPS'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(providerCard('RTK GPS').selected, isTrue);
    expect(find.text('EMLID CONNECTION'), findsOneWidget);
    expect(find.text('Host/IP Address'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 10));
  });
}
