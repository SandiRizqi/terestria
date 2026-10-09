import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/screens/readiness/field_readiness_screen.dart';
import 'package:geoform_app/services/auto_sync_service.dart';
import 'package:geoform_app/services/readiness/field_readiness.dart';
import 'package:geoform_app/services/tracking/tracking_session_manager.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'package:geoform_app/widgets/home/home_header.dart';
import 'package:geoform_app/widgets/home/home_menu.dart';
import 'package:geoform_app/widgets/home/home_status_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime(2026, 9, 29, 8);

ReadinessInputs _inputs({
  bool? battery = true,
  int unsynced = 0,
  int photos = 0,
  GeoPoint? fix,
}) =>
    ReadinessInputs(
      isAndroid: true,
      isIOS: false,
      now: _now,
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
      unsyncedRecords: unsynced,
      pendingPhotos: photos,
    );

void _phone(WidgetTester tester, {double textScale = 1}) {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final scale in [1.0, 1.5]) {
    testWidgets('menu beranda 4 kolom (template) muat di 360 dp (teks ×$scale)',
        (tester) async {
      _phone(tester, textScale: scale);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const HomeSectionLabel('Account & device'),
              HomeMenuGrid(children: [
                for (final t in ['Notifications', 'Location', 'Settings',
                  'Profile'])
                  HomeMenuCard(
                    icon: Icons.settings_rounded,
                    title: t,
                    description: 'Preferences',
                    color: Colors.green,
                    badge: t == 'Notifications' ? 120 : null,
                    onTap: () {},
                  ),
              ]),
            ],
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('99+'), findsOneWidget);
      // Empat ubin dalam satu baris.
      final tops = tester
          .widgetList<HomeMenuCard>(find.byType(HomeMenuCard))
          .map((w) => tester.getRect(find.byWidget(w)).top)
          .toSet();
      expect(tops, hasLength(1));
    });
  }

  testWidgets('ubin menu utama menonjol: latar hijau, ikon & label putih; '
      'keterangan jadi tooltip', (tester) async {
    _phone(tester);
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HomeMenuGrid(children: [
          HomeMenuCard(
            icon: Icons.folder_rounded,
            title: 'Projects',
            description: 'Collect & manage data',
            color: AppTheme.primaryGreen,
            highlighted: true,
            onTap: () => taps++,
          ),
          HomeMenuCard(
            icon: Icons.layers_rounded,
            title: 'Layers',
            description: 'Overlays',
            color: AppTheme.primaryGreen,
            onTap: () {},
          ),
        ]),
      ),
    ));
    final projects = tester.widget<Material>(find
        .ancestor(of: find.text('Projects'), matching: find.byType(Material))
        .first);
    expect(projects.color, AppTheme.primaryGreen);
    expect(tester.widget<Icon>(find.byIcon(Icons.folder_rounded)).color,
        Colors.white);
    expect(tester.widget<Icon>(find.byIcon(Icons.layers_rounded)).color,
        AppTheme.primaryGreen);
    expect(find.byTooltip('Collect & manage data'), findsOneWidget);
    await tester.tap(find.text('Projects'));
    expect(taps, 1);
  });

  testWidgets('header beranda: sapaan, nama, tagline, aksi, avatar → profil',
      (tester) async {
    _phone(tester);
    var avatarTaps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HomeHeader(
          greeting: 'Good morning',
          name: 'Rizky',
          initials: 'RP',
          onAvatarTap: () => avatarTaps++,
          actions: const [Icon(Icons.more_vert)],
        ),
      ),
    ));
    expect(find.text('Good morning'), findsOneWidget);
    expect(find.text('Rizky'), findsOneWidget);
    expect(find.text('Agricultural & Environmental Mapping'), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
    await tester.tap(find.text('RP'));
    expect(avatarTaps, 1);
  });

  group('kartu status gaya template', () {
    final mgr = TrackingSessionManager.instance;
    void clear() {
      for (final id in mgr.sessions.keys.toList()) {
        mgr.stop(id);
      }
    }

    setUp(clear);
    tearDown(clear);

    Future<void> pumpStatus(WidgetTester tester) async {
      _phone(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(padding: const EdgeInsets.all(16), children: [
            HomeStatusSection(
              onOpenProject: (_) {},
              onOpenReadiness: () {},
              collect: () async => _inputs(unsynced: 12, photos: 30),
              lastGpsTest: () => null,
            ),
          ]),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('antrean sync di kartu hijau paling atas, lalu ubin kesiapan',
        (tester) async {
      await pumpStatus(tester);
      final syncText = find.text('12 records · 30 photos waiting');
      final green = find.ancestor(
          of: syncText,
          matching: find.byWidgetPredicate(
              (w) => w is Material && w.color == AppTheme.primaryGreen));
      expect(green, findsOneWidget);
      expect(tester.getRect(syncText).top,
          lessThan(tester.getRect(find.text('No problems found')).top));
    });

    testWidgets('tracking aktif: ubin tracking & kesiapan berdampingan',
        (tester) async {
      mgr.start(Project(
        id: 'a',
        name: 'Jalan A',
        description: '',
        geometryType: GeometryType.line,
        formFields: const [],
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ));
      await pumpStatus(tester);
      expect(find.text('Tracking 1'), findsOneWidget);
      expect(find.text('1 recording'), findsOneWidget);
      final tracking = tester.getRect(find.text('Tracking 1'));
      final readiness = tester.getRect(find.text('No problems found'));
      expect(tracking.right, lessThan(readiness.left));
      expect(tracking.bottom, greaterThan(readiness.top),
          reason: 'satu baris, bukan bertumpuk');
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
      'kartu status: GPS belum diuji → "No problems found" + antrean sync '
      '(offline → tombol mati)', (tester) async {
    _phone(tester);
    var readinessOpened = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(children: [
          HomeStatusSection(
            onOpenProject: (_) {},
            onOpenReadiness: () => readinessOpened++,
            collect: () async => _inputs(unsynced: 12, photos: 30),
            lastGpsTest: () => null,
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Ready for the field'), findsNothing);
    expect(find.text('No problems found'), findsOneWidget);
    expect(find.text('Tap to test GPS signal'), findsOneWidget);
    expect(find.text('12 records · 30 photos waiting'), findsOneWidget);
    expect(find.text('Offline — your data is safe on this phone'),
        findsOneWidget);
    final sync = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Sync now'));
    expect(sync.onPressed, isNull, reason: 'offline');

    await tester.tap(find.text('No problems found'));
    expect(readinessOpened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('kartu status: uji GPS lengkap terakhir lolos → "Ready for the '
      'field"', (tester) async {
    _phone(tester);
    final tested = gpsTestResultOf(_inputs(
        fix: GeoPoint(
            latitude: -6.2, longitude: 106.8, accuracy: 3.2, timestamp: _now)))!;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HomeStatusSection(
          onOpenProject: (_) {},
          onOpenReadiness: () {},
          collect: () async => _inputs(),
          lastGpsTest: () => tested,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Ready for the field'), findsOneWidget);
    expect(find.text('Permissions, GPS, battery and storage look good'),
        findsOneWidget);
  });

  test('status auto-sync gagal menyebut alasan pertama', () {
    final run = AutoSyncRun(
      at: DateTime(2026, 9, 30, 8, 5),
      ok: false,
      summary: 'Data: 0/2 synced',
      reasons: const ['Blok A: not accepting data (2×)', 'x'],
    );
    expect(lastAutoSyncSubtitle(run, '08.05'),
        'Last auto-sync 08.05 failed: Blok A: not accepting data (2×)');
    expect(
        lastAutoSyncSubtitle(
            AutoSyncRun(at: DateTime(2026), ok: false, summary: 'Server not reachable'),
            '08.05'),
        'Last auto-sync 08.05: Server not reachable');
  });

  testWidgets('kartu status: optimasi baterai → peringatan; semua tersinkron',
      (tester) async {
    _phone(tester);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HomeStatusSection(
          onOpenProject: (_) {},
          onOpenReadiness: () {},
          collect: () async => _inputs(battery: false),
          lastGpsTest: () => null,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('1 item needs attention'), findsOneWidget);
    expect(find.text('Battery optimization'), findsOneWidget);
    expect(find.text('Everything is synced'), findsOneWidget);
  });

  testWidgets('layar Readiness: ringkasan, butir, uji GPS ulang',
      (tester) async {
    _phone(tester);
    var gpsTests = 0;
    Future<ReadinessInputs> collect(
        {bool testGps = true, GeoPoint? previousFix}) async {
      if (testGps) gpsTests++;
      return _inputs(
        battery: false,
        fix: testGps
            ? GeoPoint(
                latitude: -6.2,
                longitude: 106.8,
                accuracy: 3.2,
                timestamp: _now)
            : previousFix,
      );
    }

    await tester.pumpWidget(
        MaterialApp(home: FieldReadinessScreen(collect: collect)));
    await tester.pumpAndSettle();

    expect(find.text('1 item needs attention'), findsOneWidget);
    expect(find.text('Battery optimization'), findsOneWidget);
    expect(find.textContaining('Sleeping apps'), findsOneWidget,
        reason: 'panduan Samsung tampil');
    expect(find.textContaining('±3.2 m'), findsOneWidget);
    expect(gpsTests, 1);

    await tester.scrollUntilVisible(find.text('Test again'), 200);
    await tester.tap(find.text('Test again'));
    await tester.pumpAndSettle();
    expect(gpsTests, 2);
    expect(tester.takeException(), isNull);
  });
}
