import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/app_reset/local_backup_service.dart';
import 'package:geoform_app/services/collection_draft_service.dart';
import 'package:geoform_app/models/sync_conflict.dart';
import 'package:geoform_app/services/tracking/tracking_session.dart';

final _t = DateTime.utc(2026, 9, 29, 3);

GeoPoint _p(double lon, double lat) =>
    GeoPoint(latitude: lat, longitude: lon, timestamp: _t);

void main() {
  late Directory tmp;

  setUp(() async => tmp = await Directory.systemTemp.createTemp('backup'));
  tearDown(() async => tmp.delete(recursive: true));

  test('ZIP berisi project, record, GeoJSON, foto tertunda & sesi tracking',
      () async {
    final photo = File('${tmp.path}/IMG_1.jpg')
      ..writeAsBytesSync(List<int>.generate(2048, (i) => i % 251));
    final project = Project(
      id: 'project-0001',
      name: 'Blok A/1',
      description: '',
      geometryType: GeometryType.point,
      formFields: [
        FormFieldModel(id: 'f', label: 'Photo', type: FieldType.photo),
      ],
      createdAt: _t,
      updatedAt: _t,
    );
    final records = [
      GeoData(
        id: 'rec-1',
        projectId: project.id,
        formData: {
          'Photo': [
            {'localPath': photo.path, 'name': 'IMG_1.jpg'},
            {'localPath': '${tmp.path}/gone.jpg', 'name': 'gone.jpg'},
            {'localPath': '${tmp.path}/up.jpg', 'serverKey': 'k1'},
          ],
        },
        points: [_p(106.8, -6.2)],
        createdAt: _t,
        updatedAt: _t,
      ),
      GeoData(
        id: 'rec-2',
        projectId: project.id,
        formData: const {},
        points: const [],
        createdAt: _t,
        updatedAt: _t,
        isSynced: true,
      ),
    ];
    final lineProject = Project(
      id: 'p2',
      name: 'Jalan',
      description: '',
      geometryType: GeometryType.line,
      formFields: const [],
      createdAt: _t,
      updatedAt: _t,
    );
    final session = TrackingSession(
      project: lineProject,
      startedAt: _t,
      points: [_p(106.8, -6.2), _p(106.801, -6.2)],
      state: SessionState.paused,
    );

    final service = LocalBackupService(
      loadProjects: () async => [project],
      loadRecords: (id) async => id == project.id ? records : const [],
      trackingSessions: () => [session],
      outputDir: () async => Directory('${tmp.path}/out'),
      now: () => DateTime(2026, 9, 29, 10, 5),
    );
    final progress = <String>[];
    final result =
        await service.create(username: 'sur.veyor', onProgress: progress.add);

    expect(p(result.file.path), 'terestria_backup_sur_veyor_20260929_1005.zip');
    expect(result.projects, 1);
    expect(result.records, 2);
    expect(result.unsyncedRecords, 1);
    expect(result.photos, 1);
    expect(result.missingPhotos.single, endsWith('gone.jpg'));
    expect(result.trackingSessions, 1);
    expect(progress, isNotEmpty);

    final archive =
        ZipDecoder().decodeBytes(result.file.readAsBytesSync());
    final names = archive.files.map((f) => f.name).toSet();
    expect(
        names,
        containsAll([
          'manifest.json',
          'README.txt',
          'projects/Blok_A_1/project.json',
          'projects/Blok_A_1/records.json',
          'projects/Blok_A_1/Blok_A_1.geojson',
          'projects/Blok_A_1/photos/rec-1/IMG_1.jpg',
          'tracking_sessions.json',
          'tracking_sessions.geojson',
        ]));

    // Foto utuh (disimpan tanpa kompresi).
    final img = archive.findFile('projects/Blok_A_1/photos/rec-1/IMG_1.jpg')!;
    expect(img.content, photo.readAsBytesSync());

    final manifest = jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.content)) as Map;
    expect(manifest['totals']['unsyncedRecords'], 1);
    expect(manifest['projects'][0]['recordsWithoutGeometry'], 1);

    final records2 = jsonDecode(utf8.decode(
        archive.findFile('projects/Blok_A_1/records.json')!.content)) as List;
    expect(records2.map((r) => r['id']), ['rec-1', 'rec-2']);

    final sessions = jsonDecode(utf8.decode(
        archive.findFile('tracking_sessions.geojson')!.content)) as Map;
    expect((sessions['features'] as List).single['geometry']['type'],
        'LineString');
  });

  test('draft koleksi (titik + isian belum disimpan) ikut cadangan', () async {
    final project = Project(
      id: 'project-0001',
      name: 'Blok A/1',
      description: '',
      geometryType: GeometryType.point,
      formFields: const [],
      createdAt: _t,
      updatedAt: _t,
    );
    final service = LocalBackupService(
      loadProjects: () async => [project],
      loadRecords: (_) async => const [],
      trackingSessions: () => const [],
      loadDrafts: () async => {
        project.id: CollectionDraft(
            points: [_p(106.8, -6.2)],
            formData: const {'Name': 'Pohon 7'},
            savedAt: _t),
        'deleted-project': CollectionDraft(
            points: const [], formData: const {'Note': 'x'}, savedAt: _t),
      },
      outputDir: () async => Directory('${tmp.path}/out'),
      now: () => DateTime(2026, 9, 30, 8),
    );

    final result = await service.create();

    expect(result.drafts, 2);
    final archive = ZipDecoder().decodeBytes(result.file.readAsBytesSync());
    final names = archive.files.map((f) => f.name).toSet();
    expect(
        names,
        containsAll([
          'projects/Blok_A_1/draft.json',
          'projects/Blok_A_1/draft.geojson',
          'drafts/deleted-project.json',
        ]));
    final draft = jsonDecode(utf8.decode(
        archive.findFile('projects/Blok_A_1/draft.json')!.content)) as Map;
    expect(draft['formData'], {'Name': 'Pohon 7'});
    final geo = jsonDecode(utf8.decode(
        archive.findFile('projects/Blok_A_1/draft.geojson')!.content)) as Map;
    expect((geo['features'] as List).single['geometry']['type'], 'Point');
    final manifest = jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.content)) as Map;
    expect(manifest['totals']['drafts'], 2);
  });

  test('konflik sync: versi server ikut cadangan (logout menghapusnya)',
      () async {
    final service = LocalBackupService(
      loadProjects: () async => const [],
      trackingSessions: () => const [],
      loadDrafts: () async => const {},
      loadConflicts: () async => [
        SyncConflict(
          geoDataId: 'g1',
          projectId: 'pA',
          serverJson: const {'id': 'g1', 'form_data': {'A': 'server'}},
          detectedAt: DateTime.utc(2026, 9, 30, 9),
        ),
      ],
      outputDir: () async => Directory('${tmp.path}/out'),
      now: () => DateTime(2026, 9, 30, 10),
    );

    final result = await service.create();

    expect(result.conflicts, 1);
    final archive = ZipDecoder().decodeBytes(result.file.readAsBytesSync());
    final conflicts = jsonDecode(
        utf8.decode(archive.findFile('conflicts.json')!.content)) as List;
    expect(conflicts.single['geoDataId'], 'g1');
    expect(conflicts.single['serverVersion']['form_data'], {'A': 'server'});
    final manifest = jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.content)) as Map;
    expect(manifest['totals']['conflicts'], 1);
  });

  test('gagal membaca → berkas setengah jadi dihapus & error diteruskan',
      () async {
    final out = Directory('${tmp.path}/out');
    final service = LocalBackupService(
      loadProjects: () async => throw const FileSystemException('disk'),
      trackingSessions: () => const [],
      outputDir: () async => out,
    );
    await expectLater(service.create(), throwsA(isA<FileSystemException>()));
    expect(out.listSync(), isEmpty);
  });

  test('safeName', () {
    expect(LocalBackupService.safeName('Blok A/1'), 'Blok_A_1');
    expect(LocalBackupService.safeName('  '), 'untitled');
    expect(LocalBackupService.safeName('Kebun-2'), 'Kebun-2');
  });

  test('ekspor satu project: hanya project, draft, sesi, dan konflik project itu', () async {
    Project mk(String id, String name) => Project(
          id: id,
          name: name,
          description: '',
          geometryType: GeometryType.line,
          formFields: const [],
          createdAt: _t,
          updatedAt: _t,
        );
    final a = mk('pA', 'Kebun A'), b = mk('pB', 'Kebun B');
    final service = LocalBackupService(
      loadProjects: () async => [a, b],
      loadRecords: (_) async => const [],
      trackingSessions: () => [
        TrackingSession(project: b, startedAt: _t, points: [_p(106.8, -6.2)], state: SessionState.paused),
      ],
      loadDrafts: () async => {
        'pB': CollectionDraft(points: const [], formData: const {'x': 1}, savedAt: _t),
        'hilang': CollectionDraft(points: const [], formData: const {'x': 1}, savedAt: _t),
      },
      loadConflicts: () async => [
        SyncConflict(geoDataId: 'g1', projectId: 'pB', serverJson: const {'id': 'g1'}, detectedAt: _t),
      ],
      outputDir: () async => Directory('${tmp.path}/out'),
      now: () => DateTime(2026, 12, 15, 8),
    );

    final result = await service.create(onlyProjectId: 'pA');

    final names = ZipDecoder()
        .decodeBytes(result.file.readAsBytesSync())
        .files
        .map((f) => f.name)
        .toSet();
    expect(result.projects, 1);
    expect(names.any((n) => n.contains('Kebun_A') || n.contains('Kebun A')), isTrue);
    expect(names.any((n) => n.contains('Kebun_B') || n.contains('Kebun B')), isFalse);
    expect(names.any((n) => n.startsWith('drafts/') || n.contains('tracking') || n == 'conflicts.json'),
        isFalse);
  });
}

String p(String path) => path.split(Platform.pathSeparator).last;
