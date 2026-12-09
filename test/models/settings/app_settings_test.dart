import 'package:flutter/material.dart' show ThemeMode;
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

  // tasks/spec-locimap-port.md P3 (D1): pilihan tema System / Light / Dark.
  group('AppSettings.themeMode', () {
    test('default mengikuti sistem', () {
      expect(AppSettings.defaults().themeMode, ThemeMode.system);
    });

    test('copyWith(themeMode) menyelaraskan darkMode lama', () {
      expect(AppSettings().copyWith(themeMode: ThemeMode.dark).darkMode, isTrue);
      expect(AppSettings().copyWith(themeMode: ThemeMode.light).darkMode, isFalse);
      expect(AppSettings().copyWith(themeMode: ThemeMode.system).darkMode, isFalse);
    });

    test('toJson/fromJson round-trip untuk ketiga pilihan', () {
      for (final mode in ThemeMode.values) {
        final restored = AppSettings.fromJson(AppSettings().copyWith(themeMode: mode).toJson());
        expect(restored.themeMode, mode);
      }
    });

    test('data lama: saklar darkMode dipertahankan (true → Dark, false → Light)', () {
      final legacyDark = AppSettings.defaults().toJson()
        ..remove('themeMode')
        ..['darkMode'] = true;
      expect(AppSettings.fromJson(legacyDark).themeMode, ThemeMode.dark);
      final legacyOff = AppSettings.defaults().toJson()
        ..remove('themeMode')
        ..['darkMode'] = false;
      expect(AppSettings.fromJson(legacyOff).themeMode, ThemeMode.light);
    });

    test('JSON tanpa keduanya → ikut sistem; nilai tak dikenal → aturan data lama', () {
      final none = AppSettings.defaults().toJson()
        ..remove('themeMode')
        ..remove('darkMode');
      expect(AppSettings.fromJson(none).themeMode, ThemeMode.system);
      final bad = AppSettings.defaults().toJson()
        ..['themeMode'] = 'rainbow'
        ..['darkMode'] = true;
      expect(AppSettings.fromJson(bad).themeMode, ThemeMode.dark);
    });
  });
}
