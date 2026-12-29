import 'dart:ui';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../models/geo_data_model.dart';
import '../../models/layer_model.dart';
import '../map/viewport_records.dart';
import '../../widgets/map/project_feature_layers.dart' show boundsIntersect;
import 'local_frame.dart';
import 'ar_mesh.dart';
import 'record_scene.dart';

/// Record project dan layer aktif di sekitar user untuk Camera view. Record dimuat per area, seperti di
/// peta: project besar tidak pernah dibaca utuh.
class NearbySource {
  NearbySource({
    required this.index,
    required Future<List<GeoData>> Function(List<String> ids) loadFull,
    required this.toFeature,
    Iterable<(LayerModel, Map<String, dynamic>)> layers = const [],
  })  : _records = ViewportRecords(loadFull: loadFull),
        _sources = [...layers];

  /// Semua record project tanpa titik. Objek daftar yang baru berarti datanya berubah.
  final List<GeoData> Function() index;
  final FieldFeature Function(GeoData) toFeature;

  final ViewportRecords _records;
  final List<(LayerModel, Map<String, dynamic>)> _sources;
  late final Future<List<(FieldFeature, LatLngBounds)>> _layers = _readLayers();
  List<GeoData>? _seen;

  /// Lebih jauh dari [cameraRange], supaya tidak perlu memuat lagi di setiap langkah.
  static const reach = cameraRange + 20;

  /// Layer bisa berisi puluhan ribu fitur: setiap 8 ms layar diberi giliran, supaya kamera tidak macet.
  Future<List<(FieldFeature, LatLngBounds)>> _readLayers() async {
    final out = <(FieldFeature, LatLngBounds)>[];
    final turn = Stopwatch()..start();
    for (final (layer, json) in _sources) {
      for (final f in layerFeatures(layer, json)) {
        out.add(f);
        if (turn.elapsedMilliseconds < 8) continue;
        await Future<void>.delayed(Duration.zero);
        turn.reset();
      }
    }
    _sources.clear();
    return out;
  }

  Future<List<FieldFeature>> around(LatLng center) async {
    final now = index();
    if (!identical(now, _seen)) {
      _records.setIndex(now);
      _seen = now;
    }
    final frame = LocalFrame(center);
    final box = LatLngBounds(
        frame.toLatLng(const GroundPoint(-reach, -reach)), frame.toLatLng(const GroundPoint(reach, reach)));
    await _records.show(box);
    final layers = await _layers;
    return [
      for (final r in _records.records) toFeature(r),
      for (final (f, bounds) in layers)
        if (boundsIntersect(bounds, box)) f,
    ];
  }
}

/// Fitur GeoJSON [layer] beserta kotak batasnya. Fitur rusak dilewati, sama seperti di peta.
Iterable<(FieldFeature, LatLngBounds)> layerFeatures(LayerModel layer, Map<String, dynamic> geoJson) sync* {
  LatLng point(Object? c) {
    final xy = c as List;
    return LatLng((xy[1] as num).toDouble(), (xy[0] as num).toDouble());
  }

  List<LatLng> line(Object? c) => [for (final p in c as List) point(p)];

  final features = geoJson['features'];
  if (features is! List) return;
  for (final (i, f) in features.indexed) {
    try {
      final geometry = (f as Map)['geometry'] as Map;
      final c = geometry['coordinates'];
      final (shape, parts) = switch (geometry['type']) {
        'Point' => (FieldShape.point, [[point(c)]]),
        'MultiPoint' => (FieldShape.point, [for (final p in c as List) [point(p)]]),
        'LineString' => (FieldShape.line, [line(c)]),
        'MultiLineString' => (FieldShape.line, [for (final l in c as List) line(l)]),
        'Polygon' => (FieldShape.area, [for (final r in c as List) line(r)]),
        'MultiPolygon' => (FieldShape.area, [for (final p in c as List) for (final r in p as List) line(r)]),
        _ => (FieldShape.point, const <List<LatLng>>[]),
      };
      final all = [for (final p in parts) ...p];
      if (all.isEmpty) continue;
      final Color color = shape == FieldShape.point ? layer.style.fillColor : layer.style.strokeColor;
      final label = (f['properties'] as Map?)?[layer.labelField]?.toString() ?? '';
      yield (
        FieldFeature(
          id: 'layer:${layer.id}:$i',
          name: label.isEmpty ? layer.name : label,
          shape: shape,
          parts: parts,
          color: color,
        ),
        LatLngBounds.fromPoints(all),
      );
    } catch (_) {
      // Peta sudah mencatat jumlah fitur rusak di layer ini.
    }
  }
}
