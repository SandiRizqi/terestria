import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/route_result.dart';
import 'package:geoform_app/services/routing_dart/astar.dart';
import 'package:geoform_app/services/routing_dart/engine.dart';
import 'package:geoform_app/services/routing_dart/graph.dart';
import 'package:geoform_app/services/routing_dart/pbf_reader.dart';

/// Aturan GraphHopper 7 (mesin Android) yang harus sama di mesin iOS. Dibandingkan juga dengan
/// GraphHopper asli pada data Berau, Surabaya, dan Bogor saat aturan ini ditulis.
void main() {
  /// Satu ruas node 1 → 2 dengan [tags].
  RoadGraph road(Map<String, String> tags) => buildGraph(OsmData(
      const [OsmNode(1, 1.0, 100.0), OsmNode(2, 1.0, 100.001)], [OsmWay(10, const [1, 2], tags)]));
  bool allows(RoadGraph g, int node, int bit) => g.edgeAccess[g.csrOffset[node]] & bit != 0;

  group('akses', () {
    test('jalan pribadi, tertutup, dan jalan tanah grade5 tidak untuk mobil', () {
      for (final tags in [
        {'highway': 'service', 'access': 'private'},
        {'highway': 'residential', 'motor_vehicle': 'no'},
        {'highway': 'track', 'access': 'forestry'},
        {'highway': 'track', 'tracktype': 'grade5'},
        {'highway': 'footway'},
        {'highway': 'construction'},
      ]) {
        expect(allows(road(tags), 0, RoadGraph.carBit), isFalse, reason: '$tags');
      }
    });

    test('tag yang lebih khusus menang', () {
      expect(allows(road({'highway': 'service', 'access': 'no', 'motorcar': 'yes'}), 0,
          RoadGraph.carBit), isTrue);
    });

    test('satu arah berlaku untuk mobil, tidak untuk pejalan kaki', () {
      for (final (tags, forward, backward) in [
        ({'highway': 'primary', 'oneway': 'yes'}, true, false),
        ({'highway': 'primary', 'oneway': '-1'}, false, true),
        ({'highway': 'primary', 'junction': 'roundabout'}, true, false),
      ]) {
        final g = road(tags);
        expect(allows(g, 0, RoadGraph.carBit), forward, reason: '$tags');
        expect(allows(g, 1, RoadGraph.carBit), backward, reason: '$tags');
        expect(allows(g, 0, RoadGraph.footBit) && allows(g, 1, RoadGraph.footBit), isTrue);
      }
    });

    test('jalan tol tidak untuk pejalan kaki', () {
      expect(allows(road({'highway': 'motorway'}), 0, RoadGraph.footBit), isFalse);
    });
  });

  test('kecepatan mobil', () {
    for (final (tags, kmh) in [
      ({'highway': 'primary'}, 65.0),
      ({'highway': 'primary', 'surface': 'gravel'}, 30.0),
      ({'highway': 'primary', 'maxspeed': '40'}, 36.0),
      ({'highway': 'primary', 'maxspeed': '30 mph'}, 43.452),
      ({'highway': 'track'}, 15.0),
      ({'highway': 'track', 'tracktype': 'grade1'}, 20.0),
      ({'highway': 'service'}, 20.0),
    ]) {
      expect(road(tags).edgeSpeed[0], closeTo(kmh, 0.01), reason: '$tags');
    }
  });

  group('findRoute', () {
    test('mulai dan selesai di tengah ruas, bukan di ujungnya', () {
      final g = buildGraph(const OsmData(
        [OsmNode(1, 1.0, 100.0), OsmNode(2, 1.0, 100.01), OsmNode(3, 1.0, 100.02)],
        [OsmWay(10, [1, 2, 3], {'highway': 'residential'})],
      ));
      final r = findRoute(g, 1.0, 100.004, 1.0, 100.012, RouteProfile.car)!;
      expect(r.points.first.longitude, closeTo(100.004, 1e-9));
      expect(r.points.last.longitude, closeTo(100.012, 1e-9));
      expect(r.distance, closeTo(889, 3));
    });

    test('dua titik di ruas yang sama', () {
      final g = road({'highway': 'residential'});
      for (final (from, to) in [(100.0002, 100.0008), (100.0008, 100.0002)]) {
        final r = findRoute(g, 1.0, from, 1.0, to, RouteProfile.car)!;
        expect(r.points, hasLength(2));
        expect(r.distance, closeTo(66.7, 0.5));
        expect(r.instructions.last.sign, TurnSign.finish);
      }
    });

    test('di jalan satu arah tidak melawan arah', () {
      // Kotak satu arah 1→2→3→4→1: mundur sedikit berarti memutar.
      final g = buildGraph(const OsmData(
        [
          OsmNode(1, 1.0, 100.0), OsmNode(2, 1.0, 100.001), //
          OsmNode(3, 1.001, 100.001), OsmNode(4, 1.001, 100.0),
        ],
        [OsmWay(10, [1, 2, 3, 4, 1], {'highway': 'residential', 'oneway': 'yes'})],
      ));
      expect(findRoute(g, 1.0, 100.0008, 1.0, 100.0002, RouteProfile.car)!.distance,
          closeTo(378, 4));
      expect(findRoute(g, 1.0, 100.0008, 1.0, 100.0002, RouteProfile.foot)!.distance,
          closeTo(67, 1));
    });

    test('titik terdekat di jalan yang terpisah tetap dapat rute', () {
      final g = buildGraph(const OsmData(
        [
          OsmNode(1, 1.0, 100.0), OsmNode(2, 1.0, 100.01), //
          OsmNode(5, 1.0005, 100.0095), OsmNode(6, 1.0005, 100.0105),
        ],
        [
          OsmWay(10, [1, 2], {'highway': 'residential'}),
          OsmWay(11, [5, 6], {'highway': 'service'}), // halaman yang tidak tersambung
        ],
      ));
      final r = findRoute(g, 1.0, 100.001, 1.0005, 100.0099, RouteProfile.car)!;
      expect(r.points.last.latitude, closeTo(1.0, 1e-9));
      expect(r.distance, closeTo(990, 5));
    });

    test('jalan satu arah tanpa jalan keluar tidak menggagalkan rute', () {
      final g = buildGraph(const OsmData(
        [
          OsmNode(1, 1.0, 100.0), OsmNode(2, 1.0, 100.01), //
          OsmNode(5, 1.0005, 100.002), OsmNode(6, 1.0005, 100.004),
        ],
        [
          OsmWay(10, [1, 2], {'highway': 'residential'}),
          OsmWay(11, [1, 5, 6], {'highway': 'service', 'oneway': 'yes'}),
        ],
      ));
      expect(findRoute(g, 1.0005, 100.003, 1.0, 100.009, RouteProfile.car), isNotNull);
    });

    test('jaringan terlalu jauh → null', () {
      final g = buildGraph(const OsmData(
        [OsmNode(1, 1.0, 100.0), OsmNode(2, 1.0, 100.01), OsmNode(5, 1.5, 100.0), OsmNode(6, 1.5, 100.01)],
        [OsmWay(10, [1, 2], {'highway': 'residential'}), OsmWay(11, [5, 6], {'highway': 'residential'})],
      ));
      expect(findRoute(g, 1.0, 100.005, 1.5, 100.005, RouteProfile.car), isNull);
    });
  });

  group('instruksi', () {
    test('tikungan tanpa simpang bukan belokan', () {
      final g = buildGraph(const OsmData(
        [OsmNode(1, 1.0, 100.0), OsmNode(2, 1.0, 100.01), OsmNode(3, 1.01, 100.01)],
        [OsmWay(10, [1, 2, 3], {'highway': 'track'})],
      ));
      final r = findRoute(g, 1.0, 100.0, 1.01, 100.01, RouteProfile.car)!;
      expect(r.instructions.map((i) => i.sign), [TurnSign.continueOnStreet, TurnSign.finish]);
    });

    test('belok di simpang empat', () {
      final g = buildGraph(const OsmData(
        [
          OsmNode(1, 1.0, 100.0), OsmNode(2, 1.0, 100.01), OsmNode(3, 1.01, 100.01), //
          OsmNode(4, 1.0, 100.02), OsmNode(5, 0.99, 100.01),
        ],
        [
          OsmWay(10, [1, 2, 4], {'highway': 'track'}),
          OsmWay(11, [3, 2, 5], {'highway': 'track'}),
        ],
      ));
      final left = findRoute(g, 1.0, 100.0, 1.01, 100.01, RouteProfile.car)!;
      expect(left.instructions.map((i) => i.sign),
          [TurnSign.continueOnStreet, TurnSign.turnLeft, TurnSign.finish]);
      final straight = findRoute(g, 1.0, 100.0, 1.0, 100.02, RouteProfile.car)!;
      expect(straight.instructions.map((i) => i.sign),
          [TurnSign.continueOnStreet, TurnSign.finish]);
    });

    test('jumlah jarak instruksi = jarak rute', () {
      final g = road({'highway': 'residential', 'name': 'A'});
      final r = findRoute(g, 1.0, 100.0002, 1.0, 100.0009, RouteProfile.foot)!;
      expect(r.instructions.fold(0.0, (sum, i) => sum + i.distance), closeTo(r.distance, 0.01));
    });
  });

  group('DartRoutingEngine', () {
    const path = 'test/routing_dart/fixtures/tiny_roads.osm.pbf';

    test('dilepas saat memuat: tidak hidup kembali', () async {
      final engine = DartRoutingEngine();
      final loading = engine.initialize(path);
      engine.dispose();
      expect(await loading, isFalse);
      expect(engine.isInitialized, isFalse);
    });

    test('dilepas saat mencari rute: selesai, tidak menggantung', () async {
      final engine = DartRoutingEngine();
      await engine.initialize(path);
      final route =
          engine.calculateRoute(fromLat: 1.0, fromLon: 100.0, toLat: 1.0, toLon: 100.002);
      engine.dispose();
      expect(await route.timeout(const Duration(seconds: 5)), isNull);
      expect(await engine.initialize(path), isTrue);
      engine.dispose();
    });
  });
}
