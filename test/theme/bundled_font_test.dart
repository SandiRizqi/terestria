import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// HP yang belum pernah online tetap memakai Inter: keempat ketebalan yang dipakai tema ikut di
/// dalam aplikasi (google_fonts mencari nama berkas ini sebelum mengunduh).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    test('font Inter-$weight ikut di aplikasi', () async {
      final data = await rootBundle.load('assets/google_fonts/Inter-$weight.ttf');
      expect(data.lengthInBytes, greaterThan(100000));
    });
  }
}
