import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/utils/coordinate_formats.dart';

// spec kompas, tasks/spec-locimap-port.md P1 K2: contoh dari spec dan titik referensi UTM yang dikenal.

List<String> _values(double lat, double lon, CoordinateStyle s) =>
    [for (final l in formatCoordinate(lat, lon, s)) l.value];

void main() {
  const lat = -6.301483, lon = 106.731317;

  test('decimal', () {
    expect(_values(lat, lon, CoordinateStyle.decimal), ['-6.301483', '106.731317']);
  });

  test('degrees and minutes, as in the spec', () {
    expect(_values(lat, lon, CoordinateStyle.degreesMinutes), ['S 6° 18.089′', 'E 106° 43.879′']);
  });

  test('degrees, minutes and seconds, as in the spec', () {
    expect(_values(lat, lon, CoordinateStyle.degreesMinutesSeconds), ['S 6° 18′ 05.3″', 'E 106° 43′ 52.7″']);
  });

  test('north and west hemispheres', () {
    expect(_values(40.5, -74.25, CoordinateStyle.degreesMinutes), ['N 40° 30.000′', 'W 74° 15.000′']);
  });

  test('rounding carries into the next degree instead of showing 60', () {
    expect(_values(5.99999999, 0, CoordinateStyle.degreesMinutes).first, 'N 6° 0.000′');
    expect(_values(5.99999999, 0, CoordinateStyle.degreesMinutesSeconds).first, 'N 6° 00′ 00.0″');
  });

  test('UTM: the spec example', () {
    expect(_values(lat, lon, CoordinateStyle.utm), ['48M', '691525', '9303151']);
  });

  test('UTM: textbook reference points', () {
    // 0°, 0° → zona 31N, easting 166021.44, northing 0 (nilai referensi umum).
    final origin = toUtm(0, 0)!;
    expect((origin.zone, origin.band), (31, 'N'));
    expect(origin.easting, closeTo(166021.44, 0.05));
    expect(origin.northing, closeTo(0, 0.01));
    // Di meridian tengah zona, easting tepat 500000.
    final central = toUtm(-6.3, 105)!;
    expect(central.zone, 48);
    expect(central.easting, closeTo(500000, 1e-6));
    // Bujur 180 masuk zona 60.
    expect(toUtm(10, 180)!.zone, 60);
  });

  test('UTM outside 80°S–84°N is NA', () {
    expect(_values(85, 10, CoordinateStyle.utm), ['NA']);
  });

  test('formats cycle in order', () {
    var s = CoordinateStyle.decimal;
    final seen = <CoordinateStyle>[];
    for (var i = 0; i < 4; i++) {
      seen.add(s);
      s = nextStyle(s);
    }
    expect(seen, CoordinateStyle.values);
    expect(s, CoordinateStyle.decimal);
  });
}
