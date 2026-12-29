import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../../models/route_result.dart';
import 'astar.dart';
import 'graph.dart';
import 'instructions.dart';
import 'pbf_reader.dart';
import 'route_builder.dart';
import 'snapper.dart';

/// Titik awal atau tujuan boleh digeser sejauh ini ke jaringan jalan yang tersambung.
const double _maxResnapMeters = 1000;

/// Rute dari ([fromLat],[fromLon]) ke ([toLat],[toLon]) di [g]. Null bila tidak ada jalur.
RouteResult? findRoute(
    RoadGraph g, double fromLat, double fromLon, double toLat, double toLon, RouteProfile profile) {
  final from = snap(g, fromLat, fromLon, accessBit: profile.accessBit);
  final to = snap(g, toLat, toLon, accessBit: profile.accessBit);
  if (from == null || to == null) return null;
  final route = _routeBetween(g, from, to, profile);
  if (route != null) return route;
  final moved = _connected(g, fromLat, fromLon, toLat, toLon, from, to, profile.accessBit);
  return moved == null ? null : _routeBetween(g, moved.$1, moved.$2, profile);
}

RouteResult? _routeBetween(RoadGraph g, SnapResult start, SnapResult end, RouteProfile profile) {
  // Node yang bisa dicapai dari titik awal, dan node yang bisa menuju titik tujuan.
  double cost(SnapResult s, int e, double fraction) => edgeCost(g, e, profile) * fraction;
  bool allowed(int e) => e >= 0 && g.edgeAccess[e] & profile.accessBit != 0;
  final startBack = g.reverseOf(start.fromNode, start.edge);
  final endBack = g.reverseOf(end.fromNode, end.edge);
  final starts = {
    if (allowed(start.edge)) start.toNode: cost(start, start.edge, 1 - start.t),
    if (allowed(startBack)) start.fromNode: cost(start, startBack, start.t),
  };
  final goals = {
    if (allowed(end.edge)) end.fromNode: cost(end, end.edge, end.t),
    if (allowed(endBack)) end.toNode: cost(end, endBack, 1 - end.t),
  };

  // Titik awal dan tujuan di ruas yang sama: langsung, kecuali harus melawan arah.
  RouteSegment? direct;
  var directCost = double.infinity;
  final sameWay = start.edge == end.edge;
  if (sameWay || end.edge == startBack) {
    final other = sameWay
        ? end
        : SnapResult(
            edge: start.edge,
            fromNode: start.fromNode,
            toNode: start.toNode,
            snappedLat: end.snappedLat,
            snappedLon: end.snappedLon,
            distanceMeters: end.distanceMeters,
            t: 1 - end.t);
    if (allowed(other.t >= start.t ? start.edge : startBack)) {
      direct = directSegment(g, start, other, profile);
      directCost = cost(start, start.edge, (other.t - start.t).abs());
    }
  }

  final found = aStarBetween(g, starts, goals, profile);
  final List<RouteSegment> segments;
  if (direct != null && (found == null || directCost <= found.cost)) {
    segments = [direct];
  } else if (found != null) {
    segments = routeSegments(g, found.path, profile, start: start, end: end);
  } else {
    return null;
  }
  final base = resultOf(segments);
  return RouteResult(
    points: base.points,
    instructions: instructionsFor(g, segments, profile),
    distance: base.distance,
    time: base.time,
  );
}

/// Titik terdekat bisa jatuh di jalan yang terpisah (halaman parkir, jalan yang belum disambung di
/// OSM, jalan satu arah tanpa jalan keluar). Salah satu atau kedua titik digeser ke jaringan yang
/// sama; pilih geseran terkecil.
(SnapResult, SnapResult)? _connected(RoadGraph g, double fromLat, double fromLon, double toLat,
    double toLon, SnapResult from, SnapResult to, int bit) {
  final components = g.componentsFor(bit);
  final a = components[from.fromNode], b = components[to.fromNode];
  final candidates = <(SnapResult, SnapResult)>[];
  void add(SnapResult? f, SnapResult? t) {
    if (f != null &&
        t != null &&
        f.distanceMeters - from.distanceMeters <= _maxResnapMeters &&
        t.distanceMeters - to.distanceMeters <= _maxResnapMeters) {
      candidates.add((f, t));
    }
  }

  add(from, snap(g, toLat, toLon, accessBit: bit, component: a));
  add(snap(g, fromLat, fromLon, accessBit: bit, component: b), to);
  final sizes = <int, int>{};
  for (final c in components) {
    sizes[c] = (sizes[c] ?? 0) + 1;
  }
  final largest = sizes.entries.reduce((x, y) => x.value >= y.value ? x : y).key;
  if (largest != a && largest != b) {
    add(snap(g, fromLat, fromLon, accessBit: bit, component: largest),
        snap(g, toLat, toLon, accessBit: bit, component: largest));
  }
  if (candidates.isEmpty) return null;
  double moved((SnapResult, SnapResult) c) => c.$1.distanceMeters + c.$2.distanceMeters;
  return candidates.reduce((x, y) => moved(x) <= moved(y) ? x : y);
}

/// Facade mesin routing offline pure-Dart (iOS). Meniru API yang dipakai `RoutingService` Android:
/// [initialize], [isInitialized], [calculateRoute].
///
/// Graph tinggal di satu isolate terpisah selama mesin hidup: membaca `.pbf` maupun mencari rute
/// tidak menahan tampilan, dan graph tidak pernah disalin.
class DartRoutingEngine {
  Isolate? _isolate;
  SendPort? _requests;
  final Set<Completer<RouteResult?>> _pending = {};
  int _generation = 0;

  bool get isInitialized => _requests != null;

  /// Muat & bangun graph dari file `.osm.pbf`. Return true bila siap.
  /// Idempoten: bila sudah terinisialisasi, di-skip kecuali [forceRebuild].
  Future<bool> initialize(String pbfPath, {bool forceRebuild = false}) async {
    if (isInitialized && !forceRebuild) return true;
    dispose();
    final generation = _generation;
    final ready = Completer<SendPort?>();
    final port = ReceivePort();
    port.listen((message) {
      if (message is SendPort) {
        ready.complete(message);
        return;
      }
      // Pesan lain: isolate berhenti (gagal membaca file, memori habis, atau dilepas).
      port.close();
      if (!ready.isCompleted) ready.complete(null);
      if (generation == _generation) dispose();
    });
    final Isolate isolate;
    try {
      isolate = await Isolate.spawn(_serve, (pbfPath, port.sendPort),
          onExit: port.sendPort, onError: port.sendPort);
    } catch (_) {
      port.close();
      return false;
    }
    final requests = await ready.future;
    // Dilepas atau diganti data lain selama memuat.
    if (requests == null || generation != _generation) {
      isolate.kill(priority: Isolate.immediate);
      return false;
    }
    _isolate = isolate;
    _requests = requests;
    return true;
  }

  /// Hitung rute dari (from) ke (to) untuk [profile] (car/car_recommended/foot).
  /// Null bila belum init, titik tak bisa di-snap, atau tak ada jalur.
  Future<RouteResult?> calculateRoute({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    String? profile,
  }) async {
    final requests = _requests;
    if (requests == null) return null;
    final done = Completer<RouteResult?>();
    _pending.add(done);
    final reply = ReceivePort();
    reply.listen((message) {
      if (!done.isCompleted) done.complete(message as RouteResult?);
    });
    requests.send((fromLat, fromLon, toLat, toLon, profileFromString(profile), reply.sendPort));
    try {
      return await done.future;
    } finally {
      reply.close();
      _pending.remove(done);
    }
  }

  /// Lepaskan graph (mis. saat ganti data/company). Pencarian yang berjalan selesai dengan null.
  void dispose() {
    _generation++;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _requests = null;
    for (final done in _pending.toList()) {
      if (!done.isCompleted) done.complete(null);
    }
  }
}

/// Isi isolate: bangun graph sekali, lalu jawab permintaan rute.
void _serve((String, SendPort) args) {
  final (path, host) = args;
  final graph = buildGraph(readOsmPbf(File(path).readAsBytesSync()));
  final requests = ReceivePort();
  host.send(requests.sendPort);
  requests.listen((message) {
    final (fromLat, fromLon, toLat, toLon, profile, reply) =
        message as (double, double, double, double, RouteProfile, SendPort);
    RouteResult? result;
    try {
      result = findRoute(graph, fromLat, fromLon, toLat, toLon, profile);
    } catch (_) {
      result = null;
    }
    reply.send(result);
  });
}
