import 'dart:typed_data';

import 'graph.dart';

/// Profil routing, aturan GraphHopper 7: `car` = murni waktu tempuh, `car_recommended` = waktu
/// dibagi prioritas kelas jalan, `foot` = waktu dibagi prioritas pejalan kaki.
enum RouteProfile { car, carRecommended, foot }

extension RouteProfileAccess on RouteProfile {
  int get accessBit => this == RouteProfile.foot ? RoadGraph.footBit : RoadGraph.carBit;

  /// Kecepatan nyata di ruas, untuk ETA.
  double speedOn(double carKmh) => this == RouteProfile.foot ? footSpeedKmh : carKmh;
}

/// Peta string profil (dikirim RoutingService) → enum. Default: car.
RouteProfile profileFromString(String? s) {
  switch (s) {
    case 'foot':
      return RouteProfile.foot;
    case 'car_recommended':
      return RouteProfile.carRecommended;
    case 'car':
    default:
      return RouteProfile.car;
  }
}

/// Kecepatan jalan kaki (km/jam).
const double footSpeedKmh = 5.0;

/// A* dari [start] ke [goal] (indeks node) untuk [profile].
/// Return urutan indeks node (termasuk start & goal), atau null bila tak ada jalur.
List<int>? aStar(RoadGraph g, int start, int goal, RouteProfile profile) {
  final n = g.nodeCount;
  if (start < 0 || goal < 0 || start >= n || goal >= n) return null;
  return aStarBetween(g, {start: 0}, {goal: 0}, profile)?.path;
}

/// A* dari salah satu node [starts] ke salah satu node [goals]. Nilainya = biaya dari titik
/// pengguna ke node itu (detik), karena titik biasanya jatuh di tengah ruas.
({List<int> path, double cost})? aStarBetween(
    RoadGraph g, Map<int, double> starts, Map<int, double> goals, RouteProfile profile) {
  if (starts.isEmpty || goals.isEmpty) return null;
  final n = g.nodeCount; // indeks n = tujuan semu di belakang semua goal
  final gScore = Float64List(n + 1)..fillRange(0, n + 1, double.infinity);
  final cameFrom = Int32List(n + 1)..fillRange(0, n + 1, -1);
  final closed = Uint8List(n + 1);
  final bit = profile.accessBit;
  final hMax = profile == RouteProfile.foot ? footSpeedKmh * maxFootPriority : maxCarKmh;
  final targets = [for (final e in goals.entries) (g.latOf(e.key), g.lonOf(e.key), e.value)];

  double heuristic(int node) {
    if (node == n) return 0;
    var best = double.infinity;
    for (final (lat, lon, extra) in targets) {
      final h = haversineMeters(g.nodeLat[node], g.nodeLon[node], lat, lon) * 3.6 / hMax + extra;
      if (h < best) best = h;
    }
    return best;
  }

  final heap = _MinHeap();
  void relax(int node, int from, double cost) {
    if (closed[node] == 1 || cost >= gScore[node]) return;
    gScore[node] = cost;
    cameFrom[node] = from;
    heap.push(cost + heuristic(node), node);
  }

  starts.forEach((node, cost) => relax(node, -1, cost));
  while (!heap.isEmpty) {
    final u = heap.pop();
    if (closed[u] == 1) continue;
    if (u == n) return (path: _reconstruct(cameFrom, cameFrom[n]), cost: gScore[n]);
    closed[u] = 1;
    final last = goals[u];
    if (last != null) relax(n, u, gScore[u] + last);
    for (var e = g.csrOffset[u]; e < g.csrOffset[u + 1]; e++) {
      if (g.edgeAccess[e] & bit == 0) continue;
      relax(g.edgeTarget[e], u, gScore[u] + edgeCost(g, e, profile));
    }
  }
  return null;
}

/// Edge yang dipakai antara node [u]→[v] untuk [profile]; bila ada beberapa, yang termurah.
/// -1 bila tidak ada.
int edgeBetween(RoadGraph g, int u, int v, RouteProfile profile) {
  var best = -1;
  for (var e = g.csrOffset[u]; e < g.csrOffset[u + 1]; e++) {
    if (g.edgeTarget[e] != v || g.edgeAccess[e] & profile.accessBit == 0) continue;
    if (best < 0 || edgeCost(g, e, profile) < edgeCost(g, best, profile)) best = e;
  }
  return best;
}

/// Biaya edge (detik) sesuai profil.
double edgeCost(RoadGraph g, int e, RouteProfile profile) {
  final seconds = g.edgeLength[e] * 3.6 / profile.speedOn(g.edgeSpeed[e]);
  switch (profile) {
    case RouteProfile.car:
      return seconds;
    case RouteProfile.carRecommended:
      return seconds / roadClassPriority(g.highwayOf(e));
    case RouteProfile.foot:
      return seconds / g.edgeFootPriority[e];
  }
}

/// Prioritas berdasarkan JENIS highway (1.0 = paling disukai; makin kecil makin dihindari), sama
/// dengan RecommendedWeighting di RoutingPlugin.kt.
double roadClassPriority(String highway) {
  switch (highway.endsWith('_link') ? highway.substring(0, highway.length - 5) : highway) {
    case 'motorway':
    case 'trunk':
    case 'primary':
      return 1.0;
    case 'secondary':
      return 0.85;
    case 'tertiary':
      return 0.7;
    case 'unclassified':
      return 0.6;
    case 'residential':
      return 0.5;
    case 'service':
      return 0.3;
    case 'track':
      return 0.15;
    default:
      return 0.4;
  }
}

List<int> _reconstruct(Int32List cameFrom, int goal) {
  final path = <int>[goal];
  var cur = goal;
  while (cameFrom[cur] != -1) {
    cur = cameFrom[cur];
    path.add(cur);
  }
  return path.reversed.toList();
}

/// Binary min-heap (paralel: skor f + node), lazy-delete via `closed` di A*.
class _MinHeap {
  final List<double> _f = [];
  final List<int> _n = [];

  bool get isEmpty => _f.isEmpty;

  void push(double f, int node) {
    _f.add(f);
    _n.add(node);
    var i = _f.length - 1;
    while (i > 0) {
      final p = (i - 1) >> 1;
      if (_f[p] <= _f[i]) break;
      _swap(i, p);
      i = p;
    }
  }

  int pop() {
    final top = _n[0];
    final last = _f.length - 1;
    _f[0] = _f[last];
    _n[0] = _n[last];
    _f.removeLast();
    _n.removeLast();
    final size = _f.length;
    var i = 0;
    while (true) {
      final l = 2 * i + 1, r = 2 * i + 2;
      var s = i;
      if (l < size && _f[l] < _f[s]) s = l;
      if (r < size && _f[r] < _f[s]) s = r;
      if (s == i) break;
      _swap(i, s);
      i = s;
    }
    return top;
  }

  void _swap(int a, int b) {
    final tf = _f[a];
    _f[a] = _f[b];
    _f[b] = tf;
    final tn = _n[a];
    _n[a] = _n[b];
    _n[b] = tn;
  }
}
