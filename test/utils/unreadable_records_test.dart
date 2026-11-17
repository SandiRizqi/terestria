import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/utils/unreadable_records.dart';

/// Record yang tersimpan tetapi tidak bisa dibaca dilewati (bukan seluruh
/// daftar gagal) — user diberi tahu agar tidak mengira datanya hilang.
void main() {
  test('pesan menyebut jumlah & bahwa data tidak dihapus', () {
    expect(unreadableRecordsMessage(1),
        '1 record could not be opened. It is still saved on this phone and '
        'was written to the diagnostic log.');
    expect(unreadableRecordsMessage(3),
        '3 records could not be opened. They are still saved on this phone '
        'and were written to the diagnostic log.');
  });
}
