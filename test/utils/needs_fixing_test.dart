import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/utils/needs_fixing.dart';

import '../support/geo_fixtures.dart';

/// tasks/spec-sync-needs-fixing.md: titik SAYA yang perlu diperbaiki, urut
/// Rejected → Upload rejected → Project inactive → Old form → Invalid.
GeoData _rec(String id,
        {String by = 'budi',
        bool synced = true,
        int hour = 9,
        String? status,
        String? note,
        String? verifiedBy,
        List<String> errors = const [],
        String? error,
        String? code,
        bool rejectedWhileEditing = false,
        bool deletedOnServer = false}) =>
    testRecord(id, isSynced: synced, updatedAt: DateTime.utc(2026, 12, 1, hour)).copyWith(
      collectedBy: by,
      verificationStatus: status,
      verificationNote: note,
      verifiedBy: verifiedBy,
      validationErrors: errors,
      lastSyncError: error,
      lastSyncErrorCode: code,
      rejectedWhileEditing: rejectedWhileEditing,
      deletedOnServer: deletedOnServer,
    );

void main() {
  test('urutan jenis, lalu terbaru dulu di tiap jenis', () {
    final items = needsFixing([
      _rec('invalid', status: 'invalid', errors: ['A wajib']),
      _rec('old', status: 'outdated_form', errors: ['B wajib']),
      _rec('inactive', synced: false, error: 'Project is not accepting data', code: 'project_inactive'),
      _rec('dup', synced: false, error: 'Duplicate point', code: 'duplicate'),
      _rec('rej-lama', status: 'rejected', note: 'Foto buram', hour: 8),
      _rec('rej-baru', status: 'rejected', note: 'Salah blok', hour: 10),
    ], 'budi');
    expect(items.map((i) => i.record.id),
        ['rej-baru', 'rej-lama', 'dup', 'inactive', 'old', 'invalid']);
    expect(items.map((i) => i.reason), [
      FixReason.rejected,
      FixReason.rejected,
      FixReason.uploadRejected,
      FixReason.projectInactive,
      FixReason.oldForm,
      FixReason.invalid,
    ]);
  });

  test('pesan memakai catatan pemeriksa, alasan validasi, atau pesan server', () {
    final m = {
      for (final i in needsFixing([
        _rec('rej', status: 'rejected', note: 'Foto buram', verifiedBy: 'pemilik'),
        _rec('old', status: 'outdated_form', errors: ['B wajib', 'C wajib']),
        _rec('invalid', status: 'invalid', errors: ['A wajib']),
        _rec('dup', synced: false, error: 'Duplicate point', code: 'duplicate'),
        _rec('inactive', synced: false, error: 'x', code: 'project_inactive'),
      ], 'budi'))
        i.record.id: i.message
    };
    expect(m['rej'], 'Rejected by pemilik: Foto buram');
    expect(m['old'], 'Missing for the current form: B wajib; C wajib');
    expect(m['invalid'], 'A wajib');
    expect(m['dup'], 'Rejected on upload: Duplicate point');
    expect(m['inactive'], 'Project is not accepting data');
  });

  test('hanya titik milik user; gangguan koneksi dan titik yang sedang diperbaiki tidak masuk', () {
    final items = needsFixing([
      _rec('orang-lain', by: 'ani', status: 'rejected', note: 'x'),
      _rec('koneksi', synced: false, error: 'No connection to the server'),
      _rec('sedang-diperbaiki', synced: false, status: 'rejected', note: 'x'),
      _rec('beres', status: 'verified'),
      _rec('belum-dicek', status: 'unverified'),
    ], 'budi');
    expect(items, isEmpty);
  });

  test('penolakan saat ada edit lokal tetap tampil', () {
    final item = needsFixing([
      _rec('g1', synced: false, status: 'rejected', note: 'Foto buram', rejectedWhileEditing: true),
    ], 'budi').single;
    expect(item.reason, FixReason.rejected);
    expect(item.message, contains('Foto buram'));
    expect(item.message, contains('waiting to upload'));
  });

  test('project nonaktif tidak bisa diperbaiki dengan mengedit', () {
    final items = needsFixing([
      _rec('a', synced: false, error: 'x', code: 'project_inactive'),
      _rec('b', status: 'rejected', note: 'x'),
    ], 'budi');
    expect({for (final i in items) i.record.id: i.canFix}, {'b': true, 'a': false});
  });

  test('titik yang dihapus di server tampil paling atas dan tidak dibuka editor', () {
    final items = needsFixing([
      _rec('rej', status: 'rejected', note: 'x', hour: 12),
      _rec('hapus', synced: false, deletedOnServer: true, error: 'This point was deleted on the server.', code: 'deleted_on_server'),
    ], 'budi');
    expect(items.map((i) => i.record.id), ['hapus', 'rej']);
    expect(items.first.reason, FixReason.deletedOnServer);
    expect(items.first.canFix, isFalse);
    expect(items.first.message, contains('Discard your copy or send it again'));
  });

  test('tanpa user login: daftar kosong', () {
    expect(needsFixing([_rec('a', status: 'rejected', note: 'x')], null), isEmpty);
  });
}
