import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/group_request.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/screens/project/group_request_screen.dart';
import 'package:geoform_app/screens/project/project_detail_screen.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/services/group_requests/group_request_controller.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'package:geoform_app/widgets/project/group_request_status.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/group_request_fakes.dart';

void main() {
  late MemoryGroupStore store;
  late List<String> sent;

  setUp(() {
    sent = [];
    store = MemoryGroupStore()
      ..list = OpenGroupList([
        testGroup(1, 'Sensus Pokok 2026', description: 'Sensus tahunan'),
        testGroup(2, 'Jalan', fields: const [
          {'label': 'Kondisi', 'type': 'number'},
          {'label': 'BLOK', 'type': 'text'},
        ]),
      ], DateTime.now().subtract(const Duration(hours: 3)));
  });

  void size(WidgetTester tester, Size s) {
    tester.view.physicalSize = s;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> open(WidgetTester tester,
      {Project? project,
      Project? onServer,
      int records = 0, Size s = const Size(400, 1400), double text = 1}) async {
    size(tester, s);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
          child: child!),
      home: ProjectGroupsScreen(
        project: project ?? groupTestProject(),
        recordCount: records,
        sync: offlineGroupSync(store),
        send: (id) async => sent.add(id),
        refreshProject: (_) async => onServer,
      ),
    ));
    await tester.pumpAndSettle();
  }

  FilledButton sendButton(WidgetTester tester) =>
      tester.widget(find.widgetWithText(FilledButton, 'Send request'));

  testWidgets('offline: pilih group yang cocok lalu kirim', (tester) async {
    await open(tester, records: 40);
    expect(find.text('Fits'), findsOneWidget);
    expect(find.text('Needs changes'), findsOneWidget);
    expect(find.text('List updated 3 h ago'), findsOneWidget);

    await tester.tap(find.text('Sensus Pokok 2026'));
    await tester.pumpAndSettle();
    expect(
        find.text('If approved, everyone in this group can see this project and add data to it.'),
        findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Lanjutan sensus');
    await tester.tap(find.text('Send request'));
    await tester.pumpAndSettle();

    final r = store.rows.values.single;
    expect((r.groupId, r.note, r.state), (1, 'Lanjutan sensus', GroupRequestState.waitingToSend));
    expect(sent, ['p1']);
    expect(find.text('Waiting to send'), findsOneWidget);
    expect(find.text('Fits'), findsNothing, reason: 'group yang sudah diajukan pindah ke atas');
  });

  testWidgets('tidak cocok: semua perbaikan tertulis dan tidak bisa dikirim', (tester) async {
    await open(tester, records: 40);
    await tester.tap(find.text('Jalan'));
    await tester.pumpAndSettle();
    expect(find.text('Add a Number field named "Kondisi".'), findsOneWidget);
    expect(find.text('Rename "Blok" to "BLOK".'), findsOneWidget);
    expect(find.text('Existing points keep their values under the old field name.'),
        findsOneWidget);
    expect(sendButton(tester).onPressed, isNull);
    expect(find.text('Note for the admin (optional)'), findsNothing);
  });

  testWidgets('form diperbaiki di WebGIS: Check again memuatnya dan bisa dikirim', (tester) async {
    await open(tester,
        onServer: groupTestProject(
            fields: [testField('BLOK', FieldType.text), testField('Kondisi', FieldType.number)]));
    await tester.tap(find.text('Jalan'));
    await tester.pumpAndSettle();
    expect(find.text('Change the form in WebGIS, then check again here.'), findsOneWidget);
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.text('This project fits the group now.'), findsOneWidget);
    expect(sendButton(tester).onPressed, isNotNull);
  });

  testWidgets('Check again tanpa koneksi memberi tahu dan tetap terkunci', (tester) async {
    await open(tester);
    await tester.tap(find.text('Jalan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    expect(sendButton(tester).onPressed, isNull);
  });

  testWidgets('jenis geometri berbeda tidak bisa diperbaiki', (tester) async {
    store.list = OpenGroupList([
      const OpenGroup(id: 5, name: 'Batas Blok', description: '', geometryType: 'polygon', formFields: [
        {'label': 'Lain', 'type': 'text'}
      ]),
    ], DateTime.now());
    await open(tester);
    await tester.tap(find.text('Batas Blok'));
    await tester.pumpAndSettle();
    expect(find.text('This project cannot join this group'), findsOneWidget);
    expect(find.text('Check again'), findsNothing);
    expect(find.textContaining('"Lain"'), findsNothing);
    expect(sendButton(tester).onPressed, isNull);
  });

  testWidgets('peringatan nama field lama hanya bila project sudah berisi titik', (tester) async {
    await open(tester);
    await tester.tap(find.text('Jalan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Existing points keep'), findsNothing);
  });

  testWidgets('peringatan tidak menghalangi kirim', (tester) async {
    await open(tester,
        project: groupTestProject(
            fields: [testField('Blok', FieldType.text), testField('Cuaca', FieldType.text)]));
    await tester.tap(find.text('Sensus Pokok 2026'));
    await tester.pumpAndSettle();
    expect(find.textContaining('"Cuaca" is not in the group format.'), findsOneWidget);
    expect(sendButton(tester).onPressed, isNotNull);
  });

  testWidgets('cari group', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'tahunan');
    await tester.pumpAndSettle();
    expect(find.text('Sensus Pokok 2026'), findsOneWidget);
    expect(find.text('Jalan'), findsNothing);
    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('No group matches your search.'), findsOneWidget);
  });

  testWidgets('daftar kosong dan daftar yang belum pernah diambil', (tester) async {
    store.list = OpenGroupList(const [], DateTime.now());
    await open(tester);
    expect(find.textContaining('No project group accepts requests now.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    store.list = null;
    await open(tester);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
  });

  group('status', () {
    for (final (name, request, texts, action) in [
      ('antre', testRequest('a', local: GroupRequestLocal.queued),
          ['Waiting to send', 'It is sent when this phone is online and the project is synced.'],
          'Cancel request'),
      ('menunggu', testRequest('a', status: 'pending'),
          ['Waiting for approval'], 'Cancel request'),
      ('membatalkan', testRequest('a', status: 'pending', local: GroupRequestLocal.cancelQueued),
          ['Cancelling'], null),
      ('disetujui', testRequest('a', status: 'approved', inGroup: true, decisionNote: 'Oke'),
          ['Approved', 'Note from the admin: Oke'], null),
      ('dikeluarkan', testRequest('a', status: 'approved'), ['Removed from group'], 'Send again'),
      ('ditolak', testRequest('a', status: 'rejected', decisionNote: 'Salah divisi. ' * 30),
          ['Rejected', 'Reason: ${'Salah divisi. ' * 30}'], 'Send again'),
      ('gagal', testRequest('a',
              local: GroupRequestLocal.failed, errorCode: 'group_closed', errorMessage: 'Closed.'),
          ['Not sent', 'Closed.'], 'Send again'),
      ('sudah di group', testRequest('a',
              local: GroupRequestLocal.failed,
              errorCode: 'already_in_group',
              errorMessage: 'Already there.'),
          ['Already in group', 'Already there.'], null),
    ]) {
      testWidgets(name, (tester) async {
        store.rows['a'] = request;
        await open(tester);
        for (final t in texts) {
          expect(find.text(t), findsOneWidget);
        }
        for (final button in ['Cancel request', 'Send again']) {
          expect(find.text(button), button == action ? findsOneWidget : findsNothing);
        }
      });
    }

    testWidgets('kirim lagi membuat permintaan baru', (tester) async {
      store.rows['a'] = testRequest('a', status: 'rejected', decisionNote: 'Salah');
      await open(tester);
      await tester.tap(find.text('Send again'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();
      expect(store.rows, hasLength(2));
      expect(find.text('Waiting to send'), findsOneWidget);
      expect(find.text('Rejected'), findsNothing);
    });

    testWidgets('group sudah ditutup: tidak bisa kirim lagi', (tester) async {
      store.rows['a'] = testRequest('a', groupId: 99, status: 'rejected');
      await open(tester);
      expect(find.text('Send again'), findsNothing);
      expect(find.text('This group does not accept requests now.'), findsOneWidget);
    });

    testWidgets('batalkan setelah konfirmasi', (tester) async {
      store.rows['a'] = testRequest('a', local: GroupRequestLocal.queued);
      await open(tester);
      await tester.tap(find.text('Cancel request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep it'));
      await tester.pumpAndSettle();
      expect(store.rows, hasLength(1));
      await tester.tap(find.text('Cancel request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel request').last);
      await tester.pumpAndSettle();
      expect(store.rows, isEmpty);
    });

    test('hanya yang terbaru per group; yang dibatalkan tidak tampil', () {
      final list = latestPerGroup([
        testRequest('d', groupId: 2, status: 'cancelled', day: 4),
        testRequest('c', status: 'pending', day: 3),
        testRequest('b', groupId: 2, status: 'rejected', day: 2),
        testRequest('a', status: 'rejected'),
      ]);
      expect([for (final r in list) r.id], ['c']);
    });
  });

  group('tata letak', () {
    for (final dark in [false, true]) {
      for (final (s, text) in [
        (const Size(320, 640), 1.5),
        (const Size(740, 360), 1.0),
        (const Size(1000, 1300), 1.0),
      ]) {
        testWidgets('${s.width.toInt()} huruf x$text ${dark ? 'gelap' : 'terang'}',
            (tester) async {
          AppTheme.darkMode.value = dark;
          addTearDown(() => AppTheme.darkMode.value = false);
          store.rows['a'] = testRequest('a',
              groupName: 'Sensus Pokok Kelapa Sawit Wilayah Timur 2026',
              status: 'rejected',
              decisionNote: 'Salah');
          await open(tester, s: s, text: text, records: 3);
          await tester.scrollUntilVisible(find.text('Jalan'), 200,
              scrollable: find.byType(Scrollable).first);
          await tester.ensureVisible(find.text('Jalan'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Jalan'));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(find.text('Send request'), 200,
              scrollable: find.byType(Scrollable).first);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('detail project', () {
    Future<void> detail(WidgetTester tester, {Project? project}) async {
      SharedPreferences.setMockInitialValues({
        'user_data': jsonEncode({'id': 'budi', 'username': 'budi', 'email': '', 'token': 't'}),
      });
      size(tester, const Size(360, 740));
      await tester.pumpWidget(MaterialApp(
          home: ProjectDetailScreen(
              project: project ?? groupTestProject(), groupRequestSync: offlineGroupSync(store))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      ConnectivityService().stopMonitoring();
      await tester.pump(const Duration(seconds: 6));
    }

    testWidgets('menu untuk pembuat project', (tester) async {
      await detail(tester);
      await openMenu(tester);
      expect(find.text('Add to Project Group'), findsOneWidget);
      await close(tester);
    });

    testWidgets('bukan pembuat: tanpa menu dan status', (tester) async {
      store.rows['a'] = testRequest('a', status: 'pending');
      await detail(tester, project: groupTestProject(createdBy: 'siti'));
      expect(find.byType(GroupRequestSummaryRow), findsNothing);
      await openMenu(tester);
      expect(find.text('Add to Project Group'), findsNothing);
      await close(tester);
    });

    testWidgets('server belum mendukung: tanpa menu', (tester) async {
      store.list = null;
      await detail(tester);
      await openMenu(tester);
      expect(find.text('Add to Project Group'), findsNothing);
      expect(find.text('Project Info'), findsOneWidget);
      await close(tester);
    });

    testWidgets('status yang perlu perhatian tampil dulu dan membuka layarnya', (tester) async {
      store.rows['a'] = testRequest('a', status: 'approved', inGroup: true);
      store.rows['b'] = testRequest('b', groupId: 2, groupName: 'Jalan', status: 'rejected');
      await detail(tester);
      expect(find.text('Jalan and 1 more'), findsOneWidget);
      expect(find.text('Rejected'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(GroupRequestSummaryRow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(ProjectGroupsScreen), findsOneWidget);
      await close(tester);
    });

    testWidgets('baris status di layar sempit dengan huruf besar', (tester) async {
      size(tester, const Size(320, 640));
      await tester.pumpWidget(MaterialApp(
          home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: Scaffold(
                  body: GroupRequestSummaryRow(
                      requests: [testRequest('a', status: 'pending')], onTap: () {})))));
      expect(tester.takeException(), isNull);
    });
  });
}
