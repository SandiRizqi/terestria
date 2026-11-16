import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/settings/app_settings.dart';

void main() {
  group('AppSettings.photoWatermark', () {
    test('default aktif (true)', () {
      expect(AppSettings.defaults().photoWatermark, isTrue);
      expect(AppSettings().photoWatermark, isTrue);
    });

    test('copyWith mengubah photoWatermark', () {
      final on = AppSettings().copyWith(photoWatermark: false)
          .copyWith(photoWatermark: true);
      expect(on.photoWatermark, isTrue);
      // field lain tidak berubah
      expect(on.darkMode, isFalse);
      final off = on.copyWith(photoWatermark: false);
      expect(off.photoWatermark, isFalse);
    });

    test('toJson/fromJson round-trip mempertahankan nilai', () {
      final on = AppSettings().copyWith(photoWatermark: true);
      expect(AppSettings.fromJson(on.toJson()).photoWatermark, isTrue);
      // Pilihan "mati" yang disimpan user tetap dihormati.
      final off = AppSettings().copyWith(photoWatermark: false);
      expect(AppSettings.fromJson(off.toJson()).photoWatermark, isFalse);
    });

    test('fromJson tanpa key (settings lama) → aktif', () {
      // Simulasi JSON tersimpan sebelum opsi ini ada.
      final legacy = AppSettings.defaults().toJson()..remove('photoWatermark');
      expect(AppSettings.fromJson(legacy).photoWatermark, isTrue);
    });
  });
}
