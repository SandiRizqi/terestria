import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/screens/project/project_detail_screen.dart';
import 'package:geoform_app/services/connectivity_service.dart';
import 'package:geoform_app/widgets/common/template_parts.dart';
import 'package:geoform_app/widgets/geo_data_list_item.dart';
import 'package:geoform_app/widgets/home/home_menu.dart';
import 'package:geoform_app/widgets/map/map_controls_column.dart';
import 'package:geoform_app/widgets/map/map_tool_button.dart';
import 'package:geoform_app/widgets/project/project_detail_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Layar sempit, lanskap, tablet, dan huruf sistem besar.

void _size(WidgetTester tester, Size size, {double text = 1}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

final _project = Project(
  id: 'p1',
  name: 'Blok C',
  description: '',
  geometryType: GeometryType.point,
  formFields: [FormFieldModel(id: 'n', label: 'Name', type: FieldType.text)],
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('tombol peta', () {
    Future<void> pump(WidgetTester tester, {VoidCallback? onMapTap}) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Stack(children: [
              Positioned.fill(
                  child: GestureDetector(
                      behavior: HitTestBehavior.opaque, onTap: onMapTap)),
              MapControlsColumn(bottom: 90, children: [
                for (var i = 0; i < 8; i++)
                  MapToolButton(
                      key: ValueKey(i), icon: Icons.map, onPressed: () {}),
              ]),
            ]),
          ),
        ));

    for (final size in const [Size(740, 360), Size(360, 640), Size(800, 1100)]) {
      testWidgets('tetap 44 px, tidak saling menutup, di dalam layar $size',
          (tester) async {
        _size(tester, size);
        await pump(tester);
        final rects = [
          for (var i = 0; i < 8; i++) tester.getRect(find.byKey(ValueKey(i)))
        ];
        for (final r in rects) {
          expect(r.width, greaterThanOrEqualTo(44));
          expect(r.height, greaterThanOrEqualTo(44));
          expect((Offset.zero & size).contains(r.topLeft), isTrue);
        }
        for (var i = 0; i < 8; i++) {
          for (var j = i + 1; j < 8; j++) {
            expect(rects[i].overlaps(rects[j]), isFalse, reason: '$i & $j');
          }
        }
        expect(rects.last.bottom, size.height - 90);
        expect(rects.last.right, size.width - 16);
      });
    }

    testWidgets('celah antar tombol tetap meneruskan sentuhan ke peta',
        (tester) async {
      _size(tester, const Size(740, 360));
      var taps = 0;
      await pump(tester, onMapTap: () => taps++);
      final last = tester.getRect(find.byKey(const ValueKey(7)));
      await tester.tapAt(Offset(last.center.dx, last.top - 6));
      expect(taps, 1);
    });
  });

  group('kartu record', () {
    GeoData geo() => GeoData(
          id: 'abc',
          projectId: 'p1',
          formData: const {'Name': 'Pohon 7'},
          points: [GeoPoint(latitude: 1, longitude: 117, timestamp: DateTime(2026))],
          createdAt: DateTime(2026, 9, 30, 8),
          updatedAt: DateTime(2026, 9, 30, 8),
          collectedBy: 'nama.pengguna.yang.panjang',
          lastSyncError: 'Project "Blok A" is not accepting data right now (inactive).',
        );

    for (final scale in const [1.0, 1.5, 2.0]) {
      testWidgets('muat dengan huruf ×$scale; Edit/Delete minimal 44 px',
          (tester) async {
        _size(tester, const Size(360, 900), text: scale);
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 158,
                  height: GeoDataListItem.tileHeight(
                      158, MediaQuery.textScalerOf(context),
                      withActions: true),
                  child: GeoDataListItem(
                    geoData: geo(),
                    geometryType: GeometryType.point,
                    project: _project,
                    onTap: () {},
                    onEdit: () {},
                    onDelete: () {},
                  ),
                ),
              ),
            ),
          ),
        ));
        expect(tester.takeException(), isNull);
        for (final tip in ['Edit', 'Delete']) {
          final s = tester.getSize(find.byTooltip(tip));
          expect(s.width, greaterThanOrEqualTo(44));
          expect(s.height, greaterThanOrEqualTo(44));
        }
      });
    }
  });

  testWidgets('lanskap: header detail project ikut tergulir, daftar terjangkau',
      (tester) async {
    _size(tester, const Size(740, 360));
    await tester.pumpWidget(
        MaterialApp(home: ProjectDetailScreen(project: _project)));
    await tester.pump();
    expect(
        find.ancestor(
            of: find.byType(ProjectStatsRow), matching: find.byType(Scrollable)),
        findsOneWidget);
    expect(tester.getSize(find.byType(CustomScrollView)).height,
        greaterThan(250));
    // Add Data tidak menutupi tombol filter.
    expect(find.text('Add Data'), findsOneWidget);
    expect(tester.getRect(find.text('Add Data'))
        .overlaps(tester.getRect(find.byTooltip('Filters'))), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    ConnectivityService().stopMonitoring();
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('tablet: ubin beranda tidak membengkak', (tester) async {
    _size(tester, const Size(1280, 800));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ContentWidth(
          child: ListView(children: [
            HomeMenuGrid(children: [
              for (final t in ['A', 'B', 'C', 'D'])
                HomeMenuCard(
                    icon: Icons.map,
                    title: t,
                    description: t,
                    color: Colors.green,
                    onTap: () {}),
            ]),
          ]),
        ),
      ),
    ));
    final grid = tester.getRect(find.byType(HomeMenuGrid));
    expect(grid.width, ContentWidth.maxWidth);
    expect(grid.center.dx, 640);
    expect(tester.getSize(find.byType(HomeMenuCard).first).height,
        lessThanOrEqualTo(120));
  });
}
