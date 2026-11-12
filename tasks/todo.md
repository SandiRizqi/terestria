# Todo: Bawa perbaikan LociMap mobile ke terestria (nomor 1–9)

Detail di `tasks/plan.md`. terestria `main` (`71a2f24`); T2 di gis-dashboard `dev1`. Baseline: `flutter test` 1126 lulus · `flutter analyze` 0 error / 29 warning.

### Fase 1 — Data & kerja lapangan
- [x] T1: App — field Ya/Tidak wajib bisa dijawab "No": `fieldValueIssue` tidak lagi "must be checked" (kosong → "is required"); form wajib = Yes/No (SegmentedButton) awalnya kosong, validator "Choose Yes or No", tersimpan true/false; opsional tetap checkbox; pinned tetap read-only (warna amber terestria). Test dari LociMap `fd83da5` (+6) → 1132; analyze 0/29.
- [x] T2: Web dashboard (gis-dashboard `dev1` `c88b0f7`) — validasi tidak lagi "must be checked"; editor: field wajib = radio Yes/No awalnya kosong (`yesNoAnswer`); builder: default "No" untuk checkbox wajib = "false". `npm test` 152; tsc baseline; lint sama dengan HEAD; `next build` berhasil. Belum dicek di browser.
- [x] T3: Peta koleksi data tanpa posisi membuka ikhtisar Indonesia zoom 5 (PDF → tengahnya, posisi → zoom 15); fix telat memindahkan kamera sekali kecuali user sudah menggeser. Helper `lib/utils/map_center.dart`. Diff LociMap `ba09707` + test `1f943de` terpasang bersih. Test +7 → 1139; analyze 0/29; tidak ada Jakarta tersisa di `data_collection_screen.dart`.
- [x] T4: Badge koordinat memakai pusat awal peta di frame pertama lalu sinkron dari kamera saat peta siap; tanpa posisi menulis "No location yet" sampai peta digeser atau posisi datang (`crosshairLabel`). Add point tidak berubah. Dibawa dari kontribusi merge LociMap `35d5580` (badge `f29ea09`) + `7fe1228`. Test +3 → 1142; analyze 0/29.
- [x] T5: Peta notifikasi buka di ikhtisar Indonesia; pindah ke posisi user sekali bila belum fit ke geometri/rute dan user belum menggeser (`moveToLateFix`, sudah diuji di `map_center_test`). Diff LociMap `461b120` terpasang (konteks import beda). Tanpa test layar (LociMap juga tidak; layar butuh plugin). Tidak ada `-6.2088` tersisa di `lib/` (selain contoh di komentar emlid). 1142 test; analyze 0/29.
- [x] T6: Navigasi meminta izin lokasi tanpa latar belakang (`checkAndRequestPermission(requestBackground: false)`); pemanggil lain tetap default `true` (pelacakan/koleksi data tidak berubah). Diff LociMap `be25142` terpasang bersih; test penjaga sumber. 1143 test; analyze 0/29.
- [x] T7: "Open" di panel Tracking Aktif (beranda & daftar project) membuka peta koleksi data project itu di atas daftar datanya (`ProjectDetailScreen(openCollector: true)`), Back kembali ke daftar. Diff LociMap `945efc3` (menu_screen ditulis manual). Test +2 → 1145; analyze 0/29.

### Checkpoint A
- [x] `flutter test` 1145 hijau; analyze 0 error / 29 warning; tidak ada `-6.2088` di `lib/` (selain contoh di komentar emlid); gis-dashboard test 152/tsc baseline/lint sama/build berhasil.
- [ ] (User, di HP) form Ya/Tidak wajib; buka peta tanpa GPS / dalam gedung; Navigasi tanpa halaman izin latar belakang; Open dari Tracking Aktif.

### Fase 2 — Kenyamanan
- [x] T8: Label layer di peta Navigasi: `layerLabelAnchors` (titik, tengah garis, centroid ring luar, satu per bagian multi-geometri; geometri rusak → kosong) + `buildLayerLabelMarker`. Diff LociMap `5e61cc6` terpasang bersih. Test +3 → 1148; analyze 0/29.
- [x] T9: Tidak perlu diubah — terestria sudah punya menu ⋮ (Edit Style, Delete) di kartu layer; LociMap kehilangannya saat desain ulang M13 lalu `7dca30b` mengembalikannya. Ditambah test penjaga: menu ⋮ → Delete → konfirmasi → layer hilang. 1153 test; analyze 0/29.
- [x] T10: Basemap cloud ber-URL sama dengan bawaan bisa ditambahkan (`isBasemapUrlAdded` mengabaikan basemap bawaan). Diff LociMap `fc71880` terpasang bersih. Test +3 → 1151; analyze 0/29.
- [x] T11: Tombol editor geometri tidak terpotong di HP sempit: "Move here" satu baris sendiri, Insert & Delete berbagi baris berikutnya. Diff LociMap `25e1a53` terpasang bersih (test gagal sebelum perbaikan). Test +1 → 1152; analyze 0/29.
- [x] T12: Pesan backup batal tidak lagi menyebut "Save a backup file" (dipanggil dari dua tombol) → "Run the backup again…". Diff LociMap `c6f387a` terpasang bersih. 1152 test; analyze 0/29.

### Checkpoint B
- [x] `flutter test` 1153 hijau (+27 dari 1126); analyze 0 error / 29 warning.
- [ ] (User, di HP) label di Navigasi; hapus layer dari menu; tambah basemap cloud; editor geometri di HP sempit.

## Dibawa dari rencana sebelumnya (collectors & label, `tasks/todo-collectors-labels.md`)
- [ ] (User, di HP) project baru → tambah collector sebelum sync → tersimpan; project yang sudah sync → tambah collector → tersimpan (cek di HP collector / dashboard).
- [ ] T3 (diblokir — butuh bukti): penyebab collectors tidak tersimpan pada project yang sudah di-sync. Butuh pesan setelah Save, log diagnostik HP setelah T1, atau izin cek DB production read-only.
- [ ] (User, di HP) label pendek/sedang/panjang di peta koleksi data & peta notifikasi: utuh, tidak menutupi titik.

## Dibawa dari rencana template restyle (`tasks/todo-template-restyle.md`)
- [ ] T15: peta koleksi data seperti template 8 (user: "nanti saja").
- [ ] (User, di HP) beranda, collector, project dari server, daftar/tambah/edit basemap, pemilih basemap di tiga peta.
- [ ] (User, di HP) delapan kelompok layar Fase 5 (Layers, Settings + GPS, Profile, Notifications, Location provider, Analysis, Readiness, Cache management).
- [ ] (User, di HP) list/grid, pilih, hapus terpilih, kosongkan data lokal; tombol Select di baris grid/list; warna bar mode pilih.
- [ ] (User, di HP) tampilan daftar project, detail project, buat/edit project (termasuk sheet pilih sumber).
- [ ] (User, di HP) ukur jarak dengan titik yang diketik/diedit.
- [ ] (User, di HP) panel kontrol peta koleksi data (point satu baris, jarak bawah 12, sembunyikan/munculkan line/polygon) dan heading-up.
- [ ] (User, di HP) project dengan tipe baru: isi, simpan, sync, pull di HP kedua; tipe tak dikenal tidak berubah.
- [ ] (User, di browser) tampilan & edit atribut tipe lama dan baru.
- [ ] (User) CI: `tests_project_rules_db`, `tests_rules_lock_db`, `tests_project_owner_db`, `tests_feature_style_db`, `tests_verification`, `tests_tile_style_db`, `tests_photo_download_db`.
- [ ] (User, di HP) point akurasi buruk ditolak; tracking rata-rata buruk → push ditolak → hapus titik → sync berhasil; duplikat lokal diblokir, duplikat dari HP lain ditolak server.
- [ ] (User) uji manual builder web (buat project, seret, pratinjau, aturan, simpan, pull di HP).
- [ ] (User) Deploy berurutan: backend (termasuk migrasi `0021`–`0023`) → dashboard → rilis app.
- [ ] (User, di HP) style per feature: blok bersebelahan, polygon bertumpuk, slider ukuran point, zoom di blok besar, Style di sheet Tracking Aktif, sync ke HP kedua, upgrade DB v6 → v7.
- [ ] (User, di browser) pilihan "Warna peta" (Status/Style) setelah backend ter-deploy.
