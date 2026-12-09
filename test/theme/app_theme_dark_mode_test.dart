import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/settings_service.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// tasks/spec-locimap-port.md P3 (D2): token AppTheme mengikuti mode gelap.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => AppTheme.darkMode.value = false);

  test('screen tokens switch palette with dark mode', () {
    AppTheme.darkMode.value = false;
    expect(AppTheme.textPrimary, LightPalette.textPrimary);
    expect(AppTheme.cardBackground, LightPalette.cardBackground);
    AppTheme.darkMode.value = true;
    expect(AppTheme.textPrimary, isNot(LightPalette.textPrimary));
    expect(AppTheme.cardBackground, isNot(LightPalette.cardBackground));
    expect(AppTheme.scaffoldBackground.computeLuminance(), lessThan(0.05));
    expect(AppTheme.textPrimary.computeLuminance(), greaterThan(0.7));
  });

  // lightTheme dibuat sekali (static) saat pertama dibaca, mungkin saat mode gelap aktif; jadi ia
  // hanya boleh memakai LightPalette, bukan token yang ikut mode. (Membaca lightTheme di test
  // memuat font Inter dari internet, maka diperiksa di sumbernya.)
  test('the light ThemeData only uses the const light palette', () {
    final src = File('lib/theme/app_theme.dart').readAsStringSync();
    final light = src.substring(src.indexOf('static ThemeData lightTheme'), src.indexOf('static ThemeData darkTheme'));
    for (final token in [
      'textPrimary', 'textSecondary', 'cardBackground', 'scaffoldBackground', 'inputBackground',
      'borderColor', 'primarySoft', 'warningSoft',
    ]) {
      expect(RegExp(r'(?<![.\w])' + token + r'\b').hasMatch(light), isFalse, reason: token);
      expect(light.contains('AppTheme.$token'), isFalse, reason: token);
    }
  });

  test('the theme setting drives AppTheme.darkMode', () async {
    SharedPreferences.setMockInitialValues({'app_settings': '{"themeMode":"dark"}'});
    final service = SettingsService();
    await service.initialize();
    expect(AppTheme.darkMode.value, isTrue);
    await service.updateThemeMode(ThemeMode.light);
    expect(AppTheme.darkMode.value, isFalse);
  });

  testWidgets('switching mode rebuilds every widget without losing state', (tester) async {
    final ctl = TextEditingController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          const _TokenBox(),
          TextField(controller: ctl),
        ]),
      ),
    ));
    await tester.enterText(find.byType(TextField), 'Patok 12');
    AppTheme.darkMode.value = true;
    rebuildAllElements();
    await tester.pump();
    final box = tester.widget<ColoredBox>(find.byKey(const Key('token-box')));
    expect(box.color, AppTheme.cardBackground);
    expect(box.color, isNot(LightPalette.cardBackground));
    expect(find.text('Patok 12'), findsOneWidget);
  });
}

class _TokenBox extends StatelessWidget {
  const _TokenBox();
  @override
  Widget build(BuildContext context) =>
      ColoredBox(key: const Key('token-box'), color: AppTheme.cardBackground, child: const SizedBox(height: 10));
}
