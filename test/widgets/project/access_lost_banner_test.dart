import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/widgets/project/access_lost_banner.dart';

/// tasks/spec-sync-access-lost.md (T15): banner & dialog akses dicabut.
Project _p(String lost) => Project(
      id: 'p1',
      name: 'Kebun',
      description: '',
      geometryType: GeometryType.point,
      formFields: const [],
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
      isSynced: true,
      accessLost: lost,
    );

void main() {
  testWidgets('banner: judul per penyebab dan tombol', (tester) async {
    var exported = 0, removed = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AccessLostBanner(
          project: _p('deleted'),
          hasUnsent: true,
          onExport: () => exported++,
          onRemove: () => removed++,
        ),
      ),
    ));
    expect(find.text('This project was deleted on the server'), findsOneWidget);
    await tester.tap(find.text('Export unsent data'));
    await tester.tap(find.text('Remove from this phone'));
    expect((exported, removed), (1, 1));
  });

  testWidgets('dialog: tanpa data tertunda tidak ada tombol ekspor', (tester) async {
    AccessLostChoice? choice;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              choice = await showAccessLostDialog(context, _p('not_member'), hasUnsent: false),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('You no longer have access to this project'), findsOneWidget);
    expect(find.text('Export unsent data'), findsNothing);
    await tester.tap(find.text('Keep view-only'));
    await tester.pumpAndSettle();
    expect(choice, AccessLostChoice.keep);
  });

  testWidgets('masih bisa dikirim: tidak menawarkan hapus sampai semuanya terkirim', (tester) async {
    Future<void> show(bool unsent) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: AccessLostBanner(
                project: _p('send_only'), hasUnsent: unsent, onExport: () {}, onRemove: () {}),
          ),
        ));
    await show(true);
    expect(find.text('You were removed from this assignment'), findsOneWidget);
    expect(find.textContaining('will still be sent'), findsOneWidget);
    expect(find.textContaining('no longer be uploaded'), findsNothing);
    expect(find.text('Remove from this phone'), findsNothing);
    await show(false);
    expect(find.text('Remove from this phone'), findsOneWidget);
  });

  testWidgets('konfirmasi hapus', (tester) async {
    bool? ok;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => ok = await confirmRemoveProject(context, hasUnsent: true),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('It cannot be undone'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(ok, isTrue);
  });
}
