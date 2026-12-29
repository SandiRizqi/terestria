import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/tracking/tracking_session_manager.dart';
import 'package:geoform_app/widgets/project_card.dart';
import 'package:geoform_app/widgets/tracking/active_tracking_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// "Remove animations" di HP: tanda merekam tetap terlihat penuh dan tidak berkedip.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final project = Project(
    id: 'calm',
    name: 'Calm',
    description: '',
    geometryType: GeometryType.line,
    formFields: const [],
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  for (final reduce in [true, false]) {
    testWidgets(reduce ? 'animasi dikurangi: diam' : 'animasi biasa: berkedip', (tester) async {
      TrackingSessionManager.instance.start(project);
      addTearDown(() => TrackingSessionManager.instance.stop('calm'));
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Scaffold(
            body: Column(children: [
              ActiveTrackingBanner(onTap: () {}),
              Expanded(child: ProjectCard(project: project, onTap: () {}, onDelete: () {}, onEdit: () {})),
            ]),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final fades = [
        find.byKey(const ValueKey('tracking-active-calm')),
        find.ancestor(
            of: find.descendant(
                of: find.byType(ActiveTrackingBanner), matching: find.byIcon(Icons.fiber_manual_record)),
            matching: find.byType(FadeTransition)).first,
      ];
      for (final f in fades) {
        final opacity = tester.widget<FadeTransition>(f).opacity;
        expect(opacity.value, reduce ? 1 : lessThan(1));
        expect(opacity.isAnimating, !reduce);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
