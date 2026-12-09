import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/models/sync_conflict.dart';
import 'package:geoform_app/screens/project/project_detail_screen.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/storage_service.dart';
import 'package:geoform_app/utils/unreadable_records.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/geo_fixtures.dart';

/// Record yang tersimpan tetapi tidak bisa dibaca dilewati satu per satu;
/// layar project memberi tahu jumlahnya (bukan daftar kosong). Jumlahnya dari
/// baris yang benar-benar dilewati — bukan selisih COUNT, yang salah lapor
/// bila sync menambah record di antara dua query.

final _project = Project(
  id: 'p1',
  name: 'Blok C',
  description: '',
  geometryType: GeometryType.line,
  formFields: [FormFieldModel(id: 'a', label: 'Plot', type: FieldType.text)],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  isSynced: true,
);

class _Storage implements StorageService {
  _Storage(this.unreadable, {this.records = const []});
  final int unreadable;
  final List<GeoData> records;

  @override
  Future<GeoDataLoad> loadGeoDataListChecked(String projectId) async =>
      GeoDataLoad(records, unreadable: unreadable);

  @override
  Future<List<SyncConflict>> getSyncConflicts({String? projectId}) async => const [];

  @override
  Future<int> getGeoDataCount(String projectId) async => 99; // tidak dipakai lagi

  @override
  Future<Project?> getProjectById(String projectId) async => _project;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester tester, int unreadable,
      {List<GeoData> records = const []}) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        home: ProjectDetailScreen(
            project: _project, storageService: _Storage(unreadable, records: records))));
    await tester.pump();
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 6));
  }

  testWidgets('record yang dilewati saat dibaca → pesan jumlahnya', (tester) async {
    await open(tester, 2);
    expect(find.text(unreadableRecordsMessage(2)), findsOneWidget);
    await close(tester);
  });

  testWidgets('semua terbaca → tanpa pesan (walau COUNT berbeda)', (tester) async {
    await open(tester, 0);
    expect(find.textContaining('could not be opened'), findsNothing);
    await close(tester);
  });

  test('GeoDataLoad: daftar & jumlah yang dilewati', () {
    final load = GeoDataLoad(<GeoData>[], unreadable: 3);
    expect(load.records, isEmpty);
    expect(load.unreadable, 3);
  });

  // tasks/spec-locimap-port.md P4 (G3): daftar memakai record tanpa titik; membaca titiknya
  // melempar assert, jadi test ini gagal bila layar menyentuh koordinat saat menggambar daftar.
  testWidgets('daftar record tanpa titik tampil dengan jumlah titiknya', (tester) async {
    final line = testRecord('g1', points: 12);
    await open(tester, 0, records: [line.withoutPoints(line.geometryStats)]);
    expect(tester.takeException(), isNull);
    // Kartu grid menampilkan jumlah titik dari statistik yang tersimpan.
    expect(find.text('12'), findsOneWidget);
    await close(tester);
  });
}
