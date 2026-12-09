import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  // Teks hijau dan isian "tinta" harus tetap terbaca di atas kartu gelap (WCAG AA ≥ 4.5).
  // Status bar di atas latar halaman: ikon terang di mode gelap, gelap di mode terang.
  test('status bar icons contrast with the page background', () {
    AppTheme.darkMode.value = false;
    expect(AppTheme.statusBarStyle, SystemUiOverlayStyle.dark);
    AppTheme.darkMode.value = true;
    expect(AppTheme.statusBarStyle, SystemUiOverlayStyle.light);
    AppTheme.darkMode.value = false;
  });

  test('green text and ink fills stay readable in dark mode', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    AppTheme.darkMode.value = false;
    expect(AppTheme.primaryText, AppTheme.primaryGreen);
    expect(AppTheme.inkFill, LightPalette.textPrimary);
    AppTheme.darkMode.value = true;
    expect(contrast(AppTheme.primaryText, AppTheme.cardBackground), greaterThanOrEqualTo(4.5));
    expect(contrast(Colors.white, AppTheme.inkFill), greaterThanOrEqualTo(4.5));
    expect(AppTheme.inkFill, isNot(AppTheme.cardBackground));
  });

  test('Theme.primaryColor stays green in dark mode, not the card colour', () {
    // Material memakai colorScheme.surface sebagai primaryColor tema gelap bila
    // tidak diisi: ikon & teks `Theme.of(context).primaryColor` hilang di kartu.
    // Lewat kode sumber: membangun ThemeData memuat font Inter dari jaringan.
    final src = File('lib/theme/app_theme.dart').readAsStringSync();
    final dark = src.substring(src.indexOf('static ThemeData darkTheme'));
    final darkData = dark.substring(0, dark.indexOf('\n  );'));
    expect(RegExp(r'^    primaryColor: primaryGreen,', multiLine: true).hasMatch(darkData), isTrue);
  });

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
