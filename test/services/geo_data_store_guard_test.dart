import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// tasks/spec-locimap-port.md P4 (G1): tabel record hanya disentuh lewat GeoDataStore, supaya
// koordinat dan atribut selalu ditulis dan dihapus bersama. Skema dan migrasi (CREATE, ALTER,
// PRAGMA) tidak dihitung.

final _sqlUse = RegExp(r'''['"]geo_data(_geometry)?['"]|\b(FROM|INTO|UPDATE|JOIN)\s+geo_data\b''');

const _allowed = {
  'lib/services/geo_data_store.dart',
  // Kunci SharedPreferences migrasi data lama, bukan nama tabel.
  'lib/services/migration_service.dart',
};

void main() {
  test('only GeoDataStore touches the record table', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') || _allowed.contains(path)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (_sqlUse.hasMatch(lines[i])) offenders.add('$path:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(offenders, isEmpty);
  });
}
