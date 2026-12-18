import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/theme/raised_surface.dart';

void main() {
  ButtonStyle style() => raisedButtonStyle(ElevatedButton.styleFrom());

  test('tombol isian timbul, turun saat ditekan, rata saat nonaktif', () {
    final e = style().elevation!;
    final normal = e.resolve({})!, pressed = e.resolve({WidgetState.pressed})!;
    expect(normal, greaterThan(pressed));
    expect(pressed, greaterThan(0));
    expect(e.resolve({WidgetState.disabled}), 0);
  });

  testWidgets('warna tombol dari pemanggil tetap dipakai, tanpa garis tepi', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(elevatedButtonTheme: ElevatedButtonThemeData(style: style())),
      home: ElevatedButton(
        style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
        onPressed: () {},
        child: const Text('Stop'),
      ),
    ));
    final m = tester.widget<Material>(
        find.descendant(of: find.byType(ElevatedButton), matching: find.byType(Material)));
    expect(m.color, Colors.red);
    expect(m.elevation, 3);
    expect((m.shape! as OutlinedBorder).side, BorderSide.none);
  });

  testWidgets('bentuk timbul bertahan saat Material beranimasi', (tester) async {
    Widget app(double strength) => MaterialApp(
        home: Material(shape: RaisedBorder(14, strength: strength), child: const SizedBox()));
    await tester.pumpWidget(app(0.14));
    await tester.pumpWidget(app(0.22));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final clip = RaisedBorder(14, strength: 0.22);
    expect(ShapeBorder.lerp(RaisedBorder(14, strength: 0.14), clip, 1), clip);
    expect(ShapeBorder.lerp(const RoundedRectangleBorder(), clip, 0.5), clip);
  });
}
