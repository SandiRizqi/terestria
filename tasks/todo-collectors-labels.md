# Todo: Collectors tersimpan dari HP + label layer tidak terpotong

Detail di `tasks/plan.md`. Branch `main` (`6d8c4f5`). Baseline: `flutter test` 1108 lulus · `flutter analyze` 0 error / 29 warning.

### Fase 1 — Collectors
- [x] T1: `CollectorService`: hasil simpan membawa `statusCode` (+ `isNotOnServer`); `collectorSaveErrorMessage` (404/403/401/koneksi/pesan server/umum + kode); respons gagal dicatat `logWarn` tag CLOUD (status + cuplikan ≤200). Test +7 (1115); analyze 0/29.
- [x] T2: Dialog collectors: 404 → kirim project (`syncProject`, hook test) → ulangi PATCH tepat sekali → tersimpan & dialog tertutup; kirim project gagal / simpan ulang gagal → dialog tetap terbuka, perubahan tetap, pesan jelas; 403 dll tidak memicu kirim project. Test +4 (1119); analyze 0/29.

### Checkpoint A
- [x] Test hijau (1119); analyze 0 error / 29 warning.
- [ ] (User, di HP) project baru → tambah collector sebelum sync → tersimpan; project yang sudah sync → tambah collector → tersimpan (cek di HP collector / dashboard).

- [ ] T3 (diblokir — butuh bukti): penyebab collectors tidak tersimpan pada project yang sudah di-sync. Butuh pesan setelah Save, log diagnostik HP setelah T1, atau izin cek DB production read-only.

### Fase 2 — Label layer
- [x] T4: Widget bersama `lib/widgets/map/layer_label_marker.dart`: `layerLabelLayout` (ukur `TextPainter`: lebar = teks + padding, min 20, maks 160; 2 baris; `truncated` bila lebih) + `buildLayerLabelMarker` (anchor bawah-tengah, jarak 12, ikut `TextScaler`). Test +7 (1126); analyze 0/29.
- [x] T5: Peta koleksi data memakai label bersama: `_buildLabelMarker` mendelegasikan ke `buildLayerLabelMarker` (ikut `MediaQuery.textScalerOf`), 6 titik pemanggilan tidak berubah; 49 baris kode lama dihapus. 1126 test; analyze 0/29.
- [x] T6: Peta notifikasi memakai label bersama; duplikat dihapus (25 baris). 1126 test; analyze 0/29.

### Checkpoint B
- [x] `flutter test` 1126 hijau (+18 dari baseline 1108); analyze 0 error / 29 warning (sama dengan baseline).
- [ ] (User, di HP) label pendek/sedang/panjang di peta koleksi data & peta notifikasi: utuh, tidak menutupi titik.

## Dibawa dari rencana sebelumnya (template restyle, `tasks/todo-template-restyle.md`)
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
