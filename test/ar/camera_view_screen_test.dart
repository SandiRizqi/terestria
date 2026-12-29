import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/route_result.dart';
import 'package:geoform_app/screens/ar/camera_view_screen.dart';
import 'package:geoform_app/screens/ar/widgets/camera_inset_map.dart';
import 'package:geoform_app/screens/ar/widgets/camera_overlays.dart';
import 'package:geoform_app/screens/ar/widgets/field_labels.dart';
import 'package:geoform_app/screens/navigation/widgets/instruction_bar.dart';
import 'package:geoform_app/services/ar/ar_platform.dart';
import 'package:geoform_app/services/ar/ar_mesh.dart';
import 'package:geoform_app/services/ar/record_scene.dart';
import 'package:geoform_app/services/navigation_progress.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/ar_fixtures.dart';
import '../support/sqlite_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const session = '${ArPlatform.viewType}_1';
  final calls = <MethodCall>[];
  MockStreamHandlerEventSink? native;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    native = null;
    messenger.setMockMethodCallHandler(const MethodChannel(ArPlatform.channelName), (_) async => 1);
    messenger.setMockMethodCallHandler(const MethodChannel(session), (c) async {
      calls.add(c);
      return null;
    });
  });

  NavigationProgress progress({GeoPoint? gps, RouteResult? route, bool calculating = false, bool off = false}) =>
      NavigationProgress(
        gps: gps ?? gpsAt(0, 15),
        route: route ?? testRoute,
        destination: testRoute.latLngs.last,
        isNavigating: true,
        isCalculating: calculating,
        isOffRoute: off,
      );

  late ValueNotifier<NavigationProgress> state;

  Future<void> open(WidgetTester t, {Size size = const Size(412, 915), double text = 1, CameraFieldData? data}) async {
    await t.runAsync(useTestSqlite);
    // Dibuat di dalam test: pengatur waktu tiruan hanya mengurus aliran yang dibuat di sini.
    messenger.setMockStreamHandler(
        const EventChannel('$session/frames'), MockStreamHandler.inline(onListen: (_, s) {
          native = s;
        }));
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    state = ValueNotifier(data == null ? progress() : NavigationProgress(gps: gpsAt(0, 0)));
    await t.pumpWidget(MaterialApp(
      builder: (c, child) =>
          MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(text)), child: child!),
      home: Builder(
        builder: (c) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push(
                c,
                MaterialPageRoute<void>(
                    builder: (_) => CameraViewScreen(
                        progress: state,
                        data: data,
                        useTexture: true,
                        compass: Stream.periodic(const Duration(milliseconds: 50),
                            (_) => CompassEvent.fromList([0, 0, 10]))))),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('Open'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> frames(WidgetTester t, {double azimuth = 0, int count = 20, String tracking = 'normal'}) async {
    for (var i = 0; i < count; i++) {
      native!.success(arFrameMap(azimuth: azimuth, tracking: tracking));
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pump(const Duration(milliseconds: 250));
  }

  Future<void> leave(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  }

  Iterable<MethodCall> sent(String method) => calls.where((c) => c.method == method);

  testWidgets('garis rute, petunjuk belok, tanda belokan, dan peta kecil di kanan atas', (t) async {
    await open(t);
    await frames(t);
    final meshes = (sent('setMeshes').last.arguments as Map)['meshes'] as List;
    expect(meshes, isNotEmpty);
    expect(sent('setTransform'), isNotEmpty);
    expect(find.byType(InstructionBar), findsOneWidget);
    expect(find.descendant(of: find.byType(InstructionBar), matching: find.text('35 m')), findsOneWidget);
    expect(find.text('Turn right • Jl. Kebun 4'), findsOneWidget);
    expect(find.widgetWithText(RouteSign, '35 m'), findsOneWidget);
    expect(find.text('135 m left'), findsOneWidget);
    final map = t.getRect(find.byType(CameraInsetMap));
    expect(map.right, 400);
    expect(map.top, lessThan(915 / 3));
    expect(find.byType(TurnHintArrow), findsNothing);
    await leave(t);
  });

  testWidgets('ditutup: aliran kamera berhenti sebelum sesi native dilepas', (t) async {
    await open(t);
    final order = <String>[];
    messenger.setMockMethodCallHandler(const MethodChannel('$session/frames'), (c) async {
      order.add(c.method);
      return null;
    });
    messenger.setMockMethodCallHandler(const MethodChannel(session), (c) async {
      order.add(c.method);
      return null;
    });
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    // Terbalik: native sudah melepas alirannya, `cancel` gagal, dan Crashlytics mencatat crash.
    expect(order, ['cancel', 'dispose']);
    await leave(t);
  });

  testWidgets('menghadap ke samping: panah menunjuk ke arah rute', (t) async {
    await open(t);
    await frames(t);
    await frames(t, azimuth: 290);
    // Kompas tiruan tetap 0, jadi hanya arah AR yang berubah selama beberapa frame.
    expect(find.text('Route is on your right'), findsOneWidget);
    await leave(t);
  });

  testWidgets('hitung ulang menghapus garis lama', (t) async {
    await open(t);
    await frames(t);
    state.value = progress(calculating: true);
    await frames(t, count: 3);
    expect((sent('setMeshes').last.arguments as Map)['meshes'], isEmpty);
    expect(find.text('Finding a new route'), findsOneWidget);
    state.value = progress();
    await frames(t, count: 3);
    expect((sent('setMeshes').last.arguments as Map)['meshes'], isNotEmpty);
    await leave(t);
  });

  testWidgets('status awal, lalu hilang setelah kamera siap', (t) async {
    await open(t);
    expect(find.text('Move your phone slowly to start'), findsOneWidget);
    await frames(t);
    expect(find.text('Look around while walking'), findsOneWidget);
    await frames(t, tracking: 'limited', count: 2);
    expect(find.text('Tracking lost. Point at the ground ahead'), findsOneWidget);
    await leave(t);
  });

  testWidgets('Adjust position memutar garis dan bisa dikembalikan ke kompas', (t) async {
    await open(t);
    await frames(t);
    double yaw() => (sent('setTransform').last.arguments as Map)['yaw'] as double;
    final before = yaw();
    await t.tap(find.byTooltip('Adjust position'));
    await t.pump();
    for (var i = 0; i < 5; i++) {
      await t.tap(find.byTooltip('Turn line right'));
    }
    await frames(t);
    expect((yaw() - before).abs(), closeTo(10 * 3.14159 / 180, 0.02));
    double x() => (sent('setTransform').last.arguments as Map)['x'] as double;
    final beside = x();
    await t.tap(find.byTooltip('Move line right'));
    await frames(t, count: 80);
    expect(x() - beside, closeTo(1, 0.1));
    await t.tap(find.text('Reset'));
    await frames(t, count: 80);
    expect(yaw(), closeTo(before, 0.02));
    await t.tap(find.text('Done'));
    await t.pump();
    expect(find.text('Close'), findsOneWidget);
    await leave(t);
  });

  testWidgets('peta kecil dan Close kembali ke peta; rute dihapus juga menutup', (t) async {
    for (final act in [
      () => t.tap(find.byType(CameraInsetMap)),
      () => t.tap(find.text('Close')),
      () async => state.value = const NavigationProgress(),
    ]) {
      await open(t);
      await frames(t, count: 5);
      await act();
      await t.pumpAndSettle();
      expect(find.byType(CameraViewScreen), findsNothing);
      expect(sent('dispose'), isNotEmpty);
      await leave(t);
      calls.clear();
    }
  });

  testWidgets('berkendara menutup layar dengan penjelasan', (t) async {
    await open(t);
    await frames(t, count: 5);
    final now = DateTime.now();
    for (final s in [0, 2, 4]) {
      state.value = progress(gps: gpsAt(0, 15, speed: 30, at: now.add(Duration(seconds: s))));
    }
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(CameraViewScreen), findsNothing);
    expect(find.text('Camera view closed. It is for walking only.'), findsOneWidget);
    await leave(t);
  });

  testWidgets('ruang AR dimulai ulang (interupsi iPhone): arah lama dibuang', (t) async {
    await open(t);
    await frames(t);
    await t.tap(find.byTooltip('Adjust position'));
    await t.pump();
    for (var i = 0; i < 5; i++) {
      await t.tap(find.byTooltip('Turn line right'));
    }
    await frames(t);
    double yaw() => (sent('setTransform').last.arguments as Map)['yaw'] as double;
    final turned = yaw();
    calls.clear();
    native!.success({...arFrameMap(), 'restarted': true});
    await t.pump();
    expect((sent('setMeshes').first.arguments as Map)['meshes'], isEmpty);
    await frames(t);
    expect((yaw() - turned).abs(), closeTo(10 * 3.14159 / 180, 0.02));
    await leave(t);
  });

  testWidgets('kamera berhenti: Try again membuka kamera baru', (t) async {
    await open(t);
    await frames(t);
    native!.error(code: 'sessionFailed', message: 'x');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Camera view stopped'), findsOneWidget);
    calls.clear();
    await t.tap(find.text('Try again'));
    await t.pump(const Duration(milliseconds: 300));
    expect(sent('dispose').length, 1);
    expect(find.text('Camera view stopped'), findsNothing);
    await frames(t);
    expect((sent('setMeshes').last.arguments as Map)['meshes'], isNotEmpty);
    await leave(t);
  });

  testWidgets('kamera pulih sendiri: pesan galat hilang', (t) async {
    await open(t);
    native!.error(code: 'cameraUnavailable', message: 'x');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Camera view stopped'), findsOneWidget);
    await frames(t, count: 2);
    expect(find.text('Camera view stopped'), findsNothing);
    await leave(t);
  });

  testWidgets('kembali dari latar: garis lama dihapus dulu, lalu digambar lagi', (t) async {
    await open(t);
    await frames(t);
    calls.clear();
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
    expect((sent('setMeshes').single.arguments as Map)['meshes'], isEmpty);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await frames(t);
    expect((sent('setMeshes').last.arguments as Map)['meshes'], isNotEmpty);
    await leave(t);
  });

  testWidgets('kamera ditolak: penjelasan dan jalan kembali', (t) async {
    await open(t);
    native!.error(code: 'cameraDenied', message: 'x');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Camera access is off'), findsOneWidget);
    expect(find.text('Open settings'), findsOneWidget);
    await t.tap(find.text('Back to map'));
    await t.pumpAndSettle();
    expect(find.byType(CameraViewScreen), findsNothing);
    await leave(t);
  });

  for (final (size, text) in [
    (const Size(360, 640), 1.0),
    (const Size(360, 640), 2.0),
    (const Size(800, 360), 1.0),
    (const Size(800, 360), 1.5),
  ]) {
    testWidgets('muat tanpa luapan di $size teks x$text', (t) async {
      final handle = t.ensureSemantics();
      await open(t, size: size, text: text);
      await frames(t, azimuth: 180);
      expect(t.takeException(), isNull);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await t.tap(find.byTooltip('Adjust position'));
      await frames(t, count: 2);
      expect(t.takeException(), isNull);
      state.value = progress(gps: gpsAt(0, 15, accuracy: 22), off: true);
      await frames(t, count: 2);
      expect(t.takeException(), isNull);
      handle.dispose();
      await leave(t);
    });
  }

  group('data project', () {
    final opened = <Object>[];
    var revision = Object();
    late List<FieldFeature> records;
    FieldFeature point(String name, double e, double n, {bool layer = false}) => FieldFeature(
          id: name,
          name: name,
          shape: FieldShape.point,
          parts: [
            [testFrame.toLatLng(GroundPoint(e, n))]
          ],
          color: const Color(0xFFCC0000),
          source: layer ? null : name,
        );
    CameraFieldData data({bool fails = false}) => CameraFieldData(
          around: (_) async => fails ? throw StateError('x') : records,
          revision: () => revision,
          open: (s) async => opened.add(s),
        );

    setUp(() {
      opened.clear();
      records = [point('Tree 12', 0, 20), point('Far tree', 80, 0), point('Too far', 0, 140)];
    });

    List<Object?> meshes() => (sent('setMeshes').last.arguments as Map)['meshes'] as List;

    testWidgets('record di sekitar tergambar; ketuk labelnya membuka detail', (t) async {
      final handle = t.ensureSemantics();
      await open(t, data: data());
      await frames(t);
      expect(meshes(), isNotEmpty);
      expect(find.text('2 features nearby'), findsOneWidget);
      expect(find.byType(InstructionBar), findsNothing);
      expect(find.byType(CameraInsetMap), findsOneWidget);
      expect(find.bySemanticsLabel('Tree 12, 20 m'), findsOneWidget);
      await t.tap(find.text('Tree 12'));
      await t.pump();
      expect(opened, ['Tree 12']);
      handle.dispose();
      await leave(t);
    });

    testWidgets('data dihapus: penanda hilang dan tertulis kosong', (t) async {
      await open(t, data: data());
      await frames(t);
      records = [];
      revision = Object();
      await frames(t, count: 8);
      expect(find.text('Nothing within 125 m'), findsOneWidget);
      expect(meshes(), isEmpty);
      await leave(t);
    });

    testWidgets('label bertumpuk membuka daftar; layer tidak punya detail', (t) async {
      records = [point('Tree 1', 0, 20), point('Tree 2', 0.2, 21), point('Drain', 0.3, 22, layer: true)];
      await open(t, data: data());
      await frames(t);
      expect(find.byType(FieldLabel), findsOneWidget);
      expect(find.text('20 m, 2 more'), findsOneWidget);
      await t.tap(find.byType(FieldLabel));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('3 features here'), findsOneWidget);
      expect(find.text('22 m, map layer'), findsOneWidget);
      await t.tap(find.text('Tree 2'));
      await t.pump(const Duration(milliseconds: 400));
      expect(opened, ['Tree 2']);
      await leave(t);
    });

    testWidgets('label di tepi layar tetap utuh; jarak per meter', (t) async {
      records = [point('Edge tree', 4.8, 18), point('Near', -0.3, 0.5)];
      await open(t, data: data());
      await frames(t);
      final label = t.getRect(find.widgetWithText(FieldLabel, 'Edge tree'));
      expect(label.right, lessThanOrEqualTo(412));
      expect(find.text('19 m'), findsOneWidget);
      expect(fieldDistance(0.4), 'less than 1 m');
      await leave(t);
    });

    testWidgets('lebih dari 300: jumlah aslinya tertulis', (t) async {
      records = [for (var i = 0; i < 310; i++) point('T$i', i / 100, 20)];
      await open(t, data: data());
      await frames(t);
      expect(find.text('Showing the nearest 300 of 310'), findsOneWidget);
      await leave(t);
    });

    testWidgets('label tidak pernah di balik peta kecil atau bar status, dan bisa diketuk', (t) async {
      t.view.padding = const FakeViewPadding(top: 47);
      records = [point('Corner', 4.2, 18)];
      await open(t, data: data());
      native!.success(arFrameMap());
      // Kamera menunduk sedikit demi sedikit: objek naik melewati peta kecil sampai ke tepi atas layar.
      var seen = 0;
      for (var pitch = 0.0; pitch <= 34; pitch += 2) {
        for (var i = 0; i < 4; i++) {
          native!.success(arFrameMap(pitch: pitch));
          await t.pump(const Duration(milliseconds: 50));
        }
        final label = find.byType(FieldLabel);
        if (label.evaluate().isEmpty) continue;
        seen++;
        final box = t.getRect(label);
        expect(box.overlaps(t.getRect(find.byType(CameraInsetMap))), isFalse, reason: 'pitch $pitch: $box');
        expect(box.top, greaterThanOrEqualTo(47), reason: 'pitch $pitch');
        final chip = find.byType(ArStatusChip);
        if (chip.evaluate().isNotEmpty) expect(box.overlaps(t.getRect(chip)), isFalse, reason: 'pitch $pitch: $box');
      }
      expect(seen, greaterThan(10));
      native!.success(arFrameMap(pitch: 24));
      await t.pump(const Duration(milliseconds: 250));
      await t.pump(const Duration(milliseconds: 250));
      await t.tap(find.byType(FieldLabel));
      expect(opened, ['Corner']);
      await leave(t);
    });

    testWidgets('ketuk di mana pun pada peta kecil langsung kembali ke peta', (t) async {
      for (final at in [Offset.zero, const Offset(-60, -70), const Offset(60, -70), const Offset(60, 70)]) {
        await open(t, data: data());
        await frames(t, count: 5);
        await t.tapAt(t.getCenter(find.byType(CameraInsetMap)) + at);
        await t.pumpAndSettle();
        expect(find.byType(CameraViewScreen), findsNothing, reason: '$at');
        await leave(t);
      }
    });

    testWidgets('gagal memuat tertulis di panel', (t) async {
      await open(t, data: data(fails: true));
      await frames(t);
      expect(find.text('Could not load the data'), findsOneWidget);
      await leave(t);
    });

    testWidgets('halaman lain di atasnya melepas kamera, lalu kembali seperti semula', (t) async {
      await open(t, data: data());
      await frames(t);
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('Edit'))));
      await t.pumpAndSettle();
      expect(sent('dispose').length, 1);
      calls.clear();
      nav.pop();
      await t.pumpAndSettle();
      await frames(t);
      expect(meshes(), isNotEmpty);
      expect(find.text('Tree 12'), findsOneWidget);
      await leave(t);
    });

    for (final (size, text) in [
      (const Size(360, 640), 1.0),
      (const Size(360, 640), 2.0),
      (const Size(800, 360), 1.0),
      (const Size(800, 360), 1.5),
    ]) {
      testWidgets('muat tanpa luapan di $size teks x$text', (t) async {
        final handle = t.ensureSemantics();
        await open(t, size: size, text: text, data: data());
        await frames(t);
        expect(t.takeException(), isNull);
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        await t.tap(find.byTooltip('Adjust position'));
        await frames(t, count: 2);
        expect(find.text('Match the markers to the ground.'), findsOneWidget);
        expect(t.takeException(), isNull);
        handle.dispose();
        await leave(t);
      });
    }
  });
}
