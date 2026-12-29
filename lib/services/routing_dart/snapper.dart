import 'dart:math' as math;

import 'graph.dart';

/// Hasil snap sebuah titik query ke jaringan jalan.
class SnapResult {
  /// Edge terarah (fromNode → toNode) tempat titik diproyeksikan.
  final int edge;
  final int fromNode;
  final int toNode;

  /// Titik proyeksi pada edge (koordinat).
  final double snappedLat;
  final double snappedLon;

  /// Jarak dari query ke titik proyeksi (meter).
  final double distanceMeters;

  /// Posisi sepanjang edge fromNode→toNode, 0..1.
  final double t;

  const SnapResult({
    required this.edge,
    required this.fromNode,
    required this.toNode,
    required this.snappedLat,
    required this.snappedLon,
    required this.distanceMeters,
    required this.t,
  });
}

/// Cari edge terdekat ke ([qLat],[qLon]) dan proyeksikan titik ke edge itu. Hanya edge yang boleh
/// dilewati [accessBit]; [component] membatasi ke satu jaringan jalan (lihat
/// [RoadGraph.componentsFor]). Null bila tidak ada.
SnapResult? snap(RoadGraph g, double qLat, double qLon,
    {int accessBit = RoadGraph.carBit | RoadGraph.footBit, int? component}) {
  // Ruang lokal ter-skala (lon dikali cos(lat)), mendekati planar pada jarak pendek.
  final cosLat = math.cos(qLat * math.pi / 180.0);
  final components = component == null ? null : g.componentsFor(accessBit);

  var best = double.infinity;
  var bu = -1, be = -1;
  var bt = 0.0;
  for (var u = 0; u < g.nodeCount; u++) {
    if (components != null && components[u] != component) continue;
    final ax = (g.nodeLon[u] - qLon) * cosLat, ay = g.nodeLat[u] - qLat;
    for (var e = g.csrOffset[u]; e < g.csrOffset[u + 1]; e++) {
      if (g.edgeAccess[e] & accessBit == 0) continue;
      final v = g.edgeTarget[e];
      if (components != null && components[v] != component) continue;
      final dx = (g.nodeLon[v] - qLon) * cosLat - ax, dy = g.nodeLat[v] - qLat - ay;
      final len2 = dx * dx + dy * dy;
      final t = len2 > 0 ? (-(ax * dx + ay * dy) / len2).clamp(0.0, 1.0) : 0.0;
      final px = ax + t * dx, py = ay + t * dy;
      final d = px * px + py * py;
      if (d < best) {
        best = d;
        bu = u;
        be = e;
        bt = t;
      }
    }
  }

  if (be < 0) return null;
  final v = g.edgeTarget[be];
  final lat = g.nodeLat[bu] + bt * (g.nodeLat[v] - g.nodeLat[bu]);
  final lon = g.nodeLon[bu] + bt * (g.nodeLon[v] - g.nodeLon[bu]);
  return SnapResult(
    edge: be,
    fromNode: bu,
    toNode: v,
    snappedLat: lat,
    snappedLon: lon,
    distanceMeters: haversineMeters(qLat, qLon, lat, lon),
    t: bt,
  );
}
