import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Teks untuk user tanpa emoji dan tanpa tanda pisah panjang. Log dan komentar bebas.
void main() {
  test('teks UI tanpa emoji dan em dash', () {
    final banned = RegExp('[\u2014\u26A0\u2705\u274C]|[\u{1F300}-\u{1FAFF}]', unicode: true);
    final text = RegExp(r"'[^']*'");
    final log = RegExp(r'\blog(Debug|Info|Warn|Error)\(|_addConsoleLog\(|\.writeln\(');
    final offenders = <String>[];
    for (final dir in ['lib/screens', 'lib/widgets', 'lib/mixins']) {
      for (final f in Directory(dir).listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final t = lines[i].trimLeft();
          if (t.startsWith('//') || t.startsWith('*')) continue;
          // Pesan log bisa mulai beberapa baris di atas teksnya.
          if (lines.sublist(i < 3 ? 0 : i - 3, i + 1).any(log.hasMatch)) continue;
          if (text.allMatches(t.split(' // ').first).any((m) => banned.hasMatch(m[0]!))) {
            offenders.add('${f.path}:${i + 1}');
          }
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
