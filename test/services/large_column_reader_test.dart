import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/large_column_reader.dart';
import 'package:sqflite/sqflite.dart';

/// Bug terestria (log 2026-11-16): record tracking 19.167 titik (±3,7 MB di
/// `geo_data.points`) tersimpan, tetapi setiap SELECT gagal di Android —
/// "Row too big to fit into CursorWindow" (±2 MB per baris). Pembaca baru
/// tak pernah mengambil sel besar sekaligus.
///
/// Database tiruan: menjalankan bentuk SQL milik [LargeColumnReader] di atas
/// baris di memori dan MELEMPAR seperti Android bila satu baris hasil melebihi
/// [_cursorLimit].
const _cursorLimit = 2000; // ganti ±2 MB; ambang pembaca diperkecil sebanding

class _FakeAndroidDb {
  _FakeAndroidDb(this.table, this.columns, this.rows);
  final String table;
  final List<String> columns;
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

  /// `SELECT *` lama: gagal bila ada baris besar.
  List<Map<String, Object?>> selectAll() => _guard(rows);

  Future<List<Map<String, Object?>>> rawQuery(String sql,
      [List<Object?>? args]) async {
    queries.add(sql);
    args ??= const [];
    if (sql == 'PRAGMA table_info("$table")') {
      return [for (final c in columns) {'name': c}];
    }
    final chunk = RegExp(r'^SELECT substr\("(\w+)", \?, \?\) AS part FROM "(\w+)" WHERE "(\w+)" = \?$')
        .firstMatch(sql);
    if (chunk != null) {
      final col = chunk.group(1)!, key = chunk.group(3)!;
      final start = args[0] as int, len = args[1] as int;
      final r = rows.where((r) => r[key] == args![2]).toList();
      if (r.isEmpty) return const [];
      // SQLite substr/length menghitung karakter (code point), bukan UTF-16.
      final v = (r.first[col] as String).runes.toList();
      final from = (start - 1).clamp(0, v.length);
      final to = (from + len).clamp(0, v.length);
      return _guard([{'part': String.fromCharCodes(v.sublist(from, to))}]);
    }
    final m = RegExp(r'^SELECT (.+), length\("(\w+)"\) AS __large_len, CASE WHEN length\("\w+"\) <= \? THEN "\w+" END AS "\w+" FROM "(\w+)"(?: WHERE (.+?))?(?: ORDER BY (\w+) (ASC|DESC))?(?: LIMIT (\d+))?$')
        .firstMatch(sql);
    if (m == null) throw UnsupportedError('SQL tidak dikenal: $sql');
    final selected = m.group(1)!.split(', ').map((c) => c.replaceAll('"', '')).toList();
    final big = m.group(2)!;
    final inlineMax = args.first as int;
    final whereArgs = args.skip(1).toList();
    var out = rows.where((r) {
      final where = m.group(4);
      if (where == null) return true;
      final cols = where.split(' AND ').map((c) => c.replaceAll(' = ?', '').trim()).toList();
      for (var i = 0; i < cols.length; i++) {
        if (r[cols[i]] != whereArgs[i]) return false;
      }
      return true;
    }).toList();
    if (m.group(5) != null) {
      out.sort((a, b) => (a[m.group(5)] as int).compareTo(b[m.group(5)] as int));
      if (m.group(6) == 'DESC') out = out.reversed.toList();
    }
    if (m.group(7) != null) out = out.take(int.parse(m.group(7)!)).toList();
    return _guard([
      for (final r in out)
        {
          for (final c in selected) c: r[c],
          '__large_len': (r[big] as String).runes.length,
          big: (r[big] as String).runes.length <= inlineMax ? r[big] : null,
        }
    ]);
  }
}

String _points(int n) => jsonEncode([
      for (var i = 0; i < n; i++)
        {'latitude': -0.29 + i * 1e-5, 'longitude': 117.25, 'timestamp': '2026-11-16T06:18:${(i % 60).toString().padLeft(2, '0')}Z'},
    ]);

const _geoColumns = [
  'id', 'projectId', 'formData', 'points', 'createdAt', 'isSynced',
  'verificationStatus', // kolom migrasi: ikut terbaca tanpa daftar manual
];

Map<String, Object?> _row(String id, String points,
        {String project = 'p1', int createdAt = 1, int isSynced = 0}) =>
    {
      'id': id,
      'projectId': project,
      'formData': '{"Nama":"akses"}',
      'points': points,
      'createdAt': createdAt,
      'isSynced': isSynced,
      'verificationStatus': 'pending',
    };

void main() {
  final big = _points(400); // ±32 rb karakter: 16× batas kursor tiruan
  final small = _points(3);

  LargeColumnReader geo(_FakeAndroidDb db) => LargeColumnReader(db.rawQuery,
      table: 'geo_data', column: 'points', inlineMaxChars: 600, chunkChars: 700);

  test('kondisi lama: SELECT * dengan baris besar gagal seperti di HP', () {
    final db = _FakeAndroidDb('geo_data', _geoColumns, [_row('big', big)]);
    expect(db.selectAll, throwsException);
  });

  test('baris besar dirakit dari potongan; isi & semua kolom identik', () async {
    final db = _FakeAndroidDb('geo_data', _geoColumns,
        [_row('big', big), _row('kecil', small, createdAt: 2)]);
    final rows = await geo(db).query(
        where: 'projectId = ?', whereArgs: ['p1'], orderBy: 'createdAt DESC');

    expect(rows.map((r) => r['id']), ['kecil', 'big']);
    expect(rows.last['points'], big);
    expect(rows.first['points'], small);
    expect(rows.last['verificationStatus'], 'pending');
    expect(rows.last.keys.toSet(), _geoColumns.toSet());
    expect(db.queries.where((q) => q.startsWith('SELECT substr')).length,
        (big.length / 700).ceil());
  });

  test('baris kecil dibaca langsung tanpa potongan', () async {
    final db = _FakeAndroidDb('geo_data', _geoColumns, [_row('kecil', small)]);
    final rows =
        await geo(db).query(where: 'id = ?', whereArgs: ['kecil'], limit: 1);
    expect(rows.single['points'], small);
    expect(db.queries.where((q) => q.startsWith('SELECT substr')), isEmpty);
  });

  test('filter unsynced + project tetap bekerja (jalur sync)', () async {
    final db = _FakeAndroidDb('geo_data', _geoColumns, [
      _row('big', big),
      _row('lain', small, project: 'p2'),
      _row('sudah', small, isSynced: 1),
    ]);
    final rows = await geo(db)
        .query(where: 'isSynced = ? AND projectId = ?', whereArgs: [0, 'p1']);
    expect(rows.map((r) => r['id']), ['big']);
    expect(rows.single['points'], big);
  });

  test('baris berubah/terhapus saat dirakit → kolom null (baris dilewati)',
      () async {
    final db = _FakeAndroidDb('geo_data', _geoColumns, [_row('big', big)]);
    final r = LargeColumnReader((sql, [args]) async {
      final res = await db.rawQuery(sql, args);
      if (sql.startsWith('SELECT substr')) db.rows.clear();
      return res;
    }, table: 'geo_data', column: 'points', inlineMaxChars: 600, chunkChars: 700);
    expect((await r.query()).single['points'], isNull);
  });

  test('konflik sync dengan salinan record besar ikut terbaca (kunci geoDataId)',
      () async {
    final serverJson = jsonEncode({'id': 'big', 'points': jsonDecode(big)});
    final db = _FakeAndroidDb('sync_conflicts',
        ['geoDataId', 'projectId', 'serverJson', 'detectedAt'], [
      {'geoDataId': 'big', 'projectId': 'p1', 'serverJson': serverJson, 'detectedAt': 5},
    ]);
    final rows = await LargeColumnReader(db.rawQuery,
            table: 'sync_conflicts',
            column: 'serverJson',
            keyColumn: 'geoDataId',
            inlineMaxChars: 600,
            chunkChars: 700)
        .query(orderBy: 'detectedAt DESC');
    expect(rows.single['serverJson'], serverJson);
    expect(rows.single['detectedAt'], 5);
  });

  test('konflik besar berisi emoji tetap terbaca (SQLite menghitung code point, '
      'Dart UTF-16)', () async {
    final serverJson = jsonEncode({
      'id': 'big',
      'form_data': {'Catatan': 'jalan longsor 🚧🌧️ — cek lagi'},
      'points': jsonDecode(big),
    });
    expect(serverJson.length, greaterThan(serverJson.runes.length));
    final db = _FakeAndroidDb('sync_conflicts',
        ['geoDataId', 'projectId', 'serverJson', 'detectedAt'], [
      {'geoDataId': 'big', 'projectId': 'p1', 'serverJson': serverJson, 'detectedAt': 5},
    ]);
    final rows = await LargeColumnReader(db.rawQuery,
            table: 'sync_conflicts',
            column: 'serverJson',
            keyColumn: 'geoDataId',
            inlineMaxChars: 600,
            chunkChars: 700)
        .query();
    expect(rows.single['serverJson'], serverJson);
  });

  // Antar potongan `substr`, operasi DB lain (pull, edit geometri) bisa
  // menyela. Perubahan dengan panjang sama tidak tertangkap cek panjang →
  // JSON campuran. Seluruh pembacaan harus di satu transaction: sqflite
  // menahan operasi lain sampai transaction selesai.
  test('readLargeColumnRows: PRAGMA, SELECT & semua potongan di satu transaction',
      () async {
    final rows = _FakeAndroidDb('geo_data', _geoColumns, [_row('big', big)]);
    final db = _TxnDb(rows);
    final out = await readLargeColumnRows(db,
        table: 'geo_data',
        column: 'points',
        where: 'projectId = ?',
        whereArgs: ['p1'],
        inlineMaxChars: 600,
        chunkChars: 700);

    expect(out.single['points'], big);
    expect(db.transactions, 1);
    expect(db.queriesInTxn, rows.queries.length);
    expect(rows.queries.where((q) => q.startsWith('SELECT substr')), isNotEmpty);
  });
}

/// Database tiruan: query hanya boleh lewat objek transaction.
class _TxnDb implements Database {
  _TxnDb(this.rows);
  final _FakeAndroidDb rows;
  int transactions = 0, queriesInTxn = 0;

  @override
  Future<T> transaction<T>(Future<T> Function(Transaction txn) action,
      {bool? exclusive}) async {
    transactions++;
    return action(_Txn(this));
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(String sql,
          [List<Object?>? arguments]) =>
      throw StateError('query di luar transaction: $sql');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Txn implements Transaction {
  _Txn(this.db);
  final _TxnDb db;

  @override
  Future<List<Map<String, Object?>>> rawQuery(String sql,
      [List<Object?>? arguments]) {
    db.queriesInTxn++;
    return db.rows.rawQuery(sql, arguments);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
