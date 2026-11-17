import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/tracking/tracking_session_manager.dart';
import 'package:geoform_app/widgets/home/home_menu.dart';
import 'package:geoform_app/widgets/tracking/active_tracking_panel.dart';

/// Ubin "Tracking" di beranda (seperti LociMap): membuka panel Tracking Aktif;
/// Open di panel menutup panel lalu membuka project (peta koleksi data).

Project _proj(String id, String name) => Project(
      id: id,
      name: name,
      description: '',
      geometryType: GeometryType.line,
      formFields: const [],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final mgr = TrackingSessionManager.instance;
  void clear() {
    for (final id in mgr.sessions.keys.toList()) {
      mgr.stop(id);
    }
  }

  setUp(clear);
  tearDown(clear);

  Future<List<Project>> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <Project>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HomeMenuGrid(children: [
          TrackingMenuCard(onOpenProject: opened.add),
        ]),
      ),
    ));
    return opened;
  }

  testWidgets('ubin Tracking ada dan membuka panel Tracking Aktif',
      (tester) async {
    await pump(tester);
    expect(find.text('Tracking'), findsOneWidget);

    await tester.tap(find.text('Tracking'));
    await tester.pumpAndSettle();
    expect(find.byType(ActiveTrackingPanel), findsOneWidget);
  });

  testWidgets('Open di panel: panel tertutup lalu project dibuka',
      (tester) async {
    mgr.start(_proj('a', 'Jalan A'));
    final opened = await pump(tester);

    await tester.tap(find.text('Tracking'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-a')));
    await tester.pumpAndSettle();

    expect(opened.map((p) => p.id), ['a']);
    expect(find.byType(ActiveTrackingPanel), findsNothing);
  });
}
