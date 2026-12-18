import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/screens/data_collection/data_collection_screen.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/utils/map_center.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Layar collector tanpa posisi GPS (di test tidak ada GPS) membuka ikhtisar Indonesia,
/// bukan Jakarta (tasks/todo-fixes.md F4, F6). Test ini memasang layar sungguhan: gagal bila
/// layar berhenti memakai titik awal dari map_center.dart.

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

// permission_handler: semua izin ditolak, layanan lokasi mati.
const _permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
// Kompas: tidak ada sensor di test (stream kosong).
const _compass = MethodChannel('hemanthraj/flutter_compass');

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_compass, (call) async => null);
    // Penjelasan izin latar belakang sudah pernah dijawab: tidak muncul lagi.
    SharedPreferences.setMockInitialValues({'bg_location_rationale_declined': true});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_permissions, (call) async {
      switch (call.method) {
        case 'requestPermissions':
          return {for (final p in call.arguments as List) p: 0};
        default:
          return 0; // denied / disabled
      }
    });
  });
  tearDown(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_permissions, null);
    messenger.setMockMethodCallHandler(_compass, null);
  });

  testWidgets('izin lokasi ditolak: peta collector membuka ikhtisar Indonesia', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: DataCollectionScreen(project: _project)));
    // Spinner "Getting your location..." menunggu GPS paling lama 12 detik (D1); di test
    // tidak ada GPS, jadi waktunya dimajukan sampai batas itu lewat.
    for (var i = 0; i < 16; i++) {
      // Operasi I/O nyata (plugin, file) hanya selesai di luar waktu palsu test.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 1));
      final cont = find.widgetWithText(TextButton, 'Continue');
      if (cont.evaluate().isNotEmpty) {
        await tester.tap(cont); // dialog "Location is not available"
        await tester.pump();
      }
    }

    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.initialCenter, indonesiaOverview);
    expect(map.options.initialZoom, overviewZoom);

    // Peta yang terbuka di titik awal tidak memanggil onPositionChanged, jadi badge harus
    // disinkronkan saat peta siap; tanpa itu badge bisa berbeda dari tengah peta.
    expect(map.options.onMapReady, isNotNull);
    expect(find.text('No location yet'), findsOneWidget);

    // Mode ikuti GPS aktif sejak dibuka dan berhenti saat peta digeser.
    expect(find.byTooltip('Following your location (tap to stop)'), findsOneWidget);
    await tester.dragFrom(const Offset(150, 450), const Offset(-60, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('My location'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 6));
  });
}
