import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/geo_data_row_reader.dart';

/// Kasus log 2026-11-16: record tracking 19.167 titik (±3,7 MB di kolom
/// `points`) tersimpan, tetapi setiap SELECT gagal di Android —
/// "Row too big to fit into CursorWindow" (±2 MB per baris). Pembaca baru
/// tidak pernah mengambil sel `points` besar sekaligus: dirakit dari potongan
/// `substr`.
///
/// Database tiruan: menjalankan dua bentuk SQL milik [GeoDataRowReader] di
/// atas baris di memori dan MELEMPAR seperti Android bila satu baris hasil
/// melebihi [_cursorLimit].
const _cursorLimit = 2000; // ganti ±2 MB; ambang pembaca diperkecil sebanding

class _FakeAndroidDb {
  _FakeAndroidDb(this.rows);
  final List<Map<String, Object?>> rows;
  final queries = <String>[];

  int _rowSize(Map<String, Object?> r) =>
      r.values.fold(0, (n, v) => n + (v?.toString().length ?? 0));

  List<Map<String, Object?>> _guard(List<Map<String, Object?>> out) {
    for (final r in out) {
      if (_rowSize(r) > _cursorLimit) {
        throw Exception('Row too big to fit into CursorWindow');
      }
    }
    return out;
  }

  Future<List<Map<String, Object?>>> rawQuery(String sql,
      [List<Object?>? args]) async {
    queries.add(sql);
    args ??= const [];
    if (sql == GeoDataRowReader.chunkSql) {
      final start = args[0] as int, len = args[1] as int, id = args[2];
      final r = rows.where((r) => r['id'] == id).toList();
      if (r.isEmpty) return const [];
      final p = r.first['points'] as String;
      final from = (start - 1).clamp(0, p.length);
      final to = (from + len).clamp(0, p.length);
      return _guard([{'part': p.substring(from, to)}]);
    }
    // SELECT kolom ringkas + CASE points: hanya where 'col = ?' (AND).
    final m = RegExp(r'^SELECT .* FROM geo_data(?: WHERE (.+?))?(?: ORDER BY (\w+) (ASC|DESC))?(?: LIMIT (\d+))?$')
        .firstMatch(sql);
    if (m == null || !sql.contains('CASE WHEN length(points) <= ?')) {
      throw UnsupportedError('SQL tidak dikenal: $sql');
    }
    final inlineMax = args.first as int;
    final whereArgs = args.skip(1).toList();
    var out = rows.where((r) {
      final where = m.group(1);
      if (where == null) return true;
      final cols = where.split(' AND ').map((c) => c.replaceAll(' = ?', '').trim()).toList();
      for (var i = 0; i < cols.length; i++) {
        if (r[cols[i]] != whereArgs[i]) return false;
      }
      return true;
    }).toList();
    if (m.group(2) != null) {
      out.sort((a, b) => (a[m.group(2)] as int).compareTo(b[m.group(2)] as int));
      if (m.group(3) == 'DESC') out = out.reversed.toList();
    }
    if (m.group(4) != null) out = out.take(int.parse(m.group(4)!)).toList();
    return _guard([
      for (final r in out)
        {
          for (final c in GeoDataRowReader.columns) c: r[c],
          'pointsLength': (r['points'] as String).length,
          'points': (r['points'] as String).length <= inlineMax ? r['points'] : null,
        }
    ]);
  }
}

String _points(int n) => jsonEncode([
      for (var i = 0; i < n; i++)
        {'latitude': -0.29 + i * 1e-5, 'longitude': 117.25, 'timestamp': '2026-11-16T06:18:${(i % 60).toString().padLeft(2, '0')}Z'},
    ]);

Map<String, Object?> _row(String id, String points,
        {String project = 'p1', int createdAt = 1, int isSynced = 0}) =>
    {
      'id': id,
      'projectId': project,
      'formData': '{"Nama":"akses"}',
      'points': points,
      'createdAt': createdAt,
      'updatedAt': createdAt,
      'isSynced': isSynced,
      'syncedAt': null,
      'collectedBy': 'budi',
      'serverUpdatedAt': null,
      'lastSyncError': null,
      'style': null,
    };

void main() {
  final big = _points(400); // ±32 rb karakter: 16× batas kursor tiruan
  final small = _points(3);

  GeoDataRowReader reader(_FakeAndroidDb db) => GeoDataRowReader(db.rawQuery,
      inlineMaxChars: 600, chunkChars: 700);

  test('kondisi lama: SELECT seluruh baris besar gagal seperti di HP user', () {
    final db = _FakeAndroidDb([_row('big', big)]);
    expect(() => db._guard([db.rows.first]), throwsException);
  });

  test('baris besar dirakit dari potongan; isi identik', () async {
    final db = _FakeAndroidDb([_row('big', big), _row('kecil', small, createdAt: 2)]);
    final rows = await reader(db).query(
        where: 'projectId = ?', whereArgs: ['p1'], orderBy: 'createdAt DESC');
    expect(rows.map((r) => r['id']), ['kecil', 'big']);
    expect(rows.last['points'], big);
    expect(rows.first['points'], small);
    expect(rows.first.containsKey('pointsLength'), isFalse);
    expect(jsonDecode(rows.last['formData'] as String), {'Nama': 'akses'});
    // 32 rb karakter / 700 per potongan → beberapa potongan, tidak sekaligus.
    expect(db.queries.where((q) => q == GeoDataRowReader.chunkSql).length,
        (big.length / 700).ceil());
  });

  test('record kecil dibaca langsung tanpa potongan', () async {
    final db = _FakeAndroidDb([_row('kecil', small)]);
    final rows = await reader(db).query(where: 'id = ?', whereArgs: ['kecil'], limit: 1);
    expect(rows.single['points'], small);
    expect(db.queries.where((q) => q == GeoDataRowReader.chunkSql), isEmpty);
  });

  test('filter unsynced + project tetap bekerja (jalur sync)', () async {
    final db = _FakeAndroidDb([
      _row('big', big),
      _row('lain', small, project: 'p2'),
      _row('sudah', small, isSynced: 1),
    ]);
    final rows = await reader(db).query(
        where: 'isSynced = ? AND projectId = ?', whereArgs: [0, 'p1']);
    expect(rows.map((r) => r['id']), ['big']);
    expect(rows.single['points'], big);
  });

  test('record hilang/berubah saat dirakit → points null (baris dilewati pemanggil)',
      () async {
    final db = _FakeAndroidDb([_row('big', big)]);
    final r = GeoDataRowReader((sql, [args]) async {
      final res = await db.rawQuery(sql, args);
      if (sql == GeoDataRowReader.chunkSql) db.rows.clear(); // dihapus di tengah baca
      return res;
    }, inlineMaxChars: 600, chunkChars: 700);
    final rows = await r.query();
    expect(rows.single['points'], isNull);
  });

  test('kolom yang dibaca = kolom geo_data selain points', () {
    expect(GeoDataRowReader.columns, [
      'id', 'projectId', 'formData', 'createdAt', 'updatedAt', 'isSynced',
      'syncedAt', 'collectedBy', 'serverUpdatedAt', 'lastSyncError', 'style',
    ]);
  });
}
