import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/ar/ar_mesh.dart';
import 'package:geoform_app/services/ar/ar_platform.dart';
import 'package:geoform_app/widgets/ar/ar_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const main = MethodChannel(ArPlatform.channelName);
  const view = MethodChannel('${ArPlatform.viewType}_7');
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    messenger.setMockMethodCallHandler(main, (c) async {
      calls.add(c);
      return c.method == 'create' ? 7 : null;
    });
    messenger.setMockMethodCallHandler(view, (c) async {
      calls.add(c);
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(main, null);
    messenger.setMockMethodCallHandler(view, null);
  });

  List<String> names() => [for (final c in calls) c.method];
  void lifecycle(WidgetTester t, List<AppLifecycleState> s) => s.forEach(t.binding.handleAppLifecycleStateChanged);

  testWidgets('membuat sesi sekali, berhenti di latar, lanjut di depan, ditutup saat dilepas', (t) async {
    ArController? c;
    await t.pumpWidget(MaterialApp(home: ArView(useTexture: true, onCreated: (v) => c = v)));
    await t.pumpAndSettle();
    expect(c, isNotNull);
    expect(find.byType(Texture), findsOneWidget);

    lifecycle(t, [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
    lifecycle(t, [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await t.pump();
    expect(names(), ['create', 'pause', 'resume']);

    await t.pumpWidget(const SizedBox());
    expect(names().last, 'dispose');
  });

  testWidgets('ukuran layar berubah: sesi yang sama disesuaikan', (t) async {
    addTearDown(t.view.reset);
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(MaterialApp(home: ArView(useTexture: true, onCreated: (_) {})));
    await t.pumpAndSettle();
    t.view.physicalSize = const Size(800, 400);
    await t.pumpAndSettle();
    expect(names(), ['create', 'resize']);
    expect(calls.last.arguments, {'width': 800, 'height': 400});
  });

  testWidgets('gagal membuka kamera dilaporkan', (t) async {
    messenger.setMockMethodCallHandler(main, (c) async => throw PlatformException(code: 'cameraDenied'));
    Object? error;
    await t.pumpWidget(MaterialApp(home: ArView(useTexture: true, onCreated: (_) {}, onError: (e) => error = e)));
    await t.pumpAndSettle();
    expect((error! as PlatformException).code, 'cameraDenied');
  });

  test('ketersediaan: nama tidak dikenal dan plugin yang tidak ada', () async {
    messenger.setMockMethodCallHandler(main, (c) async => 'needsInstall');
    expect(await ArPlatform.availability(), ArAvailability.needsInstall);
    messenger.setMockMethodCallHandler(main, (c) async => 'baru');
    expect(await ArPlatform.availability(), ArAvailability.unknown);
    messenger.setMockMethodCallHandler(main, null);
    expect(await ArPlatform.availability(), ArAvailability.unsupported);
  });

  test('warna objek dikirim sebagai ARGB', () {
    final m = ArMesh(positions: Float32List(9), indices: Int32List(3), color: const Color(0x80112233)).toMap();
    expect(m['color'], 0x80112233);
  });
}
