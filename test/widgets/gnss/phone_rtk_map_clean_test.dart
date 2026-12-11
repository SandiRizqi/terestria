import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Permintaan user (2026-12-11): di peta pengambilan data hanya label status di
/// sebelah akurasi; saklar dan penjelasan Phone RTK ada di Location Provider.
void main() {
  String source(String path) => File(path).readAsStringSync();

  test('peta tanpa saklar dan banner Phone RTK', () {
    final map = source('lib/screens/data_collection/data_collection_screen.dart');
    expect(map, isNot(contains('PhoneRtkSwitch(')));
    expect(map, isNot(contains('PhoneRtkBanners(')));
    expect(map, contains('phoneRtkLabel('));
  });

  test('Location Provider punya keduanya', () {
    final s = source('lib/screens/location/location_provider_screen.dart');
    expect(s, contains('PhoneRtkSwitch('));
    expect(s, contains('PhoneRtkBanners('));
  });
}
