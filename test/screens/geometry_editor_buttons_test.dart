import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/screens/project/geometry_editor_screen.dart';

/// Tombol editor tidak terpotong jadi "Inser/t" dan "Delet/e" di HP sempit (temuan video 6).
void main() {
  testWidgets('Insert dan Delete tampil satu baris pada lebar 360 dp', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final points = [
      for (final (lat, lon) in [(-6.0, 106.0), (-6.0, 106.001), (-6.001, 106.001)])
        GeoPoint(latitude: lat, longitude: lon, timestamp: DateTime.utc(2026, 11, 9)),
    ];
    await tester.pumpWidget(MaterialApp(
      home: GeometryEditorScreen(type: GeometryType.polygon, points: points, showBasemap: false),
    ));
    await tester.pump();

    final oneLine = tester.getSize(find.text('Move here')).height;
    expect(tester.getSize(find.text('Insert')).height, oneLine);
    expect(tester.getSize(find.text('Delete')).height, oneLine);
  });
}
