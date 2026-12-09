import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../models/geo_data_model.dart';
import '../../utils/geometry_stats.dart';
import '../../widgets/map/project_feature_layers.dart' show boundsIntersect;

/// Kotak batas dari statistik geometri; null bila record tanpa titik.
LatLngBounds? statsBounds(GeometryStats s) {
  final (south, west, north, east) = (s.minLat, s.minLng, s.maxLat, s.maxLng);
  if (south == null || west == null || north == null || east == null) return null;
  return LatLngBounds(LatLng(south, west), LatLng(north, east));
}

/// [b] diperluas [margin] × tinggi/lebarnya ke setiap sisi.
LatLngBounds expandBounds(LatLngBounds b, double margin) {
  final dLat = (b.north - b.south) * margin;
  final dLng = (b.east - b.west) * margin;
  return LatLngBounds(LatLng(b.south - dLat, b.west - dLng), LatLng(b.north + dLat, b.east + dLng));
}

bool _contains(LatLngBounds outer, LatLngBounds inner) =>
    inner.south >= outer.south &&
    inner.north <= outer.north &&
    inner.west >= outer.west &&
    inner.east <= outer.east;

/// Record peta yang dimuat per area layar (tasks/spec-locimap-port.md P4 (G4)).
///
/// [index] berisi semua record project tanpa titik (atribut dan kotak batas, lihat
/// `DatabaseService.loadGeoDataListChecked`); dipakai juga untuk cek duplikat. [records] hanya
/// record penuh yang kotak batasnya bersinggungan dengan area layar ditambah [margin] di tiap sisi.
/// Selama layar tetap di dalam area yang sudah dimuat, tidak ada yang dibaca lagi.
class ViewportRecords {
  ViewportRecords({required this.loadFull, this.margin = 0.5});

  /// Record penuh untuk id yang diminta (urutan bebas; id yang hilang dilewati).
  final Future<List<GeoData>> Function(List<String> ids) loadFull;
  final double margin;

  List<GeoData> _index = const [];
  Map<String, GeoData> _loaded = const {};
  LatLngBounds? _area;
  bool _stale = true;
  int _generation = 0;

  List<GeoData> get index => _index;
  List<GeoData> get records => _loaded.values.toList();

  /// Indeks baru (record disimpan, dihapus, atau di-sync). Record di layar tetap tampil sampai
  /// [show] berikutnya memuat ulang semuanya, karena isinya bisa berubah tanpa kotak batasnya.
  void setIndex(List<GeoData> index) {
    _index = index;
    _stale = true;
    _generation++;
  }

  /// Muat record untuk [viewport]. True bila [records] berubah; false bila tidak perlu memuat atau
  /// permintaan ini sudah digantikan permintaan yang lebih baru.
  Future<bool> show(LatLngBounds viewport) async {
    final area = _area;
    if (!_stale && area != null && _contains(area, viewport)) return false;
    final generation = ++_generation;
    final wanted = expandBounds(viewport, margin);
    final ids = [
      for (final g in _index)
        if (statsBounds(g.geometryStats) case final b? when boundsIntersect(b, wanted)) g.id,
    ];
    final reuse = _stale ? const <String, GeoData>{} : _loaded;
    final missing = [for (final id in ids) if (!reuse.containsKey(id)) id];
    final fetched = missing.isEmpty ? const <GeoData>[] : await loadFull(missing);
    if (generation != _generation) return false;
    final byId = {for (final g in fetched) g.id: g};
    _loaded = {
      for (final id in ids)
        if (reuse[id] ?? byId[id] case final g?) id: g,
    };
    _area = wanted;
    _stale = false;
    return true;
  }
}
