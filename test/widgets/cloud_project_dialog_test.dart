import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/cloud_project_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/widgets/common/template_parts.dart';
import 'package:geoform_app/widgets/project/cloud_project_dialog.dart';

/// Layar "From server" (gaya template): fitur sama dengan dialog lama —
/// muat, cari, pilih banyak, yang sudah ada ditandai "Added", simpan lokal,
/// kembalikan jumlah yang ditambahkan.

CloudProject _cloud(String id, String name,
        {String type = 'polygon',
        String by = 'rizky',
        int data = 0,
        List<String> collectors = const []}) =>
    CloudProject(
      id: id,
      name: name,
      description: 'Desc $name',
      geometryType: type,
      createdBy: by,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      dataCount: data,
      formFields: [FormFieldData(label: 'Plot', type: 'text', required: false)],
      collectors: collectors,
    );

final _local = Project(
  id: 'c1',
  name: 'Blok A',
  description: '',
  geometryType: GeometryType.polygon,
  formFields: const [],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

class _Opened {
  int? result;
  bool closed = false;
}

Future<_Opened> _open(WidgetTester tester, CloudProjectDialog dialog,
    {bool settle = true}) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = _Opened();
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async {
            opened.result =
                await showDialog<int>(context: context, builder: (_) => dialog);
            opened.closed = true;
          },
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return opened;
}

void main() {
  final projects = [
    _cloud('c1', 'Blok A', data: 12),
    _cloud('c2', 'Jalan Kebun',
        type: 'line', by: 'dewi', data: 3, collectors: ['dewi', 'agus', 'maya']),
    _cloud('c3', 'Pohon Induk', type: 'point', by: 'agus'),
  ];

  testWidgets(
      'memuat lalu menampilkan kartu project; yang sudah ada = "Added" '
      'dan tidak bisa dipilih', (tester) async {
    final fetch = Completer<CloudProjectResponse?>();
    await _open(
      tester,
      CloudProjectDialog(
        fetchCloudProjects: () => fetch.future,
        loadLocalProjects: () async => [_local],
      ),
      settle: false,
    );
    expect(find.text('From server'), findsOneWidget);
    expect(find.text('Loading projects from cloud...'), findsOneWidget);

    fetch.complete(CloudProjectResponse(success: true, data: projects));
    await tester.pumpAndSettle();
    expect(find.text('Blok A'), findsOneWidget);
    expect(find.text('Jalan Kebun'), findsOneWidget);
    expect(find.text('Line · by dewi'), findsOneWidget);
    expect(find.text('1 fields · 3 data'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget, reason: '2 collector + sisa');
    expect(find.text('Added'), findsOneWidget);
    expect(find.byType(IconTile), findsNWidgets(3));

    await tester.tap(find.text('Blok A'));
    await tester.pump();
    expect(find.text('0 selected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cari menyaring nama/pembuat; tak ada hasil → pesan',
      (tester) async {
    await _open(
      tester,
      CloudProjectDialog(
        fetchCloudProjects: () async =>
            CloudProjectResponse(success: true, data: projects),
        loadLocalProjects: () async => [],
      ),
    );
    await tester.enterText(find.byType(TextField), 'agus');
    await tester.pump();
    expect(find.text('Pohon Induk'), findsOneWidget);
    expect(find.text('Blok A'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.text('No projects found for "zzz"'), findsOneWidget);
  });

  testWidgets(
      'pilih dua → "2 selected" → Add Selected: disimpan lokal, '
      'jumlah dikembalikan', (tester) async {
    final saved = <String>[];
    final opened = await _open(
      tester,
      CloudProjectDialog(
        fetchCloudProjects: () async =>
            CloudProjectResponse(success: true, data: projects),
        loadLocalProjects: () async => [_local],
        saveProject: (p) async => saved.add(p.id),
      ),
    );
    await tester.tap(find.text('Jalan Kebun'));
    await tester.tap(find.text('Pohon Induk'));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    final selected = tester.widget<TemplateCard>(find.ancestor(
        of: find.text('Jalan Kebun'), matching: find.byType(TemplateCard)));
    expect(selected.selected, isTrue);

    await tester.tap(find.text('Add Selected'));
    await tester.pumpAndSettle();
    expect(saved, unorderedEquals(['c2', 'c3']));
    expect(opened.closed, isTrue);
    expect(opened.result, 2);
  });

  testWidgets('gagal → pesan + Retry memuat ulang', (tester) async {
    var calls = 0;
    await _open(
      tester,
      CloudProjectDialog(
        fetchCloudProjects: () async {
          calls++;
          return calls == 1
              ? CloudProjectResponse(
                  success: false, message: 'Server not reachable', data: [])
              : CloudProjectResponse(success: true, data: projects);
        },
        loadLocalProjects: () async => [],
      ),
    );
    expect(find.text('Server not reachable'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Blok A'), findsOneWidget);
  });

  testWidgets('kosong → "No projects available"', (tester) async {
    await _open(
      tester,
      CloudProjectDialog(
        fetchCloudProjects: () async =>
            CloudProjectResponse(success: true, data: []),
        loadLocalProjects: () async => [],
      ),
    );
    expect(find.text('No projects available'), findsOneWidget);
    expect(find.text('Add Selected'), findsNothing);
  });
}
