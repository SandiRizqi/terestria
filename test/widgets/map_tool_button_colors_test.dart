import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Review #1: MapToolButton selalu berlatar putih (tombol di atas peta), jadi warna ikonnya tidak
// boleh token yang berubah di mode gelap (textPrimary jadi hampir putih = ikon hilang).
final _themeFollowing =
    RegExp(r'iconColor:\s*AppTheme\.(textPrimary|textSecondary|primaryText|cardBackground|scaffoldBackground|inputBackground|borderColor|inkFill)\b');

void main() {
  test('map tool buttons never use dark-mode tokens for their icon', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      var at = src.indexOf('MapToolButton(');
      while (at >= 0) {
        final end = src.indexOf(');', at);
        final call = src.substring(at, end < 0 ? src.length : end);
        final m = _themeFollowing.firstMatch(call);
        if (m != null) offenders.add('${f.path.replaceAll('\\', '/')}: ${m[0]}');
        at = src.indexOf('MapToolButton(', at + 1);
      }
    }
    expect(offenders, isEmpty);
  });
}
