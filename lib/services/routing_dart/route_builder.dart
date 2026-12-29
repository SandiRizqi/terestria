import '../../models/route_result.dart';
import 'astar.dart';
import 'graph.dart';
import 'snapper.dart';

/// Satu potong garis lurus di rute. [node] = node graph di pangkalnya, -1 bila pangkalnya titik
/// pengguna di tengah ruas.
class RouteSegment {
  final double fromLat, fromLon, toLat, toLon;
  final double length; // meter
  final double seconds; // waktu nyata, bukan biaya recommended
  final int edge;
  final int node;
  const RouteSegment(this.fromLat, this.fromLon, this.toLat, this.toLon, this.length, this.seconds,
      this.edge, this.node);
}

RouteSegment _segment(RoadGraph g, int e, RouteProfile profile, double fromLat, double fromLon,
    double toLat, double toLon, double fraction, int node) {
  final length = g.edgeLength[e] * fraction;
  return RouteSegment(fromLat, fromLon, toLat, toLon, length,
      length * 3.6 / profile.speedOn(g.edgeSpeed[e]), e, node);
}

/// Path A* (indeks node) → potongan rute. [start]/[end]: titik pengguna di tengah ruas, disambung
/// ke node pertama/terakhir.
List<RouteSegment> routeSegments(RoadGraph g, List<int> path, RouteProfile profile,
    {SnapResult? start, SnapResult? end}) {
  final out = <RouteSegment>[];
  if (path.isEmpty) return out;
  if (start != null) {
    final forward = path.first == start.toNode;
    final fraction = forward ? 1 - start.t : start.t;
    if (fraction > 0) {
      out.add(_segment(g, start.edge, profile, start.snappedLat, start.snappedLon,
          g.latOf(path.first), g.lonOf(path.first), fraction, -1));
    }
  }
  for (var i = 0; i + 1 < path.length; i++) {
    final u = path[i], v = path[i + 1];
    final e = edgeBetween(g, u, v, profile);
    out.add(_segment(g, e, profile, g.latOf(u), g.lonOf(u), g.latOf(v), g.lonOf(v), 1, u));
  }
  if (end != null) {
    final forward = path.last == end.fromNode;
    final fraction = forward ? end.t : 1 - end.t;
    if (fraction > 0) {
      out.add(_segment(g, end.edge, profile, g.latOf(path.last), g.lonOf(path.last),
          end.snappedLat, end.snappedLon, fraction, path.last));
    }
  }
  return out;
}

/// Rute di dalam satu ruas: titik awal dan tujuan jatuh di edge yang sama.
RouteSegment directSegment(RoadGraph g, SnapResult start, SnapResult end, RouteProfile profile) =>
    _segment(g, start.edge, profile, start.snappedLat, start.snappedLon, end.snappedLat,
        end.snappedLon, (end.t - start.t).abs(), -1);

/// Potongan rute → [RouteResult]: geometri + total jarak (m) + total waktu (ms). Instruksi diisi
/// terpisah oleh facade.
RouteResult resultOf(List<RouteSegment> segments) {
  var distance = 0.0, seconds = 0.0;
  for (final s in segments) {
    distance += s.length;
    seconds += s.seconds;
  }
  return RouteResult(
    points: [
      if (segments.isNotEmpty) RoutePoint(segments.first.fromLat, segments.first.fromLon),
      for (final s in segments) RoutePoint(s.toLat, s.toLon),
    ],
    instructions: const [],
    distance: distance,
    time: (seconds * 1000).round(),
  );
}

/// Seperti [resultOf] untuk path node saja.
RouteResult buildRouteResult(RoadGraph g, List<int> path, RouteProfile profile) =>
    resultOf(routeSegments(g, path, profile));
