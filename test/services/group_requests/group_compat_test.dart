// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/group_requests/group_compat.dart';

/// Tabel kasus disalin dari gis-backend `mobile/fixtures/group_compat_cases.json`. Hash yang sama
/// dicatat di `mobile/tests_group_compat.py`: ubah aturan = ubah kedua repo.
const _casesSha256 = '034cfb4216e9da4d6dd693cdb4793ccbd8cba7320f5559cc3179c23862632de7';

void main() {
  final text = File('test/fixtures/group_compat_cases.json')
      .readAsStringSync()
      .replaceAll('\r\n', '\n');
  final cases = (jsonDecode(text) as List).cast<Map<String, dynamic>>();

  test('tabel kasus sama dengan milik server', () {
    expect(sha256.convert(utf8.encode(text)).toString(), _casesSha256);
  });

  for (final c in cases) {
    test('${c['name']}', () {
      final result = checkGroupCompat(
        template: c['template'],
        groupGeometry: c['groupGeometry'],
        projectGeometry: c['projectGeometry'],
        formFields: c['formFields'],
      );
      expect([for (final i in result.errors) i.toJson()], c['errors']);
      expect([for (final i in result.warnings) i.toJson()], c['warnings']);
      expect(result.fits, (c['errors'] as List).isEmpty);
    });
  }

  test('mengenali perbaikan yang mengganti nama field', () {
    final result = checkGroupCompat(
      template: const [
        {'label': 'Blok', 'type': 'text'},
        {'label': 'Pokok', 'type': 'number'},
      ],
      groupGeometry: 'point',
      projectGeometry: 'point',
      formFields: const [
        {'label': 'blok', 'type': 'text'},
      ],
    );
    expect([for (final i in result.errors) i.isRename], [true, false]);
  });
}
