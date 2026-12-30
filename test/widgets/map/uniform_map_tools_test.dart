import 'package:latlong2/latlong.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/layer_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/screens/assignments/widgets/target_map.dart';
import 'package:geoform_app/screens/project/geometry_editor_screen.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'package:geoform_app/screens/notifications/notification_map_screen.dart';
import 'package:geoform_app/widgets/map/layers_sheet.dart';
import 'package:geoform_app/widgets/map/user_layers.dart';

import '../../support/assignment_fakes.dart';
import '../../support/geo_fixtures.dart';

LayerModel _layer(String id, {bool active = false, String? label}) => LayerModel.fromJson({
      'id': id,
      'name': 'Layer $id',
      'filePath': '$id.geojson',
      'geometryType': 'Polygon',
      'isActive': active,
      'labelField': label,
      'style': const LayerStyle(
              fillColor: Colors.green,
              fillOpacity: 0.3,
              strokeColor: Colors.black,
              strokeWidth: 2,
              pointSize: 6)
          .toJson(),
      'createdAt': '2027-01-01T00:00:00Z',
      'updatedAt': '2027-01-01T00:00:00Z',
    });

/// Alat peta sama di semua layar berpeta.
void main() {
  // Peta kecil di dalam Camera view hanya penunjuk arah, tanpa alat.
  const withoutTools = ['camera_inset_map.dart'];
  const tools = {
    'Measure': r'buildMapToolsPanel\(\)',
    'North': r'CompassButton\(',
    'Compass': r'CompassMapButton\(',
    'Layers': r'LayersMapButton\(|buildLayersButton\(\)',
    'Basemap': r'BasemapMapButton\(',
    'My location': r'MyLocationMapButton\(',
  };

  test('setiap peta punya alat yang sama dengan urutan yang sama', () {
    var maps = 0;
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final name = f.uri.pathSegments.last;
      final source = f.path.endsWith('.dart') ? f.readAsStringSync() : '';
      if (!source.contains('FlutterMap(\n') && !source.contains('FlutterMap(\r\n')) continue;
      if (withoutTools.contains(name)) continue;
      maps++;
      final column = source.substring(source.indexOf(RegExp(r'\bMapControlsColumn\(')));
      final at = [for (final t in tools.values) column.indexOf(RegExp(t))];
      expect(at.every((i) => i >= 0), isTrue, reason: '$name: ${tools.keys} $at');
      expect(at, [...at]..sort(), reason: '$name: urutan alat berbeda');
    }
    expect(maps, 5);
  });

  testWidgets('panel Layers: nyalakan layer, lalu tambah layer dari peta', (tester) async {
    final toggled = <String, bool>{};
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: LayersSheet(
            layers: [_layer('A')],
            onToggle: (l, active) async => toggled[l.id] = active,
            onAdd: () async => [_layer('A', active: true), _layer('B')])));
    expect(find.text('0 of 1 active'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(toggled, {'A': true});
    expect(find.text('1 of 1 active'), findsOneWidget);
    await tester.tap(find.text('Add layer'));
    await tester.pumpAndSettle();
    expect(find.text('Layer B'), findsOneWidget);
  });

  testWidgets('panel Layers: gagal disimpan, tombol tidak ikut menyala', (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: LayersSheet(
            layers: [_layer('A')],
            onToggle: (_, __) async => throw StateError('disk'),
            onAdd: () async => [])));
    // Seluruh baris bisa diketuk, dan namanya terbaca oleh pembaca layar.
    await tester.tap(find.text('Layer A'));
    await tester.pump();
    await tester.pump();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(find.text('0 of 1 active'), findsOneWidget);
    expect(find.text('Could not change this layer. Try again.'), findsOneWidget);
    expect(tester.getSemantics(find.byType(Switch)).label, contains('Layer A'));
  });

  test('layer user: satu fitur rusak dilewati, label ikut digambar', () {
    final layers = buildUserLayer(
        _layer('A', label: 'nama'),
        {
          'features': [
            {
              'properties': {'nama': 'Blok 1'},
              'geometry': {
                'type': 'Polygon',
                'coordinates': [
                  [[100.0, 0.0], [100.1, 0.0], [100.1, 0.1]]
                ]
              }
            },
            {
              'properties': {'nama': 'rusak'},
              'geometry': {'type': 'Point', 'coordinates': ['x']}
            },
          ]
        },
        textScaler: TextScaler.noScaling);
    expect(layers.whereType<PolygonLayer>().single.polygons, hasLength(1));
    expect(layers.whereType<MarkerLayer>().single.markers, hasLength(1));
  });

  test('layer user: lubang polygon tidak ikut terwarnai', () {
    final outer = [[100.0, 0.0], [100.4, 0.0], [100.4, 0.4], [100.0, 0.4], [100.0, 0.0]];
    final hole = [[100.1, 0.1], [100.2, 0.1], [100.2, 0.2], [100.1, 0.1]];
    Map<String, dynamic> feature(String type, List coordinates) => {
          'properties': {},
          'geometry': {'type': type, 'coordinates': coordinates}
        };
    final polygons = buildUserLayer(
            _layer('A'),
            {
              'features': [
                feature('Polygon', [outer, hole]),
                feature('MultiPolygon', [
                  [outer],
                  [outer, hole, [[100.3, 0.3]]] // lubang rusak dilewati, polygonnya tetap ada
                ]),
              ]
            },
            textScaler: TextScaler.noScaling)
        .whereType<PolygonLayer>()
        .single
        .polygons;
    expect([for (final p in polygons) p.holePointsList?.length ?? 0], [1, 0, 1]);
    expect(polygons.first.holePointsList!.single.first, const LatLng(0.1, 100.1));
  });

  test('ekspor KML peta notifikasi menyertakan lubang', () {
    final kml = kmlPolygon([
      [[100, 0], [101, 0], [101, 1, 7]],
      [[100.2, 0.2], [100.3, 0.2], [100.3, 0.3]],
    ]);
    expect(kml, contains('<outerBoundaryIs><LinearRing><coordinates>100,0,0 101,0,0 101,1,7<'));
    expect(kml, contains('<innerBoundaryIs><LinearRing><coordinates>100.2,0.2,0 '));
    expect('<innerBoundaryIs>'.allMatches(kml), hasLength(1));
  });

  testWidgets('peta tugas: saat mengukur, mengetuk target menambah titik ukur', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
            body: TargetMap(
                targets: [testTarget('P1', latitude: 0, longitude: 100)],
                location: null,
                onTap: (t) => opened.add(t.code),
                loadBasemap: () async => null))));
    await tester.pump(const Duration(milliseconds: 300));
    final target = find.bySemanticsLabel(RegExp('^P1, '));
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened, ['P1']);

    await tester.tap(find.byTooltip('Measure'));
    await tester.pump();
    await tester.tap(find.text('Coordinate'));
    await tester.pump();
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 400));
    expect(opened, ['P1']);
    expect(find.text('0.000000, 100.000000'), findsOneWidget);

    await tester.tap(find.byTooltip('My location'));
    await tester.pump();
    expect(find.text('Waiting for your location.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  for (final size in const [Size(360, 640), Size(740, 360)]) {
    testWidgets('editor geometri: alat muat dan bisa ditekan di $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: GeometryEditorScreen(
              type: GeometryType.line,
              points: [testPoint(0), testPoint(1)],
              showBasemap: false)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      for (final tip in ['Measure', 'Compass', 'Layers', 'Basemap', 'My location']) {
        expect(find.byTooltip(tip).hitTestable(), findsOneWidget, reason: tip);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  }
}
