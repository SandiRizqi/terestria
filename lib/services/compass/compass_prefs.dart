import 'package:shared_preferences/shared_preferences.dart';

import '../../utils/coordinate_formats.dart';
import 'compass_state.dart';

/// Pilihan kompas yang diingat antar sesi (spec kompas, tasks/spec-locimap-port.md P1 K2, K3).
class CompassPrefs {
  static const _styleKey = 'compass_coordinate_style';
  static const _northKey = 'compass_north_reference';

  /// Gagal membaca atau menulis pilihan tidak boleh mengganggu kompas: nilai bawaan dipakai.
  static Future<String?> _read(String key) async {
    try {
      return (await SharedPreferences.getInstance()).getString(key);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _write(String key, String value) async {
    try {
      await (await SharedPreferences.getInstance()).setString(key, value);
    } catch (_) {}
  }

  static Future<CoordinateStyle> style() async {
    final name = await _read(_styleKey);
    return CoordinateStyle.values.where((s) => s.name == name).firstOrNull ?? CoordinateStyle.decimal;
  }

  static Future<void> setStyle(CoordinateStyle s) => _write(_styleKey, s.name);

  static Future<NorthReference> north() async {
    final name = await _read(_northKey);
    return NorthReference.values.where((n) => n.name == name).firstOrNull ?? NorthReference.trueNorth;
  }

  static Future<void> setNorth(NorthReference n) => _write(_northKey, n.name);

  /// Field form terakhir untuk azimuth, per project (spec K5).
  static Future<String?> azimuthField(String projectId) => _read('compass_field_$projectId');
  static Future<void> setAzimuthField(String projectId, String label) => _write('compass_field_$projectId', label);

  /// Offset nol clinometer per perangkat (casing miring, spec K6).
  static Future<double> tiltZero() async => double.tryParse(await _read('compass_tilt_zero') ?? '') ?? 0;
  static Future<void> setTiltZero(double v) => _write('compass_tilt_zero', v.toString());
}
