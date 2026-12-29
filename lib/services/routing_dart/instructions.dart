import 'dart:math' as math;

import '../../models/route_result.dart';
import 'astar.dart';
import 'graph.dart';
import 'route_builder.dart';

/// Seperti [instructionsFor] untuk path node saja.
List<RouteInstruction> buildInstructions(
        RoadGraph g, List<int> path, RouteProfile profile) =>
    instructionsFor(g, routeSegments(g, path, profile), profile);

/// Bangun daftar [RouteInstruction] turn-by-turn dari potongan rute.
///
/// Instruksi baru hanya di persimpangan yang benar-benar perlu dijelaskan, atau saat nama jalan
/// berganti. Tikungan jalan bukan belokan: OSM menggambar tikungan dengan banyak node. Selalu
/// diakhiri instruksi `finish`; `interval` = indeks titik tempat instruksi mulai.
List<RouteInstruction> instructionsFor(
    RoadGraph g, List<RouteSegment> segments, RouteProfile profile) {
  final starts = <({int pt, int sign, String name})>[];
  for (var i = 0; i < segments.length; i++) {
    final name = g.nameOf(g.edgeNameId[segments[i].edge]);
    if (i == 0) {
      starts.add((pt: 0, sign: TurnSign.continueOnStreet, name: name));
      continue;
    }
    final sign = _turnAt(g, segments[i - 1], segments[i], name, profile);
    if (sign != null) starts.add((pt: i, sign: sign, name: name));
  }

  final out = <RouteInstruction>[];
  for (var k = 0; k < starts.length; k++) {
    final s = starts[k];
    final end = k + 1 < starts.length ? starts[k + 1].pt : segments.length;
    var distance = 0.0, seconds = 0.0;
    for (var j = s.pt; j < end; j++) {
      distance += segments[j].length;
      seconds += segments[j].seconds;
    }
    out.add(RouteInstruction(
      text: _text(s.sign, s.name, first: k == 0),
      distance: distance,
      time: (seconds * 1000).round(),
      sign: s.sign,
      interval: s.pt,
    ));
  }
  out.add(RouteInstruction(
    text: 'You have arrived',
    distance: 0,
    time: 0,
    sign: TurnSign.finish,
    interval: segments.length,
  ));
  return out;
}

/// Belokan dari [before] ke [after], atau null bila cukup mengikuti jalan.
int? _turnAt(RoadGraph g, RouteSegment before, RouteSegment after, String name,
    RouteProfile profile) {
  final heading = _bearing(before.fromLat, before.fromLon, before.toLat, before.toLon);
  final delta =
      _normDelta(_bearing(after.fromLat, after.fromLon, after.toLat, after.toLon) - heading);
  final sign = _signFor(delta);
  final previousName = g.nameOf(g.edgeNameId[before.edge]);
  final renamed = name.isNotEmpty && name != previousName;

  // Pilihan lain di node ini: bukan jalan datang, bukan jalan yang diambil.
  final others = <({double delta, int edge})>[];
  final node = after.node;
  for (var e = g.csrOffset[node]; e < g.csrOffset[node + 1]; e++) {
    if (e == after.edge || g.edgeAccess[e] & profile.accessBit == 0) continue;
    final v = g.edgeTarget[e];
    final d = _normDelta(
        _bearing(after.fromLat, after.fromLon, g.latOf(v), g.lonOf(v)) - heading);
    final back = g.latOf(v) == before.fromLat && g.lonOf(v) == before.fromLon;
    if (back || d.abs() > 178) continue;
    others.add((delta: d, edge: e));
  }

  if (others.isEmpty) return renamed ? sign : null;
  final speed = g.edgeSpeed[after.edge];
  bool slowerBy(double factor) => others.every((o) => g.edgeSpeed[o.edge] * factor < speed);
  if (sign.abs() > 1) {
    // Jalan yang sama menikung, dan semua cabangnya jauh lebih kecil.
    return !renamed && name == previousName && name.isNotEmpty && slowerBy(2) ? null : sign;
  }

  // Hampir lurus: hanya perlu dijelaskan di percabangan.
  final fork = others.where((o) => o.delta.abs() < _forkDegrees).toList();
  if (fork.isNotEmpty && !slowerBy(1)) {
    final nearest = fork.reduce((a, b) => a.delta.abs() < b.delta.abs() ? a : b);
    // Jalan lurus dengan cabang ke samping tetap lurus.
    if (delta.abs() >= 6 || nearest.delta.abs() <= 9) {
      return nearest.delta < delta ? TurnSign.keepRight : TurnSign.keepLeft;
    }
  }
  return renamed ? sign : null;
}

const double _forkDegrees = 46;

/// Klasifikasi belokan dari selisih bearing (derajat, +kanan / -kiri); batas sudut GraphHopper.
int _signFor(double delta) {
  final a = delta.abs();
  final right = delta > 0;
  if (a < 11.5) return TurnSign.continueOnStreet;
  if (a < 46) return right ? TurnSign.turnSlightRight : TurnSign.turnSlightLeft;
  if (a < 103) return right ? TurnSign.turnRight : TurnSign.turnLeft;
  if (a > 170) return TurnSign.uTurn;
  return right ? TurnSign.turnSharpRight : TurnSign.turnSharpLeft;
}

String _text(int sign, String name, {required bool first}) {
  final onto = name.isEmpty ? '' : ' onto $name';
  final on = name.isEmpty ? '' : ' on $name';
  switch (sign) {
    case TurnSign.uTurn:
      return 'Make a U-turn$onto';
    case TurnSign.turnSharpLeft:
      return 'Sharp left$onto';
    case TurnSign.turnLeft:
      return 'Turn left$onto';
    case TurnSign.turnSlightLeft:
      return 'Slight left$onto';
    case TurnSign.turnSlightRight:
      return 'Slight right$onto';
    case TurnSign.keepLeft:
      return 'Keep left$onto';
    case TurnSign.keepRight:
      return 'Keep right$onto';
    case TurnSign.turnRight:
      return 'Turn right$onto';
    case TurnSign.turnSharpRight:
      return 'Sharp right$onto';
    case TurnSign.finish:
      return 'You have arrived';
    case TurnSign.continueOnStreet:
    default:
      if (first) return name.isEmpty ? 'Head out' : 'Continue$on';
      return name.isEmpty ? 'Continue' : 'Continue$onto';
  }
}

/// Bearing awal dari (lat1,lon1) ke (lat2,lon2), derajat 0..360 (0 = utara).
double _bearing(double lat1, double lon1, double lat2, double lon2) {
  final phi1 = _rad(lat1), phi2 = _rad(lat2);
  final dLon = _rad(lon2 - lon1);
  final y = math.sin(dLon) * math.cos(phi2);
  final x = math.cos(phi1) * math.sin(phi2) -
      math.sin(phi1) * math.cos(phi2) * math.cos(dLon);
  final deg = math.atan2(y, x) * 180 / math.pi;
  return (deg + 360) % 360;
}

/// Normalisasi selisih bearing ke (-180, 180].
double _normDelta(double d) {
  var x = d;
  while (x > 180) {
    x -= 360;
  }
  while (x <= -180) {
    x += 360;
  }
  return x;
}

double _rad(double deg) => deg * math.pi / 180.0;
