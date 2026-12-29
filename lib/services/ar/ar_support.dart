import 'package:shared_preferences/shared_preferences.dart';

import 'ar_platform.dart';

/// Apakah tombol Camera view ditampilkan. Jawaban "mendukung" disimpan, karena pemeriksaan ARCore bisa
/// butuh jaringan sedangkan user sering offline. Jawaban lain diperiksa lagi setiap kali.
class ArSupport {
  const ArSupport._();

  static const prefsKey = 'camera_view_supported';

  static Future<bool> check() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(prefsKey) ?? false) return true;
    return _supports(await refresh());
  }

  /// Keadaan sekarang, termasuk apakah ARCore masih perlu dipasang.
  static Future<ArAvailability> refresh() async {
    final a = await ArPlatform.availability();
    if (_supports(a)) await (await SharedPreferences.getInstance()).setBool(prefsKey, true);
    return a;
  }

  static bool _supports(ArAvailability a) => a == ArAvailability.supported || a == ArAvailability.needsInstall;
}
