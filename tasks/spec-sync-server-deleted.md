# Spec: server-deleted (fitur 3)

Bagian dari [spec-sync.md](spec-sync.md). Bergantung pada `sync-compat`.

## Masalah
- Record yang dihapus di server (dashboard, admin, atau HP lain) tetap ada di HP surveyor selamanya; pull hanya mengirim record yang belum terhapus.
- Edit lokal untuk record yang sudah dihapus di server "berhasil" terkirim, tetapi record tetap terhapus: datanya hilang tanpa kabar.

## Desain

### gis-backend
- Satu helper `soft_delete_geodata(geodata)` untuk semua jalur hapus (`destroy`, aksi admin `queryset.update(is_deleted=True)`, dan jalur dashboard bila berbeda). Helper ini memasang `is_deleted=True` dan `updated_at` = jam server, supaya delta pull menangkapnya.
- Pull `by-project` **dengan header**: record terhapus ikut sebagai tombstone `{"id", "projectId", "isDeleted": true, "updatedAt"}`, tanpa isi form, foto, atau geometri. Urutan dan paginasi tetap menurut `updated_at`. **Tanpa header**: seperti sekarang, tidak ada tombstone.
- Push **dengan header** ke record terhapus (create, update, `bulk_sync` per item) → `409` `{"error_code": "deleted_on_server", "message": "This point was deleted on the server."}`. **Tanpa header**: seperti sekarang.
- Kirim ulang: push dengan header dan `"restore": true` ke record terhapus → `is_deleted=False`, isi dari push disimpan, status dihitung ulang. Hanya untuk `collected_by` record atau pembuat project; selain itu `403 restore_not_allowed`.

### terestria
- Tombstone dari pull:
  - record lokal tanpa edit yang belum terkirim → dihapus dari HP beserta fotonya. Hasil sync menyebutkannya: "N points deleted on the server were removed from this phone."
  - record lokal dengan edit yang belum terkirim → ditandai `deletedOnServer` (kolom baru); edit tidak dihapus.
- Push mendapat `409 deleted_on_server` → ditandai `deletedOnServer`, sama seperti di atas.
- Record `deletedOnServer` tampil di daftar konflik sync yang sudah ada (`conflict_sheet`) dan di **Needs fixing**, dengan dua pilihan:
  - **Discard my copy**: dialog konfirmasi ("This removes the point and its photos from this phone. It cannot be undone."), lalu dihapus dari HP.
  - **Send again**: push dengan `restore: true`. Ditolak `restore_not_allowed` → pesan server ditampilkan, pilihan Discard tetap ada.
- Hapus otomatis tidak pernah menyentuh record yang belum pernah terkirim.

## Kompatibilitas
- App lama: tidak ada tombstone, tidak ada 409 baru. Satu perubahan yang tidak terlihat: `updated_at` record terhapus kini ikut naik saat dihapus. App lama tidak pernah menerima record terhapus, jadi tidak terpengaruh.
- App baru ke server lama: tidak ada tombstone atau 409 → perilaku sekarang.

## Kriteria selesai
- [ ] Semua jalur hapus memakai helper dan menaikkan `updated_at`.
- [ ] Dengan header: tombstone ada di pull, 409 pada push, restore sesuai hak. Tanpa header: test kontrak app lama hijau.
- [ ] HP: record bersih dihapus otomatis dan disebut di hasil sync; record dengan edit ditandai dan bisa dibuang atau dikirim ulang.

## Test
- gis-backend: `tests_server_deleted.py` (aturan per level), `tests_server_deleted_db.py` (tombstone, 409, restore, aksi admin).
- terestria: penerapan tombstone (bersih, ada edit, belum pernah terkirim), 409, Discard, Send again, server lama.

## Keputusan (user 2026-12-14)
1. Record tanpa edit lokal langsung dihapus dari HP; record dengan edit lokal ditanyakan (buang / kirim ulang).
2. Kirim ulang hanya oleh pengumpul record atau pembuat project.
3. **Perbaikan temuan disetujui:** `DELETE /mobile/geodata/{id}/` hanya boleh oleh pengumpul record, pembuat project, atau superuser; selain itu `403` `{"error_code": "not_allowed"}`. Berlaku untuk semua app (lama dan baru), karena menutup celah keamanan. App 4.6.3 menghapus record di server hanya untuk record miliknya sendiri, sehingga tidak terganggu (dicek di tugas ini).
