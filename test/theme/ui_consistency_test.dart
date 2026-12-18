import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/theme/app_theme.dart';

/// Penjaga konsistensi tampilan antar halaman dan mode.

double _contrast(Color a, Color b) {
  final l1 = a.computeLuminance(), l2 = b.computeLuminance();
  return ((l1 > l2 ? l1 : l2) + 0.05) / ((l1 > l2 ? l2 : l1) + 0.05);
}

Iterable<(String, List<String>)> _libFiles() sync* {
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (f.path.endsWith('.dart')) {
      yield (f.path.replaceAll('\\', '/'), f.readAsLinesSync());
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ThemeData light, dark;
  setUpAll(() {
    // Font diunduh saat tema dibaca; di test tidak ada jaringan.
    runZonedGuarded(() {
      light = AppTheme.lightTheme;
      dark = AppTheme.darkTheme;
    }, (_, __) {});
  });
  tearDown(() => AppTheme.darkMode.value = false);

  test('judul, tombol, chip, dan snackbar memakai huruf yang sama dengan isi', () {
    for (final t in [light, dark]) {
      final styles = {
        'appBar': t.appBarTheme.titleTextStyle,
        'elevated': t.elevatedButtonTheme.style!.textStyle!.resolve({}),
        'filled': t.filledButtonTheme.style!.textStyle!.resolve({}),
        'chip': t.chipTheme.labelStyle,
        'snackBar': t.snackBarTheme.contentTextStyle,
      };
      for (final e in styles.entries) {
        expect(e.value?.fontFamily, startsWith('Inter'), reason: '${t.brightness} ${e.key}');
      }
    }
  });

  test('teks tombol utama putih dan terbaca di kedua mode', () {
    for (final t in [light, dark]) {
      expect(t.colorScheme.onPrimary, Colors.white, reason: '${t.brightness}');
      expect(_contrast(t.colorScheme.onPrimary, t.colorScheme.primary),
          greaterThanOrEqualTo(4.5));
    }
  });

  test('snackbar, tombol, dan kartu berbentuk sama di mode terang dan gelap', () {
    expect(light.snackBarTheme.behavior, dark.snackBarTheme.behavior);
    expect(light.filledButtonTheme.style!.shape!.resolve({}),
        dark.filledButtonTheme.style!.shape!.resolve({}));
  });

  test('teks status terbaca di atas kartu pada kedua mode', () {
    for (final isDark in [false, true]) {
      AppTheme.darkMode.value = isDark;
      for (final c in [
        AppTheme.primaryText, AppTheme.successText, AppTheme.warningText,
        AppTheme.errorText, AppTheme.infoText, AppTheme.textSecondary,
      ]) {
        expect(_contrast(c, AppTheme.cardBackground), greaterThanOrEqualTo(4.5),
            reason: 'gelap=$isDark $c');
      }
    }
  });

  test('readable: warna apa pun terbaca di atas kartu pada kedua mode', () {
    for (final isDark in [false, true]) {
      AppTheme.darkMode.value = isDark;
      for (final c in [Colors.teal, Colors.yellow, Colors.black, Colors.white,
          AppTheme.primaryGreen, AppTheme.errorColor, AppTheme.warningColor]) {
        expect(_contrast(AppTheme.readable(c), AppTheme.cardBackground),
            greaterThanOrEqualTo(4.5), reason: 'gelap=$isDark $c');
      }
    }
  });

  // Judul memakai templateAppBar; AppBar langsung hanya untuk layar di atas peta, foto, kamera,
  // dan mode pilih.
  test('halaman biasa memakai header bersama', () {
    const allowed = {
      'lib/theme/light_app_bar.dart',
      'lib/widgets/project/selection_app_bar.dart',
      'lib/screens/data_collection/data_collection_screen.dart',
      'lib/screens/notifications/notification_map_screen.dart',
      'lib/widgets/photo_field_widget.dart',
      'lib/widgets/dynamic_form.dart',
      'lib/screens/project/project_detail_screen.dart',
    };
    final direct = RegExp(r'\b(AppBar|lightAppBar)\(');
    final offenders = [
      for (final (path, lines) in _libFiles())
        if (!allowed.contains(path) && path != 'lib/widgets/common/template_parts.dart')
          for (var i = 0; i < lines.length; i++)
            if (direct.hasMatch(lines[i]) && !lines[i].trimLeft().startsWith('//'))
              '$path:${i + 1}',
    ];
    expect(offenders, isEmpty);
  });
}
