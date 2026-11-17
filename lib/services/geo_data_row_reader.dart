import '../utils/app_logger.dart';

/// Fungsi query mentah (mis. `Database.rawQuery` sqflite).
typedef RawQuery = Future<List<Map<String, Object?>>> Function(String sql,
    [List<Object?>? arguments]);

/// Membaca baris `geo_data` tanpa melewati batas `CursorWindow` Android
/// (±2 MB per baris).
///
/// Semua titik record disimpan sebagai satu teks JSON di kolom `points`;
/// tracking panjang (mis. 19.167 titik ≈ 3,7 MB, log user 2026-11-16) bisa
/// DISIMPAN tetapi tidak bisa DIBACA sekaligus di Android — setiap SELECT
/// gagal "Row too big to fit into CursorWindow". Pembaca ini mengambil `points`
/// langsung hanya bila ≤ [inlineMaxChars]; selain itu merakitnya dari potongan
/// `substr` sepanjang [chunkChars]. Tanpa migrasi: record lama yang terlanjur
/// besar ikut terbaca lagi.
class GeoDataRowReader {
  GeoDataRowReader(
    this._rawQuery, {
    this.inlineMaxChars = 256 * 1024,
    this.chunkChars = 256 * 1024,
  }) : assert(chunkChars > 0);

  final RawQuery _rawQuery;
  final int inlineMaxChars;
  final int chunkChars;

  /// Kolom `geo_data` selain `points` (urutan = [DatabaseService.geoDataToRow]).
  static const List<String> columns = [
    'id', 'projectId', 'formData', 'createdAt', 'updatedAt', 'isSynced',
    'syncedAt', 'collectedBy', 'serverUpdatedAt', 'lastSyncError', 'style',
  ];

  /// Satu potongan `points` (1-based, panjang dalam karakter).
  static const String chunkSql =
      'SELECT substr(points, ?, ?) AS part FROM geo_data WHERE id = ?';

  /// SELECT kolom ringkas + panjang `points` + `points` hanya bila kecil.
  /// Argumen pertama = ambang inline, lalu argumen [where].
  static String selectSql({String? where, String? orderBy, int? limit}) {
    final b = StringBuffer('SELECT ${columns.join(', ')}, '
        'length(points) AS pointsLength, '
        'CASE WHEN length(points) <= ? THEN points END AS points '
        'FROM geo_data');
    if (where != null) b.write(' WHERE $where');
    if (orderBy != null) b.write(' ORDER BY $orderBy');
    if (limit != null) b.write(' LIMIT $limit');
    return b.toString();
  }

  /// Baris lengkap (termasuk `points`) siap untuk `geoDataFromRow`. Bila
  /// `points` besar gagal dirakit (record berubah/terhapus saat dibaca),
  /// `points` = null sehingga baris itu dilewati pemanggil, bukan seluruh daftar.
  Future<List<Map<String, dynamic>>> query({
    String? where,
    List<Object?> whereArgs = const [],
    String? orderBy,
    int? limit,
  }) async {
    final rows = await _rawQuery(
      selectSql(where: where, orderBy: orderBy, limit: limit),
      [inlineMaxChars, ...whereArgs],
    );
    final out = <Map<String, dynamic>>[];
    for (final r in rows) {
      final row = Map<String, dynamic>.from(r);
      final length = (row.remove('pointsLength') as num?)?.toInt() ?? 0;
      if (row['points'] == null && length > 0) {
        row['points'] = await _readPoints(row['id'] as String, length);
      }
      out.add(row);
    }
    return out;
  }

  Future<String?> _readPoints(String id, int length) async {
    final buf = StringBuffer();
    for (var start = 1; start <= length; start += chunkChars) {
      final part = await _rawQuery(chunkSql, [start, chunkChars, id]);
      if (part.isEmpty) break;
      buf.write(part.first['part'] as String? ?? '');
    }
    final points = buf.toString();
    if (points.length != length) {
      logWarn(
          'geo_data $id: points berubah saat dibaca bertahap '
          '(${points.length}/$length karakter) — dilewati',
          tag: 'DB');
      return null;
    }
    logInfo('geo_data $id: points besar ($length karakter) dibaca bertahap',
        tag: 'DB');
    return points;
  }
}
