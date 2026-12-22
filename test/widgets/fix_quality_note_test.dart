import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/location_service_v2.dart';
import 'package:geoform_app/widgets/gnss/fix_quality_note.dart';

void main() {
  Future<void> show(WidgetTester t, LocationProvider p, FixQuality q) =>
      t.pumpWidget(MaterialApp(
          home: Scaffold(body: FixQualityNote(provider: p, required: q))));

  testWidgets('Phone RTK: Corrected dan Fix diperingatkan', (t) async {
    for (final q in [FixQuality.corrected, FixQuality.fix]) {
      await show(t, LocationProvider.rawGnss, q);
      expect(find.textContaining('Choose Any to keep'), findsOneWidget);
    }
    for (final q in [FixQuality.any, FixQuality.autonomous, FixQuality.float]) {
      await show(t, LocationProvider.rawGnss, q);
      expect(find.textContaining('Choose Any'), findsNothing);
    }
  });

  testWidgets('receiver Emlid tidak diperingatkan', (t) async {
    await show(t, LocationProvider.emlid, FixQuality.corrected);
    expect(find.textContaining('Choose Any'), findsNothing);
    expect(find.textContaining('Points will only be recorded'), findsOneWidget);
  });
}
