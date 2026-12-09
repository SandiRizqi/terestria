import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// tasks/spec-locimap-port.md P3 (D1): pilihan tema System / Light / Dark; "System" mengikuti
/// kecerahan HP.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final service = SettingsService();
  var phone = Brightness.light;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    phone = Brightness.light;
    service.platformBrightness = () => phone;
    await service.initialize();
  });

  test('bawaan: ikut sistem', () {
    expect(service.settings.themeMode, ThemeMode.system);
    expect(service.themeModeNotifier.value, ThemeMode.system);
    expect(service.isDark.value, isFalse);
  });

  test('System mengikuti HP, juga saat HP berganti tema', () {
    phone = Brightness.dark;
    service.onPlatformBrightnessChanged();
    expect(service.isDark.value, isTrue);
    phone = Brightness.light;
    service.onPlatformBrightnessChanged();
    expect(service.isDark.value, isFalse);
  });

  test('Light/Dark mengabaikan tema HP', () async {
    phone = Brightness.dark;
    await service.updateThemeMode(ThemeMode.light);
    service.onPlatformBrightnessChanged();
    expect(service.isDark.value, isFalse);
    expect(service.themeModeNotifier.value, ThemeMode.light);

    phone = Brightness.light;
    await service.updateThemeMode(ThemeMode.dark);
    service.onPlatformBrightnessChanged();
    expect(service.isDark.value, isTrue);
    expect(service.settings.darkMode, isTrue, reason: 'app versi lama tetap membaca darkMode');
  });

  test('data lama darkMode:true tetap gelap, darkMode:false tetap terang', () async {
    SharedPreferences.setMockInitialValues({'app_settings': '{"darkMode":true}'});
    await service.initialize();
    expect(service.settings.themeMode, ThemeMode.dark);
    expect(service.isDark.value, isTrue);

    phone = Brightness.dark;
    SharedPreferences.setMockInitialValues({'app_settings': '{"darkMode":false}'});
    await service.initialize();
    expect(service.settings.themeMode, ThemeMode.light);
    expect(service.isDark.value, isFalse);
  });
}
