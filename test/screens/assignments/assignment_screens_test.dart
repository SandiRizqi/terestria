import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/assignment.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/screens/assignments/assignment_detail_screen.dart';
import 'package:geoform_app/screens/assignments/assignments_screen.dart';
import 'package:geoform_app/screens/assignments/widgets/assignment_parts.dart';
import 'package:geoform_app/screens/assignments/widgets/target_map.dart';
import 'package:geoform_app/services/assignments/assignment_source.dart';
import 'package:geoform_app/services/assignments/assignment_sync.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'package:geoform_app/widgets/home/assignments_card.dart';

import '../../support/assignment_fakes.dart';
import '../../support/geo_fixtures.dart';

final _now = DateTime.utc(2027, 1, 10, 3);

void _size(WidgetTester tester, Size size, {double text = 1}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

void main() {
  late FakeAssignmentSource source;
  var refreshed = AssignmentRefresh.done;

  setUp(() {
    refreshed = AssignmentRefresh.done;
    source = FakeAssignmentSource([
      AssignmentView(testAssignment('a', name: 'Cek plot utara', dueOn: '2027-01-08'),
          [testTarget('P1', status: TargetStatus.approved), testTarget('P2')]),
      AssignmentView(testAssignment('b', name: 'Cek plot selatan', dueOn: '2027-02-01'), const []),
      AssignmentView(
          testAssignment('c', name: 'Tugas lama', status: AssignmentStatus.completed), const []),
      AssignmentView(
          testAssignment('d', name: 'Tutup sendiri', dueOn: '2027-01-09', autoClose: true),
          const []),
    ], fetched: _now.subtract(const Duration(minutes: 5)));
  });

  Widget listScreen() => AssignmentsScreen(
      source: source,
      refresh: () async => refreshed,
      changes: ValueNotifier(0),
      now: () => _now);

  group('daftar', () {
    testWidgets('Active dan Closed, progres, tenggat, dan Overdue', (tester) async {
      await tester.pumpWidget(MaterialApp(home: listScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Active 2'), findsOneWidget);
      expect(find.text('Closed 2'), findsOneWidget);
      expect(find.text('1 of 2 done'), findsOneWidget);
      expect(find.text('Due 8 Jan 2027'), findsOneWidget);
      expect(find.text('Overdue'), findsOneWidget);
      expect(find.text('Updated 5 min ago'), findsOneWidget);
      // Tenggat terdekat di atas.
      expect(tester.getTopLeft(find.text('Cek plot utara')).dy,
          lessThan(tester.getTopLeft(find.text('Cek plot selatan')).dy));

      await tester.tap(find.text('Closed 2'));
      await tester.pumpAndSettle();
      expect(find.text('Tugas lama'), findsOneWidget);
      expect(find.text('Tutup sendiri'), findsOneWidget);
      expect(find.text('Cek plot utara'), findsNothing);
    });

    testWidgets('tarik saat offline: isi tetap ada dan alasannya disebut', (tester) async {
      refreshed = AssignmentRefresh.failed;
      await tester.pumpWidget(MaterialApp(home: listScreen()));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not update'), findsNothing);
      await tester.fling(find.text('Cek plot utara'), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not update'), findsOneWidget);
      expect(find.text('Cek plot utara'), findsOneWidget);
    });
  });

  testWidgets('belum pernah terunduh: tidak mengaku tidak ada tugas', (tester) async {
    source
      ..views = []
      ..fetched = null;
    refreshed = AssignmentRefresh.failed;
    await tester.pumpWidget(MaterialApp(home: listScreen()));
    await tester.pumpAndSettle();
    expect(find.text('No active assignments'), findsNothing);
    expect(find.text('Assignments not downloaded yet'), findsOneWidget);
  });

  group('kartu beranda', () {
    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: AssignmentsCard(
                  onOpen: () {},
                  source: source,
                  refresh: () async {},
                  changes: ValueNotifier(0),
                  now: () => _now))));
      await tester.pumpAndSettle();
    }

    testWidgets('ringkasan tugas aktif', (tester) async {
      await pump(tester);
      expect(find.text('2 active · 1 target left · 1 overdue'), findsOneWidget);
    });

    testWidgets('diperiksa lagi begitu HP online', (tester) async {
      final online = StreamController<bool>();
      var checks = 0;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: AssignmentsCard(
                  onOpen: () {},
                  source: source,
                  refresh: () async => checks++,
                  changes: ValueNotifier(0),
                  online: online.stream))));
      await tester.pumpAndSettle();
      expect(checks, 1);
      online.add(false);
      await tester.pumpAndSettle();
      expect(checks, 1);
      online.add(true);
      await tester.pumpAndSettle();
      expect(checks, 2);
      await online.close();
    });

    testWidgets('server belum mendukung: kartu tidak tampil', (tester) async {
      source.fetched = null;
      await pump(tester);
      expect(find.text('Assignments'), findsNothing);
    });
  });

  group('detail', () {
    final here = GeoPoint(latitude: 0, longitude: 100, timestamp: _now);

    void targets(List<AssignmentTarget> t, {Assignment? assignment, Map<String, String>? mine}) =>
        source.views = [
          AssignmentView(assignment ?? testAssignment('a', name: 'Cek plot'), t,
              username: 'budi', myRecords: mine ?? const {})
        ];

    Future<void> pump(WidgetTester tester, {bool map = false, Stream<GeoPoint>? gps}) async {
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: AssignmentDetailScreen(
              assignmentId: 'a',
              source: source,
              refresh: () async => refreshed,
              changes: ValueNotifier(0),
              locations: () => gps ?? Stream.value(here),
              mapBuilder: (t, _) => Text('peta ${t.length}'),
              now: () => _now)));
      await tester.pumpAndSettle();
      if (!map) {
        await tester.tap(find.byTooltip('Show list'));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('urut terdekat, lalu bisa diurutkan menurut ID', (tester) async {
      targets([
        testTarget('P1', latitude: 0.02, longitude: 100),
        testTarget('P2', latitude: 0.001, longitude: 100),
        testTarget('P10'),
      ]);
      await pump(tester);
      double y(String code) => tester.getTopLeft(find.text(code)).dy;
      expect(find.text('111 m'), findsOneWidget);
      expect(y('P2'), lessThan(y('P1')));
      expect(y('P1'), lessThan(y('P10')));
      await tester.tap(find.text('Nearest first'));
      await tester.pumpAndSettle();
      expect(y('P1'), lessThan(y('P2')));
    });

    testWidgets('tanpa GPS diurutkan menurut ID dan jaraknya tidak dikarang', (tester) async {
      targets([testTarget('P2', latitude: 0, longitude: 100), testTarget('P1')]);
      await pump(tester, gps: const Stream.empty());
      expect(find.text('Sorted by ID until GPS is ready'), findsOneWidget);
      await tester.tap(find.text('P2'));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for GPS'), findsOneWidget);
    });

    testWidgets('izin lokasi ditolak: tidak mengaku menunggu GPS', (tester) async {
      targets([testTarget('P2', latitude: 0, longitude: 100)]);
      await pump(tester, gps: Stream.error(StateError('denied')));
      expect(find.text('Sorted by ID, location is off'), findsOneWidget);
      await tester.tap(find.text('P2'));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for GPS'), findsNothing);
      expect(find.text('Location is off. Allow it in the phone settings.'), findsOneWidget);
    });

    testWidgets('peta menjelaskan target yang tidak tampak di peta', (tester) async {
      targets([testTarget('P1', latitude: 0, longitude: 100), testTarget('P2')]);
      await pump(tester, map: true);
      expect(find.text('1 target has no location. Open the list to see it.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No targets found.'), findsOneWidget);
      targets([]);
      await pump(tester, map: true);
    });

    testWidgets('saringan dan pencarian berlaku untuk peta dan daftar', (tester) async {
      targets([
        testTarget('A1'),
        testTarget('A2', status: TargetStatus.rejected),
        testTarget('B1', status: TargetStatus.sending),
        testTarget('B2', status: TargetStatus.approved),
      ]);
      await pump(tester, map: true);
      expect(find.text('peta 4'), findsOneWidget);
      await tester.tap(find.text('Rejected 1'));
      await tester.pumpAndSettle();
      expect(find.text('peta 1'), findsOneWidget);
      await tester.tap(find.text('All 4'));
      await tester.enterText(find.byType(TextField), 'b');
      await tester.pumpAndSettle();
      expect(find.text('peta 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Show list'));
      await tester.pumpAndSettle();
      expect(find.text('B1'), findsOneWidget);
      expect(find.text('A1'), findsNothing);
    });

    testWidgets('info target: jarak, siapa yang merekam, dan isi dari server apa pun kuncinya',
        (tester) async {
      targets([
        testTarget('P1',
            latitude: 0,
            longitude: 100,
            status: TargetStatus.submitted,
            doneBy: 'siti',
            info: {'last_condition': 'Rusak', 'size': '', 'extra': {'x': 1}}),
      ]);
      await pump(tester);
      await tester.tap(find.text('P1'));
      await tester.pumpAndSettle();
      expect(find.text('0 m away'), findsOneWidget);
      expect(find.text('Recorded by: siti', findRichText: true), findsOneWidget);
      expect(find.text('Last condition: Rusak', findRichText: true), findsOneWidget);
      expect(find.textContaining('Size', findRichText: true), findsNothing);
      expect(find.text('Navigate'), findsOneWidget);
      expect(find.text('Open my record'), findsNothing);
    });

    for (final (name, assignment, target, reason) in [
      ('dijeda', testAssignment('a', status: AssignmentStatus.paused), testTarget('P1'),
          'This assignment is paused.'),
      ('ditutup', testAssignment('a', status: AssignmentStatus.completed), testTarget('P1'),
          'This assignment is closed.'),
      ('belum mulai', testAssignment('a', startsOn: '2027-01-20'), testTarget('P1'),
          'Starts on 20 Jan 2027.'),
      ('milik rekan', testAssignment('a'), testTarget('P1', assigneeName: 'siti'),
          'Assigned to siti.'),
    ]) {
      testWidgets('Record mati bila $name, dengan alasannya', (tester) async {
        targets([target], assignment: assignment);
        await pump(tester);
        await tester.tap(find.text('P1'));
        await tester.pumpAndSettle();
        expect(find.text(reason), findsWidgets);
        expect(
            tester.widget<FilledButton>(find.ancestor(
                of: find.text('Record'), matching: find.bySubtype<FilledButton>())).onPressed,
            isNull);
      });
    }

    testWidgets('dikeluarkan dari tugas saat layar terbuka: dijelaskan, tidak kosong',
        (tester) async {
      source.views = [];
      await tester.pumpWidget(MaterialApp(
          home: AssignmentDetailScreen(
              assignmentId: 'a',
              source: source,
              refresh: () async => refreshed,
              changes: ValueNotifier(0),
              locations: () => const Stream.empty())));
      await tester.pumpAndSettle();
      expect(find.text('You are no longer in this assignment'), findsOneWidget);
    });

    for (final dark in [false, true]) {
      for (final size in const [Size(320, 568), Size(740, 360), Size(900, 1200)]) {
        testWidgets('muat di $size, huruf 1,5x, ${dark ? 'gelap' : 'terang'}', (tester) async {
          _size(tester, size, text: 1.5);
          AppTheme.darkMode.value = dark;
          addTearDown(() => AppTheme.darkMode.value = false);
          targets([
            testTarget('HGU-UTARA-000123',
                latitude: 0.1,
                longitude: 100,
                status: TargetStatus.submitted,
                assigneeName: 'nama.pengguna.panjang',
                info: {'condition': 'Terawat'}),
          ],
              assignment: testAssignment('a',
                  name: 'Pengecekan plot batas kebun semester satu',
                  dueOn: '2027-01-08',
                  instructions: 'Foto dari empat sisi.'),
              mine: {'id-HGU-UTARA-000123': 'g1'});
          await tester.pumpWidget(MaterialApp(home: listScreen()));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await pump(tester);
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(find.text('HGU-UTARA-000123'), 80,
              scrollable: find.byType(Scrollable).last);
          await tester.ensureVisible(find.text('HGU-UTARA-000123'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('HGU-UTARA-000123'));
          await tester.pumpAndSettle();
          expect(find.text('Navigate'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('peta target', () {
    Future<void> pump(WidgetTester tester, List<AssignmentTarget> targets,
        {ValueChanged<AssignmentTarget>? onTap}) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: TargetMap(
                  targets: targets,
                  location: null,
                  onTap: onTap ?? (_) {},
                  loadBasemap: () async => null))));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('setiap status berikon berbeda dan bisa diketuk', (tester) async {
      AssignmentTarget? tapped;
      await pump(tester, [
        for (final s in TargetStatus.values)
          testTarget(s.name, status: s, latitude: s.index * 0.01, longitude: 100 + s.index * 0.01),
      ], onTap: (t) => tapped = t);
      expect(find.byType(TargetDot), findsNWidgets(TargetStatus.values.length));
      expect({for (final s in TargetStatus.values) statusLook(s).icon},
          hasLength(TargetStatus.values.length));
      await tester.tap(find.byIcon(statusLook(TargetStatus.rejected).icon));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tapped!.code, 'rejected');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('ratusan target digambar ringan', (tester) async {
      await pump(tester, [
        for (var i = 0; i < 300; i++)
          testTarget('P$i', latitude: (i % 20) * 0.001, longitude: 100 + (i ~/ 20) * 0.001),
      ]);
      expect(find.byType(TargetDot), findsNothing);
      expect(find.byType(CircleLayer), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  test('tampilan: titik di HP dicocokkan ke target, dan target batal disembunyikan', () {
    final view = AssignmentView.build(
        testAssignment('a'),
        [testTarget('P1'), testTarget('P2', cancelled: true), testTarget('P3', cancelled: true)],
        [
          testRecord('baru').copyWith(targetId: 'id-P1', collectedBy: 'Budi'),
          testRecord('lama').copyWith(targetId: 'id-P1', collectedBy: 'budi'),
          testRecord('g3').copyWith(formData: {'Plot ID': 'P3'}, collectedBy: 'budi'),
          testRecord('rekan').copyWith(targetId: 'id-P2', collectedBy: 'siti'),
        ],
        'budi');
    expect(view.myRecords, {'id-P1': 'baru', 'id-P3': 'g3'});
    expect(view.targets.map((t) => t.code), ['P1', 'P3']);
  });
}
