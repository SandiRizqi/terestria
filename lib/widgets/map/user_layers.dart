import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../models/layer_model.dart';
import '../../utils/app_logger.dart';
import 'layer_label_marker.dart';

/// Layer milik user (menu Layers) sebagai layer peta, dengan warna dan label pilihannya. Satu
/// fitur rusak dilewati, tidak menggagalkan peta.
List<Widget> buildUserLayer(LayerModel layer, Map<String, dynamic> geoJson,
    {required TextScaler textScaler}) {
  final style = layer.style;
  final lines = <Polyline>[], polygons = <Polygon>[];
  final points = <Marker>[], labels = <Marker>[];

  void point(List c) => points.add(Marker(
        point: _latLng(c),
        width: style.pointSize * 2,
        height: style.pointSize * 2,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: style.fillColor.withValues(alpha: style.fillOpacity),
            shape: BoxShape.circle,
            border: Border.all(
                color: style.strokeColor, width: style.strokeWidth.clamp(0.5, 3.0)),
          ),
        ),
      ));
  void line(List coords) {
    if (coords.length < 2) return;
    lines.add(Polyline(
        points: [for (final c in coords) _latLng(c as List)],
        color: style.strokeColor.withValues(alpha: style.fillOpacity),
        strokeWidth: style.strokeWidth));
  }

  void polygon(List rings) {
    final outer = rings.first as List;
    if (outer.length < 3) return;
    polygons.add(Polygon(
        points: [for (final c in outer) _latLng(c as List)],
        holePointsList: polygonHoles(rings),
        color: style.fillColor.withValues(alpha: style.fillOpacity),
        borderColor: style.strokeColor,
        borderStrokeWidth: style.strokeWidth));
  }

  var skipped = 0;
  for (final feature in geoJson['features'] as List? ?? const []) {
    try {
      final geometry = (feature as Map)['geometry'] as Map<String, dynamic>?;
      if (geometry == null) continue;
      final coords = geometry['coordinates'] as List;
      switch (geometry['type']) {
        case 'Point':
          point(coords);
        case 'MultiPoint':
          coords.cast<List>().forEach(point);
        case 'LineString':
          line(coords);
        case 'MultiLineString':
          coords.cast<List>().forEach(line);
        case 'Polygon':
          polygon(coords);
        case 'MultiPolygon':
          coords.cast<List>().forEach(polygon);
      }
      final label = (feature['properties'] as Map?)?[layer.labelField]?.toString();
      if (layer.labelField != null && label != null) {
        for (final at in layerLabelAnchors(geometry)) {
          labels.add(buildLayerLabelMarker(at, label, textScaler: textScaler));
        }
      }
    } catch (_) {
      skipped++;
    }
  }
  if (skipped > 0) {
    logWarn('Layer "${layer.name}": skipped $skipped invalid feature(s)', tag: 'LAYER');
  }
  return [
    if (lines.isNotEmpty) PolylineLayer(polylines: lines),
    if (polygons.isNotEmpty) PolygonLayer(polygons: polygons),
    if (points.isNotEmpty) MarkerLayer(markers: points),
    if (labels.isNotEmpty) MarkerLayer(markers: labels),
  ];
}

/// Lubang polygon GeoJSON (cincin kedua dst.); yang kurang dari 3 titik dilewati.
List<List<LatLng>> polygonHoles(List rings) => [
      for (final hole in rings.skip(1).cast<List>())
        if (hole.length >= 3) [for (final c in hole) _latLng(c as List)],
    ];

LatLng _latLng(List c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble());
