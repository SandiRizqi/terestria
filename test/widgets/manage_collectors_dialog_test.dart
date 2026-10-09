import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/collector_service.dart';
import 'package:geoform_app/widgets/project/manage_collectors_dialog.dart';

/// Layar Collectors (template "Collectors"): fitur sama dengan dialog lama —
/// hanya owner yang bisa cari, tambah dari hasil cari, hapus, dan simpan;
/// nilai kembali = project yang diperbarui.

final _project = Project(
  id: 'p1',
  name: 'Palm Estate · Block C',
  description: '',
  geometryType: GeometryType.polygon,
  formFields: const [],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
  createdBy: 'rizky',
  collectors: const ['rizky', 'dewi.sartika'],
);

class _Opened {
  Project? result;
  bool closed = false;
}

Future<_Opened> _open(WidgetTester tester, ManageCollectorsDialog dialog) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final opened = _Opened();
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () async {
            opened.result = await showDialog<Project>(
                context: context, builder: (_) => dialog);
            opened.closed = true;
          },
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return opened;
}

void main() {
  testWidgets(
      'owner: judul, nama project, kartu Owner/Collector, "you", '
      'hapus hanya untuk collector', (tester) async {
    await _open(
      tester,
      ManageCollectorsDialog(project: _project, currentUsername: 'rizky'),
    );
    expect(find.text('Collectors'), findsOneWidget);
    expect(find.textContaining('Palm Estate · Block C', findRichText: true),
        findsOneWidget);
    expect(find.text('Owner'), findsOneWidget);
    expect(find.text('Collector'), findsOneWidget);
    expect(find.text('Project owner · you'), findsOneWidget);
    expect(find.text('R'), findsOneWidget,
        reason: 'avatar inisial "rizky" → R');
    expect(find.text('DS'), findsOneWidget, reason: 'avatar "dewi.sartika"');
    expect(find.byTooltip('Remove collector'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bukan owner: hanya melihat (tanpa cari, hapus, simpan)',
      (tester) async {
    await _open(
      tester,
      ManageCollectorsDialog(project: _project, currentUsername: 'dewi.sartika'),
    );
    expect(find.text('View only'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Remove collector'), findsNothing);
    expect(find.text('Save Changes'), findsNothing);
    expect(find.text('you'), findsOneWidget);
  });

  testWidgets(
      'cari → Add dari hasil → Unsaved changes → Save: service dipanggil, '
      'disimpan lokal, project baru dikembalikan', (tester) async {
    List<String>? sentCollectors;
    Project? savedLocally;
    final opened = await _open(
      tester,
      ManageCollectorsDialog(
        project: _project,
        currentUsername: 'rizky',
        searchUsers: (q) async => [
          UserSearchResult(
              id: 3,
              username: 'agus',
              firstName: 'Agus',
              lastName: 'Hidayat',
              email: ''),
          UserSearchResult(
              id: 2,
              username: 'dewi.sartika',
              firstName: 'Dewi',
              lastName: 'Sartika',
              email: ''),
        ],
        updateCollectors: (id, collectors) async {
          sentCollectors = collectors;
          return CollectorUpdateResult(success: true);
        },
        saveProject: (p) async => savedLocally = p,
      ),
    );

    await tester.enterText(find.byType(TextField), 'ag');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.text('Agus Hidayat'), findsOneWidget);
    expect(find.text('Added'), findsOneWidget,
        reason: 'dewi sudah collector → tak bisa ditambah lagi');

    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pump();
    expect(find.text('Unsaved changes'), findsOneWidget);

    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(sentCollectors, ['rizky', 'dewi.sartika', 'agus']);
    expect(savedLocally?.collectors, ['rizky', 'dewi.sartika', 'agus']);
    expect(opened.closed, isTrue);
    expect(opened.result?.collectors, ['rizky', 'dewi.sartika', 'agus']);
  });

  testWidgets('hapus collector → Unsaved changes; tutup (✕) tanpa simpan',
      (tester) async {
    var updates = 0;
    final opened = await _open(
      tester,
      ManageCollectorsDialog(
        project: _project,
        currentUsername: 'rizky',
        updateCollectors: (id, c) async {
          updates++;
          return CollectorUpdateResult(success: true);
        },
      ),
    );
    await tester.tap(find.byTooltip('Remove collector'));
    await tester.pump();
    expect(find.text('dewi.sartika'), findsNothing);
    expect(find.text('Unsaved changes'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(opened.closed, isTrue);
    expect(opened.result, isNull);
    expect(updates, 0);
  });

  testWidgets('tidak ada hasil → "No users found"', (tester) async {
    await _open(
      tester,
      ManageCollectorsDialog(
        project: _project,
        currentUsername: 'rizky',
        searchUsers: (q) async => [],
      ),
    );
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.text('No users found for "zzz"'), findsOneWidget);
  });
}
