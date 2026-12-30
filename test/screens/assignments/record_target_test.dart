import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/assignment.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/models/settings/gps_settings.dart';
import 'package:geoform_app/screens/assignments/assignment_detail_screen.dart';
import 'package:geoform_app/screens/data_collection/data_collection_screen.dart';
import 'package:geoform_app/screens/project/edit_geo_data_screen.dart';
import 'package:geoform_app/services/assignments/assignment_rules.dart';
import 'package:geoform_app/services/assignments/assignment_source.dart';
import 'package:geoform_app/services/assignments/assignment_sync.dart';
import 'package:geoform_app/services/collection_draft_service.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/gps_settings_service.dart';
import 'package:geoform_app/services/pinned_values_service.dart';
import 'package:geoform_app/services/sync_service.dart';
import 'package:geoform_app/widgets/dynamic_form.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/assignment_fakes.dart';
import '../../support/geo_fixtures.dart';
import '../../support/sqlite_db.dart';

final _now = DateTime.utc(2027, 1, 10, 3);

final _project = Project(
  id: 'p1',
  name: 'Cek plot',
  description: '',
  geometryType: GeometryType.point,
  formFields: [
    FormFieldModel(
        id: 'a', label: 'Plot ID', type: FieldType.dropdown, options: ['P1', 'P2'], required: true),
    FormFieldModel(id: 'b', label: 'Catatan', type: FieldType.text),
  ],
  createdAt: DateTime(2027),
  updatedAt: DateTime(2027),
  isSynced: true,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('jarak ke target', () {
    final target = testTarget('P1', latitude: 0, longitude: 100);
    GeoPoint at(double lat) => GeoPoint(latitude: lat, longitude: 100, timestamp: _now);

    test('form terkunci hanya di luar batas tugas', () {
      expect(formLock(target, at(0.0002), 30), isNull); // 22 m
      expect(formLock(target, at(0.000764), 30),
          'You are 85 m from this target. The form opens within 30 m.');
      expect(formLock(target, at(0.000764), 100), isNull);
      expect(formLock(target, at(0.0002), 10), contains('22 m'));
      expect(farWarning(target, at(0.02), 30), 'You are 2.2 km from this target.');
    });

    test('tanpa GPS terkunci; target tanpa koordinat tidak pernah terkunci', () {
      expect(formLock(target, null, 30), contains('Waiting for GPS'));
      expect(formLock(testTarget('P1'), null, 30), isNull);
      expect(formLock(testTarget('P1'), at(1), 30), isNull);
    });
  });

  group('titik target', () {
    final target = testTarget('P1', latitude: -6.6, longitude: 106.81);
    GeoPoint phone(Duration age) => GeoPoint(
        latitude: -6.601, longitude: 106.81, accuracy: 4, timestamp: _now.subtract(age));

    test('memakai lokasi target; posisi HP ikut sebagai bukti, juga lewat JSON', () {
      final p = targetPoint(target, phone: phone(const Duration(seconds: 5)), now: _now);
      expect((p.latitude, p.longitude, p.accuracy, p.fromTarget), (-6.6, 106.81, 0, true));
      final back = GeoPoint.fromJson(p.toJson());
      expect((back.fromTarget, back.phoneLatitude, back.phoneLongitude, back.phoneAccuracy),
          (true, -6.601, 106.81, 4));
      final moved = back.copyWith(speed: 1);
      expect((moved.fromTarget, moved.phoneLatitude), (true, -6.601));
    });

    test('posisi HP yang basi tidak dianggap posisi sekarang', () {
      expect(freshFix(phone(const Duration(seconds: 5)), _now), isNotNull);
      expect(freshFix(phone(const Duration(minutes: 5)), _now), isNull);
      expect(freshFix(null, _now), isNull);
      expect(targetPoint(target, now: _now).phoneLatitude, isNull);
    });

    test('dikirim ke server; titik biasa tidak berubah', () {
      Map<String, dynamic> sent(GeoPoint p) => (SyncService.buildGeoDataPayload(
              testRecord('g1').copyWith(points: [p]), _project, const {})['points'] as List)
          .single as Map<String, dynamic>;
      final point = sent(targetPoint(target, phone: phone(Duration.zero), now: _now));
      expect((point['fromTarget'], point['phoneLatitude'], point['phoneAccuracy']), (true, -6.601, 4));
      expect(sent(testPoint(0)).keys, isNot(contains('fromTarget')));
    });
  });

  testWidgets('edit: titik dari penugasan tidak bisa digeser', (tester) async {
    Future<void> open(GeoPoint p) async {
      await tester.pumpWidget(MaterialApp(
          key: UniqueKey(),
          home: EditGeoDataScreen(
              geoData: testRecord('g1').copyWith(points: [p]), project: _project)));
      await tester.pumpAndSettle();
    }

    await open(targetPoint(testTarget('P1', latitude: 0, longitude: 100), now: _now));
    expect(find.text('Move the point'), findsNothing);
    expect(find.text('Location set by the assignment.'), findsOneWidget);
    await open(testPoint(0));
    expect(find.text('Move the point'), findsOneWidget);
  });

  testWidgets('form: ID terkunci, menang atas pin, dan ikut tersimpan', (tester) async {
    await PinnedValuesService().savePinnedValue('p1', 'Plot ID', 'P2');
    var saved = <String, dynamic>{};
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: Form(
                    child: DynamicForm(
                        formFields: _project.formFields,
                        projectId: 'p1',
                        applyDefaults: true,
                        lockedValues: const {'Plot ID': 'P1'},
                        onSaved: (d) => saved = Map.of(d)))))));
    await tester.pumpAndSettle();
    expect(find.text('P1'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(saved['Plot ID'], 'P1');
  });

  testWidgets('edit titik tugas: ID tetap terkunci; titik biasa tidak', (tester) async {
    Future<void> open(GeoData record) async {
      await tester.pumpWidget(MaterialApp(
          key: UniqueKey(),
          home: EditGeoDataScreen(
              geoData: record, project: _project, loadAssignment: (_) async => testAssignment('a'))));
      await tester.pumpAndSettle();
    }

    final record = testRecord('g1', formData: {'Plot ID': 'P1'});
    await open(record.copyWith(targetId: 'id-P1'));
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    await open(record);
    expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
  });

  group('tombol Record', () {
    late FakeAssignmentSource source;
    RecordTarget? recorded;

    void target(AssignmentTarget t, {AssignmentStatus status = AssignmentStatus.active}) =>
        source.views = [
          AssignmentView(testAssignment('a', status: status), [t], username: 'budi')
        ];

    setUp(() {
      recorded = null;
      source = FakeAssignmentSource([]);
    });

    Future<void> tapRecord(WidgetTester tester, {void Function()? beforeRecord}) async {
      await tester.pumpWidget(MaterialApp(
          key: UniqueKey(),
          home: AssignmentDetailScreen(
              assignmentId: 'a',
              source: source,
              refresh: () async => AssignmentRefresh.done,
              changes: ValueNotifier(0),
              locations: () => const Stream.empty(),
              mapBuilder: (_, __) => const SizedBox(),
              loadProject: (_) async => _project,
              recordScreen: (_, t) {
                recorded = t;
                return const Text('form');
              },
              now: () => _now)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show list'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('P1'));
      await tester.pumpAndSettle();
      beforeRecord?.call();
      await tester.tap(find.text('Record'));
      await tester.pumpAndSettle();
    }

    testWidgets('membuka form dengan kode di isian yang ditentukan server', (tester) async {
      target(testTarget('P1'));
      await tapRecord(tester);
      expect(recorded!.target.id, 'id-P1');
      expect(recorded!.lockedValues, {'Plot ID': 'P1'});
      expect(recorded!.maxDistance, 30);
    });

    testWidgets('ditolak: langsung bisa direkam lagi', (tester) async {
      target(testTarget('P1', status: TargetStatus.rejected, doneBy: 'budi'));
      await tapRecord(tester);
      expect(recorded, isNotNull);
    });

    testWidgets('sudah direkam rekan: dikonfirmasi dulu', (tester) async {
      target(testTarget('P1', status: TargetStatus.submitted, doneBy: 'siti'));
      await tapRecord(tester);
      expect(find.textContaining('siti already recorded this target'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(recorded, isNull);

      await tapRecord(tester);
      await tester.tap(find.text('Record again'));
      await tester.pumpAndSettle();
      expect(recorded, isNotNull);
    });

    testWidgets('ditutup saat info target terbuka: tidak bisa direkam', (tester) async {
      target(testTarget('P1'));
      await tapRecord(tester,
          beforeRecord: () => target(testTarget('P1'), status: AssignmentStatus.completed));
      expect(recorded, isNull);
      expect(find.text('This assignment is closed.'), findsWidgets);
    });
  });

  group('layar pengumpulan data', () {
    const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
    const compass = MethodChannel('hemanthraj/flutter_compass');

    setUp(() {
      final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      m.setMockMethodCallHandler(compass, (_) async => null);
      m.setMockMethodCallHandler(
          permissions,
          (c) async => c.method == 'requestPermissions'
              ? {for (final p in c.arguments as List) p: 0}
              : 0);
    });

    String draft(String note) => jsonEncode(CollectionDraft(
            points: [testPoint(0)], formData: {'Catatan': note}, savedAt: _now)
        .toJson());

    Future<void> settle(WidgetTester tester, [int rounds = 4]) async {
      for (var i = 0; i < rounds; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(seconds: 1));
        final cont = find.widgetWithText(TextButton, 'Continue');
        if (cont.evaluate().isNotEmpty) await tester.tap(cont.last);
      }
      await tester.pump();
    }

    group('Record dengan GPS', () {
      const gps = MethodChannel('flutter.baseflow.com/geolocator');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const updates = MethodChannel('flutter.baseflow.com/geolocator_updates');
      setUp(() => messenger.setMockMethodCallHandler(updates, (_) async => null));
      tearDown(() {
        messenger.setMockMethodCallHandler(gps, null);
        messenger.setMockMethodCallHandler(updates, null);
      });

      Future<void> openAt(WidgetTester tester, double latitude,
          {int maxDistance = 30,
          Map<String, Object> prefs = const {},
          bool withTarget = true,
          double speed = 0,
          Duration age = Duration.zero}) async {
        var asked = 0;
        SharedPreferences.setMockInitialValues({'bg_location_rationale_declined': true, ...prefs});
        messenger.setMockMethodCallHandler(
            permissions,
            (c) async => c.method == 'requestPermissions'
                ? {for (final p in c.arguments as List) p: 1}
                : 1);
        messenger.setMockMethodCallHandler(
            gps,
            (c) async => switch (c.method) {
                  'isLocationServiceEnabled' => true,
                  'checkPermission' || 'requestPermission' => 3,
                  _ => {
                      'latitude': latitude,
                      'longitude': 106.81,
                      'accuracy': 5.0,
                      'speed': speed,
                      // Fix pertama bisa sudah lama; setiap permintaan berikutnya fix baru.
                      'timestamp': DateTime.now()
                              .subtract(asked == 0 ? age : Duration.zero)
                              .millisecondsSinceEpoch +
                          asked++,
                    },
                });
        await tester.runAsync(() async {
          await useTestSqlite();
          await DatabaseService().saveProject(_project);
        });
        await tester.pumpWidget(MaterialApp(
            home: DataCollectionScreen(
                project: _project,
                target: !withTarget
                    ? null
                    : RecordTarget(
                        testTarget('P1', latitude: -6.6, longitude: 106.81), 'Plot ID',
                        maxDistance: maxDistance))));
        await settle(tester, 16);
      }

      /// Sampai pemberitahuan berikutnya tampil (yang ini hanya 1 detik).
      Future<void> flash(WidgetTester tester) async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> close(WidgetTester tester) async {
        await tester.pumpWidget(const SizedBox());
        ConnectivityService().stopMonitoring();
        await tester.pump(const Duration(seconds: 20));
      }

      testWidgets('di dekat target: form langsung terbuka', (tester) async {
        await openAt(tester, -6.6001); // 11 m
        expect(find.text('Survey data'), findsOneWidget);
        await close(tester);
      });

      testWidgets('tersimpan di lokasi target dengan ID-nya; draft target lain tidak terbawa',
          (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await openAt(tester, -6.6001, prefs: {
          'collection_draft_p1': draft('milik project'),
          'collection_draft_p1@id-P2': draft('milik P2'),
          'collection_draft_p1@id-P1': draft('milik P1'),
        });
        expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
        expect(find.text('milik P1'), findsOneWidget);
        expect(find.text('Save & next'), findsNothing);

        await settle(tester, 8); // pemberitahuan draft hilang sendiri, tombol Save bisa ditekan
        await tester.tap(find.text('Save'));
        await settle(tester, 12);
        final records = await tester.runAsync(() => DatabaseService().loadGeoData('p1'));
        expect(records!.single.targetId, 'id-P1');
        expect(records.single.formData, {'Plot ID': 'P1', 'Catatan': 'milik P1'});
        // Draft versi lama berisi titik GPS; yang dipakai tetap lokasi target.
        final point = records.single.points.single;
        expect((point.latitude, point.longitude, point.fromTarget), (-6.6, 106.81, true));
        expect((point.phoneLatitude, point.phoneAccuracy), (-6.6001, 5.0));
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey('collection_draft_p1@id-P1'), isFalse);
        expect(prefs.containsKey('collection_draft_p1@id-P2'), isTrue);
        await close(tester);
      });

      testWidgets('tanpa target: titik dirata-rata; Use now memakai yang sudah ada',
          (tester) async {
        await openAt(tester, -6.6, withTarget: false);
        await tester.tap(find.text('Add point'));
        await tester.pump();
        expect(find.textContaining('Averaging GPS for 10 s'), findsOneWidget);
        await settle(tester, 3);
        await tester.tap(find.text('Use now'));
        await flash(tester);
        expect(find.textContaining(RegExp(r'added from GPS \(average of [2-5] fixes, ±5\.0 m\)')),
            findsOneWidget);
        await close(tester);
      });

      testWidgets('tanpa target: HP lama diam tetap mengukur ulang, bukan titik manual',
          (tester) async {
        await openAt(tester, -6.6, withTarget: false, age: const Duration(minutes: 2));
        await tester.tap(find.text('Add point'));
        await settle(tester, 11);
        expect(find.textContaining('added from GPS (average of'), findsOneWidget);
        await close(tester);
      });

      testWidgets('tanpa target: sambil berjalan titik tidak ditambahkan', (tester) async {
        await openAt(tester, -6.6, withTarget: false, speed: 1.4); // m/s
        await tester.tap(find.text('Add point'));
        await settle(tester, 11);
        expect(find.textContaining('The phone was moving'), findsOneWidget);
        expect(find.textContaining('added from GPS'), findsNothing);
        await close(tester);
      });

      testWidgets('tanpa target: rata-rata dimatikan di setelan', (tester) async {
        await openAt(tester, -6.6, withTarget: false);
        await GpsSettingsService().update(
            GpsSettingsService().settings.copyWith(phoneAverageSeconds: 0));
        addTearDown(() => GpsSettingsService().update(GpsSettings.defaults()));
        await tester.tap(find.text('Add point'));
        await flash(tester);
        expect(find.textContaining('added from GPS (±5.0 m)'), findsOneWidget);
        await close(tester);
      });

      testWidgets('batas tugas yang lebih longgar membuka form', (tester) async {
        await openAt(tester, -6.602, maxDistance: 300);
        expect(find.text('Survey data'), findsOneWidget);
        await close(tester);
      });

      testWidgets('masih jauh: form terkunci, peta menampilkan jaraknya', (tester) async {
        await openAt(tester, -6.602); // 222 m
        expect(find.text('Survey data'), findsNothing);
        expect(find.text('You are 222 m from this target. The form opens within 30 m.'),
            findsOneWidget);
        await tester.tap(find.text('Fill in the form'));
        await settle(tester);
        await tester.tap(find.byTooltip('Save data'));
        await settle(tester);
        expect(find.text('Survey data'), findsNothing);
        await close(tester);
      });
    });

    testWidgets('target tanpa koordinat: titik tetap diambil di lapangan', (tester) async {
      SharedPreferences.setMockInitialValues({'bg_location_rationale_declined': true});
      await tester.runAsync(() async {
        await useTestSqlite();
        await DatabaseService().saveProject(_project);
      });
      await tester.pumpWidget(MaterialApp(
          home: DataCollectionScreen(
              project: _project, target: RecordTarget(testTarget('P1'), 'Plot ID'))));
      await settle(tester, 16);
      expect(find.text('Add point'), findsOneWidget);
      expect(find.text('Fill in the form'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      ConnectivityService().stopMonitoring();
      await tester.pump(const Duration(seconds: 20));
    });

    testWidgets('tanpa GPS: form tidak terbuka', (tester) async {
      SharedPreferences.setMockInitialValues({'bg_location_rationale_declined': true});
      await tester.runAsync(() async {
        await useTestSqlite();
        await DatabaseService().saveProject(_project);
      });
      await tester.pumpWidget(MaterialApp(
          home: DataCollectionScreen(
              project: _project,
              target: RecordTarget(
                  testTarget('P1', latitude: -6.6, longitude: 106.81), 'Plot ID'))));
      await settle(tester, 16);
      expect(find.text('Add point'), findsNothing);
      expect(find.byTooltip('Undo last point'), findsNothing);
      await tester.tap(find.text('Fill in the form'));
      await settle(tester);
      expect(find.text('Survey data'), findsNothing);
      expect(find.textContaining('Waiting for GPS.'), findsWidgets);

      await tester.pumpWidget(const SizedBox());
      ConnectivityService().stopMonitoring();
      await tester.pump(const Duration(seconds: 20));
    });
  });
}
