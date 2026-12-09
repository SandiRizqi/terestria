import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Review #2/#3 (tasks/spec-locimap-port.md P3): teks dan ikon memakai token AppTheme, bukan abu atau
// tinta terang yang ditulis langsung. Di kartu gelap warna itu hampir tak terbaca.
// Dikecualikan: berkas tema, PDF/laporan/watermark (selalu terang) dan warna konstelasi GNSS.
final _hardCoded = RegExp(
    r'Color\(0xFF(1F2937|374151|4B5563|6B7280)\)|[:?] (const )?Colors\.grey(?![\[.\w])');

bool _skipped(String path) =>
    path.startsWith('lib/theme/') ||
    path.endsWith('gnss_style.dart') ||
    RegExp('pdf|report|watermark').hasMatch(path);

void main() {
  test('text and icons use theme tokens, not hard-coded greys', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') || _skipped(path)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (_hardCoded.hasMatch(lines[i])) offenders.add('$path:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(offenders, isEmpty);
  });
}
