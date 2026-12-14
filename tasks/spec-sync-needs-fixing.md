# Spec: needs-fixing (fitur 1)

Bagian dari [spec-sync.md](spec-sync.md). Bergantung pada `form-version`.

## Tujuan
Surveyor tahu titik mana miliknya yang perlu diperbaiki dan kenapa, tanpa harus ditelepon supervisor:
- **ditolak supervisor** di dashboard (dengan alasan),
- **gagal validasi otomatis** di server (`invalid`),
- **diisi dengan form lama** (`outdated_form`, dari `form-version`),
- **ditolak saat upload** (duplikat, akurasi, isian tidak valid, project nonaktif).

Gangguan koneksi bukan sesuatu yang diperbaiki surveyor, jadi tidak masuk daftar.

## Desain

### gis-backend
- `VerificationStatus.REJECTED = 'rejected'`.
- `POST /mobile/geodata/{mobile_id}/reject/` body `{"note": "..."}`:
  - Hak sama dengan `verify`: pembuat project atau superuser; selain itu 403.
  - `note` wajib (1–1000 karakter, dipangkas); kosong → 400.
  - Set `verification_status='rejected'`, `verification_note`, `verified_by` (= pemeriksa), `verified_at`; `updated_at` = jam server, sehingga delta pull mengirimnya ke HP.
  - Record terhapus → 404.
- Saat collector mengirim edit untuk record `rejected`: perubahan isi sudah me-reset verifikasi (`validation.ingest_content_changed`), lalu status dihitung ulang (`unverified`, `invalid`, atau `outdated_form`). Push yang tidak mengubah isi (mis. hanya style) **tidak** menghapus penolakan.
- `verify` pada record `rejected` tetap boleh (pemeriksa berubah pikiran).
- Notifikasi: setiap reject membuat satu `MobileNotification` untuk token FCM aktif milik `collected_by`:
  - title `Point rejected`, body `<nama project>: <catatan>`;
  - `data = {"type": "record_rejected", "project_id": "...", "geodata_id": "..."}`.
  - Gagal kirim FCM tidak menggagalkan reject.
- JSON record sudah memuat `verificationStatus`, `verificationNote`, `validationErrors` (`to_mobile_json`). Ditambah `verifiedBy` (nama tampilan) bila belum ada.
- Pembaca status dicek seperti di `form-version` (ekspor, tile, statistik).

### gis-dashboard
- Tombol **Reject** di detail record (di samping Verify), hanya untuk pembuat project. Dialog wajib isi alasan.
- Status `rejected` = "Rejected" (merah) di tabel, detail, dan filter; catatan pemeriksa tampil di detail.

### terestria
- Kolom sqflite di `geo_data`: `verificationStatus`, `verificationNote`, `validationErrors` (JSON text), `lastSyncErrorCode`, `rejectedWhileEditing` (status dan catatan penolakan yang tiba saat record punya edit lokal yang belum terkirim; edit lokal tidak ditimpa).
- Pull dan respons push mengisi kolom ini. `lastSyncErrorCode` diisi dari `error_code` respons push yang ditolak, dan dikosongkan saat push sukses.
- `lib/utils/needs_fixing.dart` (pola LociMap): daftar item milik user yang login, urutan **Rejected → Upload rejected → Project inactive → Old form → Invalid**, terbaru dulu di tiap kelompok. Pesan memakai catatan pemeriksa, `validationErrors`, atau pesan server.
- Layar **Needs fixing** (dari Home dan menu project): daftar dengan alasan; tap membuka form edit record. Record yang sudah diedit dan menunggu upload tidak tampil lagi (sedang diperbaiki), kecuali `rejectedWhileEditing`.
- **Banner di Home**: "N points need fixing", tap membuka daftar; hilang bila 0.
- Notifikasi `record_rejected` membuka record itu (unduh dulu: modul `notify-refresh`). Sebelum modul itu selesai, tap membuka layar Needs fixing.
- Teks UI (Inggris): `Rejected by <name>: <note>`, `Missing for the current form: …`, `Rejected on upload: …`, `Project is not accepting data`.

## Kompatibilitas
- App lama tidak membaca `verificationStatus` → tidak terpengaruh. Ia tetap menerima notifikasi "Point rejected" biasa (judul dan isi) dan entri inbox; tap membuka app seperti notifikasi lain.
- App baru ke server lama: kolom status kosong → daftar hanya berisi penolakan upload.

## Kriteria selesai
- [ ] Reject: hak akses, catatan wajib, status dan `updated_at`, notifikasi ke collector.
- [ ] Edit isi oleh collector menghapus status `rejected`; push tanpa perubahan isi tidak menghapusnya.
- [ ] HP: daftar memuat keempat jenis dengan urutan dan pesan yang benar; banner dan hitungan ikut berubah sesudah sync.
- [ ] Penolakan yang tiba saat ada edit lokal tidak menimpa edit itu dan tetap tampil.
- [ ] Dashboard: tombol Reject, status, filter.

## Test
- gis-backend: `tests_reject.py` (aturan hak dan catatan), `tests_reject_db.py` (endpoint, reset saat edit, notifikasi dengan FCM di-mock).
- terestria: `test/utils/needs_fixing_test.dart`, parser dan migrasi DB, widget test layar dan banner.
- gis-dashboard: `tsc` + lint; uji manual tombol Reject di staging.

## Keputusan (user 2026-12-14)
1. Yang boleh menolak = yang boleh verify: pembuat project atau superuser.
2. Reject massal tidak di modul ini.
