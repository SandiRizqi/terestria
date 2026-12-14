# Spec: sync-compat (fondasi)

Bagian dari [spec-sync.md](spec-sync.md).

## Tujuan
Server bisa membedakan app baru dari app lama, sehingga perilaku baru hanya diberikan ke app yang memahaminya. Sekaligus ada test yang menjaga agar app lama mendapat jawaban yang sama seperti sekarang.

## Desain

### gis-backend
- `mobile/sync_level.py`: `SYNC_HEADER = 'HTTP_X_TERESTRIA_SYNC'`; `sync_level(request) -> int` (tanpa header atau bukan angka → 1; nilai di atas yang dikenal → nilai tertinggi yang dikenal, saat ini 2).
- Belum ada perilaku yang berubah di modul ini. Modul lain memakai helper ini.
- `mobile/tests_old_app_contract.py`: merekam kontrak yang dibaca app 4.6.3, tanpa header:
  - `GET /mobile/projects/?user_only=true`: status, envelope (`success`, `data`), key project yang dibaca `parseProjectFromServer`.
  - `GET /mobile/geodata/by-project/?project_id&page&updated_after`: envelope (`data`, `total_pages`), hanya record `is_deleted=False`.
  - `POST /mobile/geodata/` dan `bulk_sync`: status dan `error_code` untuk sukses, 409 `conflict`, 403 `project_inactive`, 422 akurasi atau duplikat, push ke record terhapus (diterima, record tetap terhapus), push ke project yang bukan miliknya (diterima seperti sekarang).
  - `GET /mobile/notifications/`: envelope.
  - Bagian yang butuh DB di `tests_old_app_contract_db.py` (CI); aturan murni di file tanpa `_db`.
- `CORS`/proxy: pastikan header baru diteruskan (cek konfigurasi nginx/ALB bila ada daftar header yang diizinkan).

### terestria
- `ApiService` menambahkan `X-Terestria-Sync: 2` ke semua request ke `/mobile/`.
- `test/services/old_server_compat_test.dart`: helper fake server "lama" (tanpa key baru, tanpa kode baru) yang dipakai test di modul lain.
- `test/models/old_app_parser_test.dart`: parser project dan geodata versi sekarang menerima JSON dengan key tambahan (`formVersion`, `verificationStatus: "rejected"`, `isDeleted`, …) tanpa error. Ini bukti aturan bersama no. 3: key baru aman untuk app 4.6.3.

### Dokumen
- `docs/sync-push-contract.md` dan `docs/sync-delta-api-contract.md`: bagian baru "Versi sync" yang menjelaskan header dan tabel perilaku per level. Modul berikutnya menambah barisnya.

## Kriteria selesai
- [ ] `sync_level` dites: tanpa header, `2`, `abc`, `99`.
- [ ] Semua request app ke `/mobile/` membawa header (test `ApiService`).
- [ ] Test kontrak app lama ada dan hijau terhadap server sekarang (sebelum modul lain dikerjakan).
- [ ] Parser terestria tahan key tambahan.

## Keputusan / catatan
- Proxy di depan gis-backend dicek saat mengerjakan modul ini; bila ada daftar header yang diizinkan, header baru ditambahkan sebelum app dirilis.
