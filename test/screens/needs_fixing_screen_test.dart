import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/screens/fixes/needs_fixing_screen.dart';
import 'package:geoform_app/services/sync_service.dart';
import 'package:geoform_app/utils/needs_fixing.dart';
import 'package:geoform_app/widgets/home/needs_fixing_banner.dart';

import '../support/geo_fixtures.dart';

final _project = Project(
  id: 'p1',
  name: 'Kebun Sawit',
  description: '',
  geometryType: GeometryType.point,
  formFields: const [],
  createdAt: DateTime.utc(2026, 12, 1),
  updatedAt: DateTime.utc(2026, 12, 1),
);

void main() {
  testWidgets('daftar menampilkan alasan; Fix membuka record penuh; project nonaktif tanpa Fix',
      (tester) async {
    final rejected = testRecord('g1');
    final inactive = testRecord('g2');
    GeoData? opened;
    await tester.pumpWidget(MaterialApp(
      home: NeedsFixingScreen(
        load: () async => [
          FixItem(rejected, FixReason.rejected, 'Rejected by pemilik: Foto buram'),
          FixItem(inactive, FixReason.projectInactive, 'Project is not accepting data'),
        ],
        loadProject: (_) async => _project,
        loadRecord: (id) async => testRecord(id, points: 3),
        openFix: (context, record, project) async => opened = record,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Rejected by pemilik: Foto buram'), findsOneWidget);
    expect(find.text('Project is not accepting data'), findsOneWidget);
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('Project inactive'), findsOneWidget);
    expect(find.text('Fix'), findsOneWidget);

    await tester.tap(find.text('Fix'));
    await tester.pumpAndSettle();
    expect(opened!.id, 'g1');
    expect(opened!.points, hasLength(3));
  });

  testWidgets('titik dihapus di server: Send again dan Discard dengan konfirmasi', (tester) async {
    final sent = <String>[], discarded = <String>[];
    var items = [
      FixItem(testRecord('g1'), FixReason.deletedOnServer,
          'Deleted on the server. Discard your copy or send it again.'),
    ];
    await tester.pumpWidget(MaterialApp(
      home: NeedsFixingScreen(
        load: () async => items,
        loadProject: (_) async => _project,
        sendAgain: (id) async {
          sent.add(id);
          return SyncResult(success: false, message: 'Only the collector can send it again.');
        },
        discard: (id) async {
          discarded.add(id);
          items = [];
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Fix'), findsNothing);

    await tester.tap(find.text('Send again'));
    await tester.pumpAndSettle();
    expect(sent, ['g1']);
    expect(find.text('Only the collector can send it again.'), findsOneWidget);

    await tester.tap(find.text('Discard my copy'));
    await tester.pumpAndSettle();
    expect(find.textContaining('It cannot be undone'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(discarded, isEmpty);

    await tester.tap(find.text('Discard my copy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(discarded, ['g1']);
    expect(find.text('Nothing to fix'), findsOneWidget);
  });

  testWidgets('daftar kosong', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: NeedsFixingScreen(load: () async => const [], loadProject: (_) async => null),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Nothing to fix'), findsOneWidget);
  });

  testWidgets('banner: tersembunyi bila 0, hitungan ulang setelah sync, tap membuka',
      (tester) async {
    var n = 0;
    var opened = 0;
    final syncing = ValueNotifier(false);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NeedsFixingBanner(
            onOpen: () => opened++, count: () async => n, syncing: syncing),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('need'), findsNothing);

    n = 2;
    syncing.value = true;
    syncing.value = false;
    await tester.pumpAndSettle();
    expect(find.text('2 points need fixing'), findsOneWidget);

    await tester.tap(find.text('2 points need fixing'));
    expect(opened, 1);
  });
}
