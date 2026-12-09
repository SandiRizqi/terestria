import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/services/map/viewport_records.dart';
import 'package:latlong2/latlong.dart';

import '../../support/geo_fixtures.dart';

// tasks/spec-locimap-port.md P4 (G4): peta memuat record penuh hanya di sekitar area layar.

GeoData _at(String id, double lat, double lng, {int points = 1}) {
  final full = testRecord(id).copyWith(points: [
    for (var i = 0; i < points; i++) testPoint(i, lat: lat, lng: lng),
  ]);
  return full.withoutPoints(full.geometryStats);
}

LatLngBounds _box(double south, double west, double north, double east) =>
    LatLngBounds(LatLng(south, west), LatLng(north, east));

void main() {
  final index = [
    _at('bogor', -6.6, 106.8),
    _at('jakarta', -6.2, 106.85),
    _at('bandung', -6.9, 107.6),
    // Garis panjang yang melintasi layar walau ujung-ujungnya di luar.
    _at('long', -7.5, 106.0, points: 30000),
    testRecord('empty').copyWith(points: const []).withoutPoints(testRecord('empty').copyWith(points: const []).geometryStats),
  ];

  late List<List<String>> requests;
  late ViewportRecords viewport;

  setUp(() {
    requests = [];
    viewport = ViewportRecords(loadFull: (ids) async {
      requests.add(ids);
      return [for (final id in ids) testRecord(id, points: 2)];
    })
      ..setIndex(index);
  });

  test('only records whose box meets the screen plus a margin are loaded in full', () async {
    expect(await viewport.show(_box(-6.65, 106.75, -6.55, 106.85)), isTrue);

    expect(requests.single.toSet(), {'bogor', 'long'});
    expect(viewport.records.map((g) => g.id).toSet(), {'bogor', 'long'});
    expect(viewport.records.every((g) => !g.pointsOmitted), isTrue);
  });

  test('moving within the loaded area loads nothing more', () async {
    await viewport.show(_box(-6.65, 106.75, -6.55, 106.85));
    // Margin 50%: area termuat meluas 0,05° ke tiap sisi.
    expect(await viewport.show(_box(-6.67, 106.73, -6.57, 106.83)), isFalse);
    expect(requests, hasLength(1));
  });

  test('moving away loads only the new records and drops the far ones', () async {
    await viewport.show(_box(-6.65, 106.75, -6.55, 106.85));
    expect(await viewport.show(_box(-6.25, 106.8, -6.15, 106.9)), isTrue);

    expect(requests.last, ['jakarta']);
    expect(viewport.records.map((g) => g.id).toSet(), {'jakarta', 'long'});
  });

  test('zoomed out to the whole area, everything with points is loaded', () async {
    await viewport.show(_box(-8, 105, -6, 108));
    expect(viewport.records.map((g) => g.id).toSet(), {'bogor', 'jakarta', 'bandung', 'long'});
  });

  test('a new index reloads the records on screen, even inside the loaded area', () async {
    await viewport.show(_box(-6.65, 106.75, -6.55, 106.85));
    viewport.setIndex(index);

    expect(await viewport.show(_box(-6.65, 106.75, -6.55, 106.85)), isTrue);
    expect(requests.last.toSet(), {'bogor', 'long'});
  });

  test('an older request finishing late does not overwrite a newer one', () async {
    final slow = ViewportRecords(loadFull: (ids) async {
      if (ids.contains('bogor')) await Future<void>.delayed(const Duration(milliseconds: 20));
      return [for (final id in ids) testRecord(id, points: 2)];
    })
      ..setIndex(index);

    final first = slow.show(_box(-6.65, 106.75, -6.55, 106.85));
    final second = slow.show(_box(-6.95, 107.55, -6.85, 107.65));

    expect(await second, isTrue);
    expect(await first, isFalse);
    expect(slow.records.map((g) => g.id).toSet(), {'bandung', 'long'});
  });
}
