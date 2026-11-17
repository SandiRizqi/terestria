# Todo: Record tracking besar + Tracking Aktif seperti LociMap

Detail di `tasks/plan-tracking-large.md`. terestria `main`; T3 di gis-backend `dev1`. Baseline: `flutter test` 1166 · `flutter analyze` 0 error / 29 warning.

### Fase 0 — Segera
- [x] T0: Cadangan jejak user dari `gps/*.csv` export: GeoJSON (MultiLineString, 2 segmen) + KML + CSV gabungan, 19.211 titik 14:18–21:32, tanpa isian form & ketinggian — dikirim ke user 2026-11-17. (User) sampaikan: jangan uninstall / hapus data / hapus project sebelum update.

### Fase 1 — Record besar
- [x] T1: `GeoDataRowReader`: SELECT kolom eksplisit + `length(points)` + `points` hanya bila ≤ 256 KB; selebihnya dirakit dari `substr` per 256 KB; berubah/hilang saat dirakit → points null (baris dilewati, bukan seluruh daftar). Dipakai `loadGeoData`, `getGeoDataById`, `getUnsyncedGeoData`, `getSyncedGeoData`. Test +6 dengan DB tiruan yang melempar seperti CursorWindow (1172); SQL asli dicek di SQLite (Python): record 3,9 MB terbaca identik, sel terbesar per query 256 KB. Catatan: `sync_conflicts` menyimpan salinan JSON record — record besar yang konflik bisa membuat baris konflik besar (risiko sisa).
- [x] T1b (saran 5, bagian aman): tipe `GeoDataAttributes` (id, projectId, formData, isSynced — tanpa titik, sengaja bukan GeoData agar tak bisa tersimpan balik) + `loadGeoDataAttributes` (query tanpa kolom points). Dipakai cek "pending sync" Readiness (di log user dipanggil 20+ kali), cek duplikat di sheet atribut Tracking Aktif & edit record. Test +2 → 1174; analyze 0/29. **Belum**: daftar data di layar project tetap memuat record lengkap — objeknya diteruskan ke ekspor, konflik, detail/edit; memuat tanpa titik berisiko geometri tertimpa kosong bila satu jalur lupa memuat ulang. Perlu desain tersendiri (lanjutan).
- [x] T2: Error kursor tidak lagi menjatuhkan query (T1); baris yang tetap gagal dibaca/di-decode dilewati satu per satu (`_mapRows`). Layar project membandingkan COUNT tersimpan vs termuat dan menampilkan "N record(s) could not be opened … still saved on this phone … diagnostic log" (tercatat juga di log). Test +2 → 1176; analyze 0/29.
- [x] ~~T3~~ (di-revert `6356fef`): batas 32 MB tidak diperlukan — DRF membaca stream langsung, batas Django 2,5 MB tidak berlaku untuk push geodata (dibuktikan: JSON 3,8 MB → 200). Diganti test penjaga `mobile.tests_large_json_drf` (`59b9832`).
- [x] T4: `ApiService.post(timeout:)` + `SyncService.pushTimeoutFor(bytes)` = maks(90 dtk, `uploadTimeoutFor`) → record 3,7 MB ±8 menit, maks 10 menit; record kecil tetap 90 dtk. Test +2 → 1178; analyze 0/29.

### Checkpoint A
- [x] `flutter test` hijau (1181); analyze 0/29 (tidak memburuk); test backend tanpa DB lokal hijau. (Test DB `mobile.tests_large_body_db` menunggu CI.)
- [ ] Emulator Android: record 20 k titik tampil di daftar & ter-sync ke backend dev.
- [ ] ~~(User) Deploy backend dulu~~ — tidak perlu (T3 di-revert); cukup rilis app.
- [ ] (User, HP user tadi) update tanpa hapus data → record 19.167 titik tampil → Sync berhasil.

### Fase 2 — Tracking Aktif seperti LociMap
- [x] T5: `TrackingMenuCard` (home_menu.dart) setelah Projects di grid Survey → `showActiveTrackingPanel`; Open → `ProjectDetailScreen(openCollector: true)` (seperti LociMap). Test +2 (ubin membuka panel; Open menutup panel & membuka project) → 1180; analyze 0/29.
- [x] T6: Panel Tracking Aktif gaya LociMap design 15: tanpa pegangan seret, judul 22 w700, ringkasan 13, nama 15 w600, latar sheet = latar scaffold, kartu warna kartu tema sudut 16 tanpa garis tepi; warna dari tema terestria (ikut mode gelap). Fungsi tidak berubah. Test +1 → 1181; analyze 0/29.

### Checkpoint B
- [ ] Test hijau; (User, di HP) ubin Tracking, panel baru, Open langsung ke peta koleksi data.

### Perbaikan hasil review (2026-11-17)
- [x] R1: Revert T3 gis-backend + koreksi akar masalah C di plan.
- [x] R4: `GeoDataRowReader` diganti `LargeColumnReader` + `readLargeColumnRows` (sama dengan LociMap): kolom lain dari `PRAGMA table_info` (tidak ada lagi daftar kolom manual yang bisa tertinggal saat migrasi), PRAGMA/SELECT/semua potongan dalam satu `db.transaction`, panjang dibanding dalam code point. Kini juga dipakai `sync_conflicts.serverJson` (`getSyncConflict(s)` dulu masih `SELECT *`). Test 8 (menggantikan 6 lama) → 1183; analyze 0/29.
- [x] R5: `loadGeoDataChecked` → `GeoDataLoad(records, unreadable)` dari baris yang benar-benar dilewati `_mapRowsCounted` (bukan selisih COUNT yang salah lapor bila sync menambah record di antara dua query). `ProjectDetailScreen(storageService:)` untuk test; test layar (pesan muncul untuk 2 dilewati, tidak muncul untuk 0) — mutasi `> 0`→`< 0` tertangkap. → 1185; analyze 0/29.
- [x] S1+S2: GET/POST: timeout hanya sampai header respons; body dibaca dengan timeout idle (reset tiap potongan) — respons push besar & halaman pull berisi record besar tidak terputus selama data mengalir. `ApiService._send`: `client.send` + timeout header (90 dtk / `pushTimeoutFor`), body `stream.timeout(idle 90 dtk)`. Test +5 (aliran lambat > timeout tapi tak diam → berhasil; diam > idle → error koneksi; header terlambat → timeout; body/Content-Type POST sama) → 1190; analyze 0/29.
- [x] S3: `SyncService.maxPushBytes` 8 MB (batas gateway yang terbukti): body di atasnya tidak dikirim; itu dan 413 (server/gateway, juga HTML) → `too_large` + "This record is too large to upload (N points, X MB; … up to 8 MB). It is still saved on this phone…" (tercatat per record). Test +2 → 1192; analyze 0/29.
