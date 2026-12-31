import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/models/sync_conflict.dart';
import 'package:geoform_app/screens/project/edit_geo_data_screen.dart';
import 'package:geoform_app/screens/project/project_detail_screen.dart';
import 'package:geoform_app/services/auto_sync_service.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/storage_service.dart';
import 'package:geoform_app/utils/unreadable_records.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _project = Project(
  id: 'p1',
  name: 'Blok C',
  description: '',
  geometryType: GeometryType.point,
  formFields: [
    FormFieldModel(id: 'a', label: 'Plot', type: FieldType.text),
    FormFieldModel(id: 'b', label: 'Tinggi', type: FieldType.decimal),
    FormFieldModel(id: 'c', label: 'Sehat', type: FieldType.checkbox),
    FormFieldModel(id: 'd', label: 'Tanggal', type: FieldType.date),
    FormFieldModel(id: 'e', label: 'Foto', type: FieldType.photo),
  ],
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  isSynced: true,
);

final _v1 = DateTime.utc(2026, 5), _v2 = DateTime.utc(2026, 6);

GeoData _record({String plot = 'A1', DateTime? version, bool synced = false}) => GeoData(
      id: 'g1',
      projectId: 'p1',
      formData: {'Plot': plot, 'Tinggi': 12.5},
      points: [GeoPoint(latitude: -6, longitude: 106, timestamp: DateTime.utc(2026))],
      collectedBy: 'andi',
      createdAt: DateTime.utc(2026),
      updatedAt: version ?? DateTime.utc(2026),
      isSynced: synced,
      serverUpdatedAt: version,
    );

class _Storage implements StorageService {
  _Storage(this.record);
  GeoData record;

  @override
  Future<GeoDataLoad> loadGeoDataListChecked(String projectId) async =>
      GeoDataLoad([record], unreadable: 0);
  @override
  Future<List<SyncConflict>> getSyncConflicts({String? projectId}) async => const [];
  @override
  Future<Project?> getProjectById(String projectId) async => _project;
  @override
  Future<GeoData?> getGeoDataById(String id) async => record;
  @override
  Future<void> saveGeoData(GeoData geoData) async => record = geoData;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<_Storage> open(WidgetTester tester, GeoData opened, {GeoData? stored}) async {
    tester.view.physicalSize = const Size(412, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final storage = _Storage(stored ?? opened);
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<bool>(
                        builder: (_) => EditGeoDataScreen(
                            geoData: opened,
                            project: _project,
                            storageService: storage,
                            loadAssignment: (_) async => null))),
                child: const Text('open')))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return storage;
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  group('Back saat mengedit', () {
    testWidgets('jawaban berubah: bertanya, dan Keep editing menyimpan isiannya', (tester) async {
      await open(tester, _record());
      await tester.enterText(find.byType(TextFormField).first, 'B2');
      await tester.pump();
      await back(tester);
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('B2'), findsOneWidget);
      await back(tester);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(EditGeoDataScreen), findsNothing);
    });

    testWidgets('tidak berubah, atau dikembalikan seperti semula: langsung tertutup',
        (tester) async {
      await open(tester, _record());
      await back(tester);
      expect(find.byType(EditGeoDataScreen), findsNothing);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'B2');
      await tester.enterText(find.byType(TextFormField).first, 'A1');
      await tester.pump();
      await back(tester);
      expect(find.byType(EditGeoDataScreen), findsNothing);
    });
  });

  group('versi server saat menyimpan edit', () {
    Future<GeoData> save(WidgetTester tester, GeoData opened, GeoData stored) async {
      final storage = await open(tester, opened, stored: stored);
      await tester.enterText(find.byType(TextFormField).first, 'B2');
      await tester.tap(find.byTooltip('Save changes'));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(storage.record.formData['Plot'], 'B2');
      expect(storage.record.isSynced, isFalse);
      return storage.record;
    }

    testWidgets('terunggah selama diedit: versi barunya ikut', (tester) async {
      final saved = await save(tester, _record(), _record(version: _v1, synced: true));
      expect(saved.serverUpdatedAt, _v1);
    });

    testWidgets('diubah orang lain selama diedit: versi lama dipertahankan, jadi konflik',
        (tester) async {
      final saved = await save(
          tester, _record(version: _v1), _record(plot: 'Z9', version: _v2, synced: true));
      expect(saved.serverUpdatedAt, _v1);
    });

    testWidgets('diubah orang lain sebelum versi server pernah terlihat: tetap konflik',
        (tester) async {
      final saved = await save(
          tester, _record(), _record(plot: 'Z9', version: _v2, synced: true));
      expect(saved.serverUpdatedAt!.isBefore(_v2), isTrue);
    });
  });

  testWidgets('layar project memuat ulang sesudah auto-sync', (tester) async {
    final storage = _Storage(_record());
    await tester.pumpWidget(
        MaterialApp(home: ProjectDetailScreen(project: _project, storageService: storage)));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('A1'), findsWidgets);
    storage.record = _record(plot: 'Z9', version: _v1, synced: true);
    AutoSyncService.instance.lastRun.value =
        AutoSyncRun(at: DateTime.now(), ok: true, summary: '');
    addTearDown(() => AutoSyncService.instance.lastRun.value = null);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Z9'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 20));
  });
}
