import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// tasks/spec-locimap-port.md P1 (K3): kompas bisa dibuka langsung dari menu utama, tanpa project.
void main() {
  test('the Compass tile opens the compass screen', () {
    final src = File('lib/screens/menu_screen.dart').readAsStringSync();
    expect(src.contains("title: 'Compass'"), isTrue);
    expect(RegExp(r"_open\(const CompassScreen\(\)\)").allMatches(src), hasLength(1));
  });
}
