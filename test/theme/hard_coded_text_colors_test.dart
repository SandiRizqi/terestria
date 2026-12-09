import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Review #2/#3 (tasks/spec-locimap-port.md P3): teks dan ikon memakai token AppTheme, bukan abu atau
// tinta terang yang ditulis langsung. Di kartu gelap warna itu hampir tak terbaca.
// Dikecualikan: berkas tema, PDF/laporan/watermark (selalu terang) dan warna konstelasi GNSS.
final _hardCoded = RegExp(
    r'Color\(0xFF(1F2937|374151|4B5563|6B7280)\)|[:?] (const )?Colors\.grey(?![\[.\w])|Colors\.black(87|54)\b');

// Tinta tetap yang memang di atas permukaan terang (peta, panel rute putih) diberi tanda ini.
const _lightSurfaceMark = '// light surface';

// Teks/ikon berwarna latar kartu hampir selalu salah: aslinya putih di atas chip/tombol berwarna.
final _cardColouredText =
    RegExp(r'(TextStyle|Icon)\([^()]*?color: AppTheme\.cardBackground\b(?!\.)');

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
        if (_hardCoded.hasMatch(lines[i]) && !lines[i].contains(_lightSurfaceMark)) offenders.add('$path:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(offenders, isEmpty);
  });

  test('text and icons are never drawn in the card background colour', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') || _skipped(path)) continue;
      for (final m in _cardColouredText.allMatches(f.readAsStringSync())) {
        offenders.add('$path: ${m[0]!.replaceAll(RegExp(r'\s+'), ' ')}');
      }
    }
    expect(offenders, isEmpty);
  });
}
