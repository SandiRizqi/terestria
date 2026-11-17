/// Record yang tersimpan di HP tetapi tidak bisa dibaca dilewati satu per
/// satu (bukan seluruh daftar gagal). Selisih jumlah tersimpan (COUNT, tidak
/// pernah gagal karena ukuran) dengan yang termuat diberitahukan ke user agar
/// tidak dikira hilang.
int unreadableRecordCount({required int total, required int loaded}) =>
    total > loaded ? total - loaded : 0;

String unreadableRecordsMessage(int count) => count == 1
    ? '1 record could not be opened. It is still saved on this phone and '
        'was written to the diagnostic log.'
    : '$count records could not be opened. They are still saved on this '
        'phone and were written to the diagnostic log.';
