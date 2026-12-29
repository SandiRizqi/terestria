import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/layer_model.dart';
import 'package:geoform_app/services/ar/ar_mesh.dart';
import 'package:geoform_app/services/ar/nearby_source.dart';
import 'package:geoform_app/services/ar/record_scene.dart';
import 'package:latlong2/latlong.dart';

import '../support/ar_fixtures.dart';

GeoData _record(String id, double e, double n) => GeoData(
    id: id,
    projectId: 'p',
    formData: {'Name': id},
    points: [gpsAt(e, n)],
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026));

List<double> _xy(double e, double n) {
  final p = testFrame.toLatLng(GroundPoint(e, n));
  return [p.longitude, p.latitude];
}

const _style = LayerStyle(
    fillColor: Color(0xFF00AA00), fillOpacity: 0.4, strokeColor: Color(0xFF0000AA), strokeWidth: 2, pointSize: 8);

final _layer = LayerModel(
    id: 'l', name: 'Drains', filePath: '', geometryType: 'Mixed', style: _style, isActive: true,
    createdAt: DateTime(2026), labelField: 'code');

void main() {
  final here = testFrame.toLatLng(const GroundPoint(0, 0));
  FieldFeature toFeature(GeoData r) => FieldFeature(
      id: r.id,
      name: r.id,
      shape: FieldShape.point,
      parts: [[for (final p in r.points) LatLng(p.latitude, p.longitude)]],
      color: _style.fillColor,
      source: r);

  test('hanya record di sekitar yang dibaca; data baru dimuat ulang', () async {
    var all = [_record('near', 10, 10), _record('far', 900, 0)];
    final asked = <List<String>>[];
    final source = NearbySource(
        index: () => all,
        loadFull: (ids) async {
          asked.add(ids);
          return [for (final r in all) if (ids.contains(r.id)) r];
        },
        toFeature: toFeature);
    expect([for (final f in await source.around(here)) f.id], ['near']);
    await source.around(testFrame.toLatLng(const GroundPoint(20, 0)));
    expect(asked, [['near']]);
    all = [_record('new', 5, 5)];
    expect([for (final f in await source.around(here)) f.id], ['new']);
  });

  test('layer besar dibaca sedikit demi sedikit: layar tetap bisa digambar', () async {
    final json = <String, dynamic>{
      'features': [
        for (var i = 0; i < 40000; i++)
          {'geometry': {'type': 'LineString', 'coordinates': [_xy(0, 0), _xy(0, 50), _xy(9, 9)]}, 'properties': null},
      ]
    };
    final source =
        NearbySource(index: () => [], loadFull: (_) async => [], toFeature: toFeature, layers: [(_layer, json)]);
    var turns = 0;
    final timer = Timer.periodic(Duration.zero, (_) => turns++);
    final both = await Future.wait([source.around(here), source.around(here)]);
    timer.cancel();
    expect([for (final f in both) f.length], [40000, 40000]);
    expect(turns, greaterThan(1));
  });

  test('fitur layer: bentuk, warna, nama, dan fitur rusak', () async {
    final json = <String, dynamic>{
      'features': [
        {'geometry': {'type': 'Point', 'coordinates': _xy(5, 5)}, 'properties': {'code': 'D1'}},
        {'geometry': {'type': 'LineString', 'coordinates': [_xy(0, 0), _xy(0, 50)]}, 'properties': null},
        {'geometry': {'type': 'MultiPolygon', 'coordinates': [[[_xy(0, 0), _xy(9, 0), _xy(9, 9)]]]}, 'properties': {}},
        {'geometry': {'type': 'Point', 'coordinates': 'x'}},
        {'geometry': null},
        {'geometry': {'type': 'Point', 'coordinates': _xy(5000, 0)}},
      ]
    };
    final source =
        NearbySource(index: () => [], loadFull: (_) async => [], toFeature: toFeature, layers: [(_layer, json)]);
    final found = await source.around(here);
    expect([for (final f in found) (f.name, f.shape, f.color, f.source)], [
      ('D1', FieldShape.point, _style.fillColor, null),
      ('Drains', FieldShape.line, _style.strokeColor, null),
      ('Drains', FieldShape.area, _style.strokeColor, null),
    ]);
  });
}
