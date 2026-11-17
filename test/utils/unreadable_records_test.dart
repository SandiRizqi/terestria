import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/utils/unreadable_records.dart';

/// Record yang tersimpan tetapi tidak bisa dibaca dilewati (bukan seluruh
/// daftar gagal) — user diberi tahu agar tidak mengira datanya hilang.
void main() {
  test('jumlah record yang tidak bisa dibaca = total tersimpan - termuat', () {
    expect(unreadableRecordCount(total: 12, loaded: 12), 0);
    expect(unreadableRecordCount(total: 12, loaded: 11), 1);
    // Data bisa bertambah di antara dua query: tidak pernah negatif.
    expect(unreadableRecordCount(total: 3, loaded: 5), 0);
  });

  test('pesan menyebut jumlah & bahwa data tidak dihapus', () {
    expect(unreadableRecordsMessage(1),
        '1 record could not be opened. It is still saved on this phone and '
        'was written to the diagnostic log.');
    expect(unreadableRecordsMessage(3),
        '3 records could not be opened. They are still saved on this phone '
        'and were written to the diagnostic log.');
  });
}
