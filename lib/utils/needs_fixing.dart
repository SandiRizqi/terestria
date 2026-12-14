import '../models/geo_data_model.dart';

/// Daftar "Needs fixing" (tasks/spec-sync-needs-fixing.md): titik milik user yang login yang
/// - ditolak pemeriksa (`rejected`, dengan catatan), juga saat edit lokal belum terkirim,
/// - ditolak server saat upload (duplikat, akurasi, …),
/// - tidak bisa dikirim karena project nonaktif,
/// - diisi dengan form lama (`outdated_form`), atau
/// - gagal validasi otomatis (`invalid`), atau
/// - dihapus di server saat HP masih punya edit (pilihan: buang atau kirim ulang).
/// Gangguan koneksi bukan sesuatu yang diperbaiki surveyor, jadi tidak masuk.
enum FixReason { deletedOnServer, rejected, uploadRejected, projectInactive, oldForm, invalid }

class FixItem {
  final GeoData record;
  final FixReason reason;
  final String message;

  const FixItem(this.record, this.reason, this.message);

  /// Mengedit record membantu (project nonaktif / dihapus di server: tidak).
  bool get canFix =>
      reason != FixReason.projectInactive && reason != FixReason.deletedOnServer;
}

/// Kode penolakan upload yang bisa diperbaiki dengan mengedit titik.
const _uploadFixCodes = {'duplicate', 'low_accuracy', 'validation_failed', 'invalid_photo'};

List<FixItem> needsFixing(Iterable<GeoData> records, String? currentUsername) {
  if (currentUsername == null || currentUsername.isEmpty) return const [];
  final groups = {for (final r in FixReason.values) r: <FixItem>[]};
  void add(GeoData r, FixReason reason, String message) =>
      groups[reason]!.add(FixItem(r, reason, message));

  for (final r in records) {
    // Titik tanpa pengumpul dibuat di HP ini sebelum login dicatat: milik user.
    if (r.collectedBy != null && r.collectedBy != currentUsername) continue;
    if (r.deletedOnServer) {
      add(r, FixReason.deletedOnServer,
          'Deleted on the server. Discard your copy or send it again.');
      continue;
    }
    if (!r.isSynced) {
      // Belum terkirim: hanya yang ditolak. Titik ditolak yang sudah diedit dan menunggu
      // upload dianggap sedang diperbaiki, kecuali penolakannya tiba setelah edit itu.
      final code = r.lastSyncErrorCode;
      final error = r.lastSyncError ?? 'Rejected by the server.';
      if (r.rejectedWhileEditing) {
        add(r, FixReason.rejected,
            '${_rejectedText(r)} Your changes are waiting to upload; check they fix this.');
      } else if (code == 'project_inactive') {
        add(r, FixReason.projectInactive, 'Project is not accepting data');
      } else if (code != null && _uploadFixCodes.contains(code)) {
        add(r, FixReason.uploadRejected, 'Rejected on upload: $error');
      }
      continue;
    }
    switch (r.verificationStatus) {
      case 'rejected':
        add(r, FixReason.rejected, _rejectedText(r));
      case 'outdated_form':
        add(r, FixReason.oldForm, r.validationErrors.isNotEmpty
            ? 'Missing for the current form: ${r.validationErrors.join('; ')}'
            : 'Filled in with an older form. Check it against the current form.');
      case 'invalid':
        add(r, FixReason.invalid, r.validationErrors.isNotEmpty
            ? r.validationErrors.join('; ')
            : 'Some answers are not valid for this form.');
    }
  }
  int newest(FixItem a, FixItem b) => b.record.updatedAt.compareTo(a.record.updatedAt);
  return [for (final r in FixReason.values) ...groups[r]!..sort(newest)];
}

String _rejectedText(GeoData r) {
  final note = r.verificationNote?.trim();
  final reason = (note == null || note.isEmpty) ? 'No reason given.' : note;
  final by = r.verifiedBy;
  return by == null || by.isEmpty ? 'Rejected: $reason' : 'Rejected by $by: $reason';
}
