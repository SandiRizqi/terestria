import '../models/geo_data_model.dart';

/// Hasil memuat record satu project: record yang terbaca + jumlah baris yang
/// tersimpan tetapi DILEWATI karena tidak bisa dibaca / di-decode (dicatat di
/// log DB). Dihitung dari baris yang benar-benar dilewati — bukan selisih
/// COUNT, yang salah lapor bila sync menambah record di antara dua query.
class GeoDataLoad {
  const GeoDataLoad(this.records, {this.unreadable = 0});

  final List<GeoData> records;
  final int unreadable;
}

String unreadableRecordsMessage(int count) => count == 1
    ? '1 record could not be opened. It is still saved on this phone and '
        'was written to the diagnostic log.'
    : '$count records could not be opened. They are still saved on this '
        'phone and were written to the diagnostic log.';
