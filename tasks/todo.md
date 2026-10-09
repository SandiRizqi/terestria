# TODO — Tema template: beranda, collector, project server, basemap (9 Okt 2026)

Plan: [plan.md](plan.md) · Plan sebelumnya: `plan-project-pages.md` / `todo-project-pages.md` (arsip lokal; versi git ada di riwayat file ini)
Repo: `terestria` @ `main`. Commit per task, tanpa push/deploy. Jangan sentuh perubahan lokal `lib/config/api_config.dart` / `pubspec.yaml` dan stash "temporary api_config changes".
Baseline (9 Okt, `aeaf90c`): `flutter test` 1059 lulus · `flutter analyze` 0 error / 29 warning.

## Fase 4 — Layar yang disebut user
- [x] T8: Komponen bersama template (`lib/widgets/common/template_parts.dart`).
  - `TileIconButton` (ubin 44×44, latar hijau app 8%), `templateAppBar` (AppBar terang + ubin kembali/tutup, judul tebal; `lightAppBar` kini menerima `leadingWidth`).
  - `StatusPill` (penuh / pudar dengan teks digelapkan), `TemplateCard` (radius 18; garis terpilih hijau 2 px di `foregroundDecoration` sehingga isi tidak bergeser), `IconTile` (52×52), `InitialsAvatar` + `initialsOf` ("dewi.sartika" → DS).
  - Test 1059 → 1065.
- [x] T9: Beranda.
  - Tanpa AppBar hijau: header terang (`HomeHeader`): sapaan, nama, tagline, indikator koneksi, ⋮ About/Logout (item & alur sama), avatar → Profile.
  - Kartu hijau di atas = antrean sync (judul/subjudul sama, Sync now putih, progres, ketuk → alasan auto-sync gagal).
  - Ubin Readiness (warna sesuai level) dan ubin Tracking (`ActiveTrackingBanner(compact: true)`: "Tracking N", ringkasan, nama project → panel) berdampingan; Tracking hanya muncul bila ada sesi.
  - Menu 4 kolom: ubin ikon + judul (keterangan jadi tooltip), Projects menonjol hijau; badge Notifications tetap. Tarik untuk segarkan tetap.
  - Test 1065 → 1069 (4 kolom di 360 dp ×1.5, ubin menonjol, header, urutan & warna kartu, tracking berdampingan).
- [x] T10: Collectors (`ManageCollectorsDialog` → layar penuh, pemanggil & nilai kembali sama).
  - AppBar terang "Collectors" + ✕; kalimat "People who can add data to <project>."; non-owner: lencana "View only" (tanpa cari, hapus, simpan).
  - Owner: kotak cari (debounce 500 ms sama), hasil = kartu (avatar inisial, nama + @username, Add / "Added"); petunjuk, error, "No users found" tetap.
  - Kartu collector: avatar inisial (owner kuning, lainnya hijau), "Project owner · you", lencana Owner/Collector, hapus (owner saja, bukan dirinya).
  - Bar bawah: "Unsaved changes" + Save Changes penuh lebar (Cancel = ✕; dua tombol berdampingan overflow 24 px di 360 dp).
  - Fungsi cari/simpan bisa disuntik untuk test. Test 1069 → 1074.
- [x] T11: Project dari server (`CloudProjectDialog` → layar penuh "From server", pemanggil & nilai kembali sama).
  - Kotak cari = `ProjectSearchField` (nama, deskripsi, pembuat — sama); loading / error + Retry / kosong / tidak ditemukan tetap.
  - Kartu: ubin geometri (warna tipe), nama, "Polygon · by …", deskripsi, "N fields · M data", chip collector (2 + sisa), centang; terpilih = garis hijau; sudah ada = "Added", abu, tak bisa dipilih.
  - Bar bawah: "N selected" + Add Selected (Cancel = ✕). Simpan lokal & kembalikan jumlah sama.
  - Fungsi muat/simpan bisa disuntik untuk test. Test 1074 → 1079.
- [x] T12: Daftar basemap.
  - AppBar terang "Basemaps" + indikator koneksi + tombol "Cache" (= Cache Management); banner hijau diganti kalimat "Add TMS basemaps or upload GeoPDF maps"; FAB "+ Add" tetap.
  - `BasemapListItem` = `TemplateCard`: ubin (aktif: hijau penuh; proses: kuning; gagal: merah), nama, "Built-in / Custom TMS / PDF map · zoom a–b", URL (TMS) / progres + pesan (proses) / pesan gagal.
  - Kanan: "Active" (aktif, tanpa menu — sama), persen proses (atau putaran), "Failed" + menu, atau ⋮ Edit (TMS) / Delete (non-bawaan). GeoPDF belum siap tetap tak bisa dipilih.
  - Test 1079 → 1085 (termasuk layar: satu Active, ketuk Satellite → aktif).
- [x] T13: Tambah/edit basemap.
  - `AddBasemapTypeDialog` → layar penuh "Add Basemap": kartu sumber From Cloud | TMS URL (bawaan) | GeoPDF; nilai kembali kini `AddBasemapChoice` (`AddTmsBasemap(basemap)` / `AddCloudBasemap` / `AddPdfBasemap`).
  - TMS: `TmsBasemapForm` (nama, URL monospace, atribusi, zoom `RangeSlider` 0–20, kotak format) — validasi & hasil sama; isian tetap hidup saat sumber diganti. Cloud/GeoPDF: penjelasan + "Browse cloud basemaps" / "Choose PDF file" → alur lama apa adanya.
  - `TmsBasemapDialog` (edit) = layar penuh "Edit Basemap" dengan form yang sama; nilai kembali `Basemap` sama.
  - `FormSectionLabel` pindah ke `template_parts.dart` (di-export ulang dari `create_project_parts.dart`).
  - Test 1085 → 1093 (termasuk Add → TMS → Save masuk daftar).
- [x] T14: Pemilih basemap (satu sheet untuk tiga peta).
  - `BasemapSelectorSheet` gaya template: judul "Choose basemap" + ubin "Manage", kartu basemap (ubin ikon; aktif = hijau penuh, garis hijau, "Active"), tipe Built-in / PDF / Custom TMS. Pilih + tutup dan Manage sama.
  - Navigasi & peta notifikasi kini memakai sheet ini; salinan privat (−204 baris) dihapus — sekaligus menghilangkan `setState` setelah sheet ditutup (`.then(_loadBasemaps)` di salinan lama).
  - Test 1093 → 1096.

### Hasil Fase 4
- Test 1059 → 1096 lulus; analyze 0 error / 29 warning (sama dengan baseline).

### Checkpoint D
- [x] Test hijau (1096); analyze 0 error / 29 warning.
- [ ] (User, di HP) beranda, collector, project dari server, daftar/tambah/edit basemap, pemilih basemap di tiga peta.
- [x] (User) Fase 5 diputuskan (9 Okt): layar lain disesuaikan; T15 data collector ditunda.

## Fase 5 — Layar lain
- [x] T16: Readiness — AppBar template + ubin "Check again"; ringkasan = kartu berwarna palet app (hijau/kuning/merah) dengan ubin ikon; butir = `TemplateCard` + ubin ikon berwarna status; panduan & tombol perbaikan tetap. Test bersama Fase 5: `test/screens/template_screens_test.dart`.
- [x] T17: Profile — AppBar template; header hijau → kartu (avatar inisial, username, nama lengkap); judul bagian kapital kecil; kartu info (`TemplateCard` + ubin ikon, lencana "Active", token monospace disamarkan, tombol Copy) sama. `loadUser` bisa disuntik untuk test.
- [x] T18: Layers — AppBar template + ubin Refresh; layer = `TemplateCard` (ubin berwarna gaya layer itu, nama, lencana tipe, field label, switch aktif, ⋮ Edit Style/Delete); kosong = ubin besar + Import Layer; FAB Import; sheet editor: judul tebal + tombol hijau penuh. Impor & editor tidak berubah.
- [x] T19: Settings + GPS settings — AppBar template + ubin Reset (kedua layar); banner hijau → kalimat pengantar; judul bagian kapital abu (`TemplateSectionLabel`); kartu bagian = `TemplateGroupCard` (Material radius 18: riak sentuh ListTile terlihat — dulu `Container` berwarna memicu assertion debug ListTile); Restart tracking now = tombol hijau penuh. Semua kontrol & dialog tetap.
- [x] T20: Notifications + pengaturan — AppBar template + ubin Mark all as read + ⋮ (Notification Settings / Delete All); "N unread" pindah ke atas daftar; notifikasi = `TemplateCard` (belum dibaca bergaris hijau, ubin ikon, tombol Delete, geser hapus tetap); kosong = ubin besar; sheet detail: tombol hijau radius 14. Pengaturan: AppBar template + topik dalam `TemplateGroupCard` (tak bisa di-pump di test: `NotificationTopicService` membuat `FirebaseMessaging.instance`). Label menu ⋮ kini `Flexible` (overflow 72 px di font test / teks besar).
- [x] T21: Analysis (jenis, PT, file) — AppBar template (judul = nama jenis / PT seperti sebelumnya); kotak cari `TemplateSearchField` (baru, bersama; hapus memanggil perilaku lama); kartu jenis/PT/file = `TemplateCard` + ubin (hijau / biru analisis / merah PDF); Add as Basemap & Share bergaya template; kosong/galat = ubin ikon + Try again hijau. Test lama Analysis tetap hijau.
- [x] T22: Cache management — AppBar template + ubin Debug Cache & Refresh (putaran saat memuat) + indikator koneksi; ringkasan gradien → hijau rata radius 24 (isi & Clear All TMS Cache sama); kartu per basemap = `TemplateCard` + ubin & lencana tipe warna palet (BUILTIN biru, PDF merah, TMS hijau); catatan PDF / belum ada cache tetap. `loadCacheInfo` bisa disuntik (SQLite cache tak selesai di test).
- [x] T23: Location provider — AppBar template + ubin Save Settings; judul bagian kapital abu; pilihan provider = `TemplateCard` (terpilih bergaris hijau, ubin hijau penuh, centang); kartu Emlid / Position Quality / Current Position = `TemplateGroupCard`; tip Emlid kuning palet; Connect hijau / Disconnect merah palet; Test Connection hijau penuh. Dropdown format data & kualitas fix kini `isExpanded` (dulu overflow 151–281 px di font test / teks besar). Logika koneksi tidak disentuh.

### Checkpoint E
- [ ] Test hijau; analyze tidak memburuk.
- [ ] (User, di HP) delapan kelompok layar Fase 5.

## Ditunda
- [ ] T15: peta koleksi data seperti template 8 (user: "nanti saja").

## Dibawa dari plan halaman project (semua tugas user)
- [ ] (User, di HP) list/grid, pilih, hapus terpilih, kosongkan data lokal; tombol Select di baris grid/list; warna bar mode pilih.
- [ ] (User, di HP) tampilan daftar project, detail project, buat/edit project (termasuk sheet pilih sumber).
- [ ] (User, di HP) ukur jarak dengan titik yang diketik/diedit.
- [ ] (User, di HP) panel kontrol peta koleksi data (point satu baris, jarak bawah 12, sembunyikan/munculkan line/polygon) dan heading-up.

## Dibawa dari plan sebelumnya (Form & aturan project) — semua tugas user
- [ ] (User, di HP) project dengan tipe baru: isi, simpan, sync, pull di HP kedua; tipe tak dikenal tidak berubah.
- [ ] (User, di browser) tampilan & edit atribut tipe lama dan baru.
- [ ] (User) CI: `tests_project_rules_db`, `tests_rules_lock_db`, `tests_project_owner_db`, `tests_feature_style_db`, `tests_verification`, `tests_tile_style_db`, `tests_photo_download_db`.
- [ ] (User, di HP) point akurasi buruk ditolak; tracking rata-rata buruk → push ditolak → hapus titik → sync berhasil; duplikat lokal diblokir, duplikat dari HP lain ditolak server.
- [ ] (User) uji manual builder web (buat project, seret, pratinjau, aturan, simpan, pull di HP).
- [ ] (User) Deploy berurutan: backend (termasuk migrasi `0021`–`0023`) → dashboard → rilis app.
- [ ] (User, di HP) style per feature: blok bersebelahan, polygon bertumpuk, slider ukuran point, zoom di blok besar, Style di sheet Tracking Aktif, sync ke HP kedua, upgrade DB v6 → v7.
- [ ] (User, di browser) pilihan "Warna peta" (Status/Style) setelah backend ter-deploy.
