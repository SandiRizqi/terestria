import 'package:sqflite/sqflite.dart';

import '../utils/app_logger.dart';

/// Fungsi query mentah (mis. `Database.rawQuery` sqflite).
typedef RawQuery = Future<List<Map<String, Object?>>> Function(String sql,
    [List<Object?>? arguments]);

/// Membaca baris sebuah tabel yang punya satu kolom TEXT besar tanpa melewati
/// batas `CursorWindow` Android (±2 MB per baris).
///
/// Bug asal (terestria, log user 2026-11-16): record tracking 19.167 titik
/// disimpan sebagai satu teks JSON ±3,7 MB di `geo_data.points`. Menulis
/// berhasil, tetapi setiap `SELECT *` gagal "Row too big to fit into
/// CursorWindow" sehingga semua record project itu tak tampil dan tak ter-sync.
///
/// Pembaca ini mengambil [column] langsung hanya bila ≤ [inlineMaxChars];
/// selebihnya merakitnya dari potongan `substr` sepanjang [chunkChars]
/// (≤ 256 rb karakter ≈ ≤ 1 MB UTF-8 per potongan). Kolom lain dibaca dari
/// `PRAGMA table_info`, jadi kolom yang ditambah migrasi ikut terbaca tanpa
/// mengubah kode ini. Tanpa migrasi: baris lama yang terlanjur besar terbaca lagi.
class LargeColumnReader {
  LargeColumnReader(
    this._rawQuery, {
    required this.table,
    required this.column,
    this.keyColumn = 'id',
    this.inlineMaxChars = 256 * 1024,
    this.chunkChars = 256 * 1024,
  }) : assert(chunkChars > 0);

  final RawQuery _rawQuery;
  final String table;
  final String column;
  final String keyColumn;
  final int inlineMaxChars;
  final int chunkChars;

  static const _lengthAlias = '__large_len';

  static String _q(String name) => '"${name.replaceAll('"', '""')}"';

  /// Kolom tabel selain [column], urut seperti di skema.
  Future<List<String>> otherColumns() async {
    final info = await _rawQuery('PRAGMA table_info(${_q(table)})');
    return [
      for (final c in info)
        if (c['name'] != column) c['name'] as String,
    ];
  }

  /// SELECT kolom lain + panjang [column] + [column] hanya bila kecil.
  /// Argumen pertama = ambang inline, lalu argumen [where].
  String selectSql(List<String> others,
      {String? where, String? orderBy, int? limit}) {
    final b = StringBuffer('SELECT ')
      ..write(others.map(_q).join(', '))
      ..write('${others.isEmpty ? '' : ', '}length(${_q(column)}) AS $_lengthAlias, ')
      ..write('CASE WHEN length(${_q(column)}) <= ? THEN ${_q(column)} END AS ${_q(column)} ')
      ..write('FROM ${_q(table)}');
    if (where != null) b.write(' WHERE $where');
    if (orderBy != null) b.write(' ORDER BY $orderBy');
    if (limit != null) b.write(' LIMIT $limit');
    return b.toString();
  }

  String get chunkSql => 'SELECT substr(${_q(column)}, ?, ?) AS part '
      'FROM ${_q(table)} WHERE ${_q(keyColumn)} = ?';

  /// Baris lengkap (termasuk [column]) seperti hasil `db.query(table, …)`.
  /// Bila kolom besar gagal dirakit (baris berubah/terhapus saat dibaca),
  /// nilainya null sehingga baris itu dilewati pemanggil, bukan seluruh daftar.
  Future<List<Map<String, dynamic>>> query({
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
    int? limit,
  }) async {
    final others = await otherColumns();
    final rows = await _rawQuery(
      selectSql(others, where: where, orderBy: orderBy, limit: limit),
      [inlineMaxChars, ...?whereArgs],
    );
    final out = <Map<String, dynamic>>[];
    for (final r in rows) {
      final row = Map<String, dynamic>.from(r);
      final length = (row.remove(_lengthAlias) as num?)?.toInt() ?? 0;
      if (row[column] == null && length > 0) {
        row[column] = await _readChunked(row[keyColumn], length);
      }
      out.add(row);
    }
    return out;
  }

  Future<String?> _readChunked(Object? key, int length) async {
    final buf = StringBuffer();
    for (var start = 1; start <= length; start += chunkChars) {
      final part = await _rawQuery(chunkSql, [start, chunkChars, key]);
      if (part.isEmpty) break;
      buf.write(part.first['part'] as String? ?? '');
    }
    final value = buf.toString();
    // SQLite length()/substr() menghitung karakter (code point); String.length
    // Dart menghitung UTF-16 (emoji = 2). Bandingkan dalam satuan SQLite.
    final chars = value.runes.length;
    if (chars != length) {
      logWarn(
          '$table $key: $column changed while being read in parts '
          '($chars/$length chars) — skipped',
          tag: 'DB');
      return null;
    }
    logInfo('$table $key: large $column ($length chars) read in parts',
        tag: 'DB');
    return value;
  }
}

/// [LargeColumnReader.query] di dalam satu transaction: PRAGMA, SELECT dan
/// semua potongan `substr` melihat isi baris yang sama. Tanpa itu, operasi
/// lain (pull, edit geometri) bisa menyela antar potongan; perubahan dengan
/// panjang sama lolos cek panjang dan menghasilkan JSON campuran. sqflite
/// menahan operasi lain sampai transaction selesai. Jangan dipanggil dari
/// dalam transaction lain (deadlock sqflite).
Future<List<Map<String, dynamic>>> readLargeColumnRows(
  Database db, {
  required String table,
  required String column,
  String keyColumn = 'id',
  String? where,
  List<Object?>? whereArgs,
  String? orderBy,
  int? limit,
  int inlineMaxChars = 256 * 1024,
  int chunkChars = 256 * 1024,
}) =>
    db.transaction((txn) => LargeColumnReader(
          txn.rawQuery,
          table: table,
          column: column,
          keyColumn: keyColumn,
          inlineMaxChars: inlineMaxChars,
          chunkChars: chunkChars,
        ).query(where: where, whereArgs: whereArgs, orderBy: orderBy, limit: limit));
