import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Auto-sync bawaan mati sebelum 16 Nov 2026; setelan yang tersimpan saat itu
/// tetap mati. Dinyalakan sekali per instalasi, sesudahnya pilihan user dihormati.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const flag = 'auto_sync_default_on_v1';

  Future<bool> load(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    await SettingsService().initialize();
    return SettingsService().settings.autoSyncWhenOnline;
  }

  String saved({required bool autoSync}) =>
      jsonEncode({'autoSyncWhenOnline': autoSync});

  test('setelan lama mati: dinyalakan sekali dan disimpan', () async {
    expect(await load({'app_settings': saved(autoSync: false)}), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(flag), isTrue);
    expect(jsonDecode(prefs.getString('app_settings')!)['autoSyncWhenOnline'], isTrue);
  });

  test('sudah pernah dinyalakan: pilihan mati dari user dihormati', () async {
    expect(await load({'app_settings': saved(autoSync: false), flag: true}), isFalse);
  });

  test('instalasi baru: nyala, penanda terpasang', () async {
    expect(await load({}), isTrue);
    expect((await SharedPreferences.getInstance()).getBool(flag), isTrue);
  });

  test('setelan tanpa key autoSync (versi sangat lama): nyala', () async {
    expect(await load({'app_settings': jsonEncode({'photoWatermark': true})}), isTrue);
  });
}
