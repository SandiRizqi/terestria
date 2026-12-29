import 'dart:math' as math;
import 'dart:typed_data';

import 'pbf_reader.dart';

/// Graph jalan routable (CSR / compressed sparse row) untuk mesin routing iOS.
///
/// Edge disimpan TERARAH: tiap ruas OSM jadi dua edge (maju & balik). Bit [carBit] dan [footBit]
/// menandai siapa yang boleh melewati arah itu. Aturan akses dan kecepatan disamakan dengan
/// GraphHopper 7 (mesin Android), supaya rute di kedua HP sama.
class RoadGraph {
  static const int carBit = 1;
  static const int footBit = 2;

  final Float64List nodeLat; // N
  final Float64List nodeLon; // N
  final Int32List csrOffset; // N+1
  final Int32List edgeTarget; // M (indeks node tujuan)
  final Float32List edgeLength; // M (meter)
  final Float32List edgeSpeed; // M (km/jam, mobil)
  final Uint8List edgeAccess; // M (carBit | footBit)
  final Float32List edgeFootPriority; // M (1 = netral, lebih besar = disukai pejalan kaki)
  final Int32List edgeNameId; // M (indeks ke names, -1 = tanpa nama)
  final Uint8List edgeHighway; // M (indeks ke highwayNames — jenis jalan)
  final List<String> names;
  final List<String> highwayNames;
  final Map<int, int> _osmIdToIndex;
  final Map<int, Int32List> _components = {};

  RoadGraph._({
    required this.nodeLat,
    required this.nodeLon,
    required this.csrOffset,
    required this.edgeTarget,
    required this.edgeLength,
    required this.edgeSpeed,
    required this.edgeAccess,
    required this.edgeFootPriority,
    required this.edgeNameId,
    required this.edgeHighway,
    required this.names,
    required this.highwayNames,
    required Map<int, int> osmIdToIndex,
  }) : _osmIdToIndex = osmIdToIndex;

  int get nodeCount => nodeLat.length;
  int get edgeCount => edgeTarget.length;

  int? indexOfOsmId(int osmId) => _osmIdToIndex[osmId];
  double latOf(int node) => nodeLat[node];
  double lonOf(int node) => nodeLon[node];
  String nameOf(int nameId) => nameId >= 0 ? names[nameId] : '';

  /// Jenis highway edge (mis. 'residential', 'track') — untuk prioritas rute.
  String highwayOf(int edgeIndex) => highwayNames[edgeHighway[edgeIndex]];

  /// Edge arah sebaliknya dari edge [e] yang keluar dari [from].
  int reverseOf(int from, int e) {
    final to = edgeTarget[e];
    for (var r = csrOffset[to]; r < csrOffset[to + 1]; r++) {
      if (edgeTarget[r] == from && edgeLength[r] == edgeLength[e]) return r;
    }
    return -1;
  }

  /// Nomor jaringan jalan setiap node untuk pengguna [accessBit]: dua node dengan nomor sama bisa
  /// saling dicapai, dengan arah jalan diperhitungkan. Dihitung sekali lalu disimpan.
  Int32List componentsFor(int accessBit) =>
      _components.putIfAbsent(accessBit, () => _stronglyConnected(accessBit));

  /// Algoritma Tarjan tanpa rekursi (jalan yang panjang akan menghabiskan stack).
  Int32List _stronglyConnected(int accessBit) {
    final component = Int32List(nodeCount)..fillRange(0, nodeCount, -1);
    final order = Int32List(nodeCount); // 0 = belum dikunjungi
    final low = Int32List(nodeCount);
    final nextEdge = Int32List.fromList(csrOffset);
    final parent = Int32List(nodeCount);
    final open = Int32List(nodeCount);
    var openCount = 0, visited = 0;

    void enter(int node, int from) {
      parent[node] = from;
      order[node] = low[node] = ++visited;
      open[openCount++] = node;
    }

    for (var root = 0; root < nodeCount; root++) {
      if (order[root] != 0) continue;
      enter(root, -1);
      var u = root;
      while (u != -1) {
        if (nextEdge[u] < csrOffset[u + 1]) {
          final e = nextEdge[u]++;
          if (edgeAccess[e] & accessBit == 0) continue;
          final v = edgeTarget[e];
          if (order[v] == 0) {
            enter(v, u);
            u = v;
          } else if (component[v] == -1 && order[v] < low[u]) {
            low[u] = order[v];
          }
          continue;
        }
        if (low[u] == order[u]) {
          int v;
          do {
            v = open[--openCount];
            component[v] = u;
          } while (v != u);
        }
        final up = parent[u];
        if (up != -1 && low[u] < low[up]) low[up] = low[u];
        u = up;
      }
    }
    return component;
  }

  /// Edge keluar dari [node] (untuk instruksi dan uji).
  List<({int to, double length, double speed, bool car, String name, String highway})>
      edgesFrom(int node) {
    final out =
        <({int to, double length, double speed, bool car, String name, String highway})>[];
    for (var e = csrOffset[node]; e < csrOffset[node + 1]; e++) {
      out.add((
        to: edgeTarget[e],
        length: edgeLength[e],
        speed: edgeSpeed[e],
        car: edgeAccess[e] & carBit != 0,
        name: nameOf(edgeNameId[e]),
        highway: highwayOf(e),
      ));
    }
    return out;
  }
}

/// Bangun [RoadGraph] dari hasil [readOsmPbf]. Dua kali jalan (hitung, lalu isi) langsung ke array
/// bertipe, supaya data satu kabupaten tidak membuat jutaan objek sementara.
RoadGraph buildGraph(OsmData data) {
  final n = data.nodes.length;
  final idToIndex = <int, int>{};
  final lat = Float64List(n);
  final lon = Float64List(n);
  for (var i = 0; i < n; i++) {
    final node = data.nodes[i];
    idToIndex[node.id] = i;
    lat[i] = node.lat;
    lon[i] = node.lon;
  }

  final names = <String>[];
  final nameIndex = <String, int>{};
  int nameIdOf(String? s) {
    if (s == null || s.isEmpty) return -1;
    return nameIndex.putIfAbsent(s, () {
      names.add(s);
      return names.length - 1;
    });
  }

  final highwayNames = <String>[];
  final highwayIndex = <String, int>{};
  int highwayIdOf(String h) => highwayIndex.putIfAbsent(h, () {
        highwayNames.add(h);
        return highwayNames.length - 1;
      });

  // Segmen yang dipakai: way dengan highway, dua node yang ada dan berbeda.
  void forEachSegment(void Function(OsmWay way, int u, int v) visit) {
    for (final w in data.ways) {
      if (w.tags['highway'] == null) continue;
      for (var k = 0; k + 1 < w.refs.length; k++) {
        final u = idToIndex[w.refs[k]], v = idToIndex[w.refs[k + 1]];
        if (u != null && v != null && u != v) visit(w, u, v);
      }
    }
  }

  final offset = Int32List(n + 1);
  forEachSegment((_, u, v) {
    offset[u + 1]++;
    offset[v + 1]++;
  });
  for (var i = 0; i < n; i++) {
    offset[i + 1] += offset[i];
  }
  final m = offset[n];
  final target = Int32List(m);
  final length = Float32List(m);
  final speeds = Float32List(m);
  final access = Uint8List(m);
  final footPriorities = Float32List(m);
  final nameIds = Int32List(m);
  final highwayIds = Uint8List(m);
  final next = Int32List.fromList(offset);

  OsmWay? current;
  var speed = 0.0, footPriority = 1.0, forward = 0, backward = 0, nameId = -1, highwayId = 0;
  forEachSegment((w, u, v) {
    if (!identical(w, current)) {
      current = w;
      final highway = w.tags['highway']!;
      speed = _speedFor(highway, w.tags);
      footPriority = _footPriority(highway, w.tags);
      nameId = nameIdOf(w.tags['name']);
      highwayId = highwayIdOf(highway);
      final car = _carAllowed(highway, w.tags) ? RoadGraph.carBit : 0;
      final foot = _footAllowed(highway, w.tags) ? RoadGraph.footBit : 0;
      final oneway = _onewayOf(w.tags);
      // Pejalan kaki tidak terikat satu arah.
      forward = foot | (oneway >= 0 ? car : 0);
      backward = foot | (oneway <= 0 ? car : 0);
    }
    final len = haversineMeters(lat[u], lon[u], lat[v], lon[v]);
    void put(int from, int to, int allowed) {
      final e = next[from]++;
      target[e] = to;
      length[e] = len;
      speeds[e] = speed;
      access[e] = allowed;
      footPriorities[e] = footPriority;
      nameIds[e] = nameId;
      highwayIds[e] = highwayId;
    }

    put(u, v, forward);
    put(v, u, backward);
  });

  return RoadGraph._(
    nodeLat: lat,
    nodeLon: lon,
    csrOffset: offset,
    edgeTarget: target,
    edgeLength: length,
    edgeSpeed: speeds,
    edgeAccess: access,
    edgeFootPriority: footPriorities,
    edgeNameId: nameIds,
    edgeHighway: highwayIds,
    names: names,
    highwayNames: highwayNames,
    osmIdToIndex: idToIndex,
  );
}

// Aturan GraphHopper 7: CarAccessParser, FootAccessParser, FootPriorityParser,
// CarAverageSpeedParser.

const Set<String> _closed = {'no', 'restricted', 'military', 'emergency', 'private', 'permit'};
const Set<String> _closedToCars = {..._closed, 'agricultural', 'forestry', 'delivery'};
const Set<String> _goodTracks = {'grade1', 'grade2', 'grade3'};
const Set<String> _footOnly = {'footway', 'path', 'steps', 'pedestrian', 'platform', 'cycleway'};

String? _firstTag(Map<String, String> tags, List<String> keys) {
  for (final k in keys) {
    final v = tags[k];
    if (v != null && v.isNotEmpty) return v;
  }
  return null;
}

bool _carAllowed(String highway, Map<String, String> tags) {
  if (!_carSpeed.containsKey(highway)) return false;
  final track = tags['tracktype'];
  if (highway == 'track' && track != null && !_goodTracks.contains(track)) return false;
  return !_closedToCars
      .contains(_firstTag(tags, const ['motorcar', 'motor_vehicle', 'vehicle', 'access']));
}

bool _footAllowed(String highway, Map<String, String> tags) {
  if (highway.startsWith('motorway')) return false;
  if (!_carSpeed.containsKey(highway) && !_footOnly.contains(highway)) return false;
  return !_closed.contains(_firstTag(tags, const ['foot', 'access']));
}

/// Pejalan kaki menyukai jalan kecil dan menghindari jalan besar.
double _footPriority(String highway, Map<String, String> tags) {
  if (tags['foot'] == 'designated') return maxFootPriority;
  final limit = _maxSpeed(tags['maxspeed']);
  if (_footOnly.contains(highway) && highway != 'cycleway' ||
      const {'living_street', 'track', 'residential', 'service'}.contains(highway) ||
      (limit != null && limit <= 20)) {
    return maxFootPriority;
  }
  final noSidewalk = const {'no', 'none', 'separate'}.contains(tags['sidewalk']);
  if ((limit != null && limit > 50) ||
      RegExp(r'^(trunk|primary|secondary|tertiary)').hasMatch(highway)) {
    if (noSidewalk) return 0.3;
    return const {'yes', 'both', 'left', 'right'}.contains(tags['sidewalk']) ? 0.9 : 0.8;
  }
  return noSidewalk ? 0.8 : 1.0;
}

const double maxFootPriority = 1.2;

/// 1 = searah urutan node, -1 = berlawanan, 0 = dua arah.
int _onewayOf(Map<String, String> tags) {
  switch (tags['oneway']) {
    case 'yes':
    case 'true':
    case '1':
      return 1;
    case '-1':
      return -1;
  }
  return tags['junction'] == 'roundabout' || tags['junction'] == 'circular' ? 1 : 0;
}

/// Kecepatan mobil (km/jam): 90% dari maxspeed bila ada, selain itu default jenis jalan dengan
/// batas 30 untuk permukaan buruk.
double _speedFor(String highway, Map<String, String> tags) {
  final limit = _maxSpeed(tags['maxspeed']);
  if (limit != null) return math.min(limit * 0.9, maxCarKmh);
  var speed = _carSpeed[highway] ?? 10.0;
  if (highway == 'track') speed = const {'grade1': 20.0, 'grade3': 10.0}[tags['tracktype']] ?? speed;
  return _badSurfaces.contains(tags['surface']) ? math.min(speed, 30) : speed;
}

double? _maxSpeed(String? raw) {
  final m = raw == null ? null : RegExp(r'^\s*(\d+(?:\.\d+)?)\s*(mph)?').firstMatch(raw);
  if (m == null) return null;
  final v = double.parse(m.group(1)!) * (m.group(2) == null ? 1 : 1.609344);
  return v >= 5 ? v : null;
}

/// Tidak ada jalan yang lebih cepat dari ini; dipakai perkiraan jarak di A*.
const double maxCarKmh = 140;

const Map<String, double> _carSpeed = {
  'motorway': 100,
  'motorway_link': 70,
  'trunk': 70,
  'trunk_link': 65,
  'primary': 65,
  'primary_link': 60,
  'secondary': 60,
  'secondary_link': 50,
  'tertiary': 50,
  'tertiary_link': 40,
  'unclassified': 30,
  'residential': 30,
  'living_street': 5,
  'service': 20,
  'road': 20,
  'track': 15,
};

const Set<String> _badSurfaces = {
  'cobblestone', 'grass_paver', 'gravel', 'sand', 'paving_stones', 'dirt', 'ground', 'grass',
  'unpaved', 'compacted', //
};

/// Jarak great-circle (meter) — dipakai bersama graph & snapper.
double haversineMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0; // meter
  final dLat = _rad(lat2 - lat1);
  final dLon = _rad(lon2 - lon1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(lat1)) *
          math.cos(_rad(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

double _rad(double deg) => deg * math.pi / 180.0;
