import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/settings/app_settings.dart';

void main() {
  test('m² mulai 1 ha disertai hektare', () {
    final s = AppSettings();
    expect(s.formatArea(547549.4), '547,549 m² (54.75 ha)');
    expect(s.formatArea(10000), '10,000 m² (1.00 ha)');
    expect(s.formatArea(1234567890), '1,234,567,890 m² (123456.79 ha)');
  });

  test('luas kecil dan satuan pilihan user tetap', () {
    expect(AppSettings().formatArea(812.345), '812.35 m²');
    expect(AppSettings(areaUnit: AreaUnit.hectares).formatArea(547549), '54.75 ha');
  });
}
