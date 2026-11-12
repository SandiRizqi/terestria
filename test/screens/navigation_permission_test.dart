import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Navigasi hanya memakai GPS saat layar terbuka. Meminta izin "Always" membuat Android
/// membuka halaman izin di luar app (temuan video 8).
void main() {
  test('navigasi tidak meminta izin lokasi latar belakang', () {
    final src = File('lib/screens/navigation/navigation_screen.dart').readAsStringSync();
    expect(src.contains('checkAndRequestPermission(requestBackground: false)'), isTrue);
  });
}
