# Rencana: Tema template untuk beranda, collector, project server, dan basemap

Status: disusun 2026-10-09 dari permintaan user (template gambar 4–8); dikerjakan per task, commit per task.
Plan sebelumnya (halaman project, T1–T7 selesai): `tasks/plan-project-pages.md` (arsip lokal; versi git ada di riwayat `tasks/plan.md`). Item manual yang belum selesai dibawa ke `tasks/todo.md`.

## Permintaan
"bagian list collector, list project server, basemap selector, halaman utama, dan yang lain coba sesuaikan dengan tema ini. tapi ingat warna pallete tetap pakai asli appsnya. fitur juga sesuaikan dengan fitur appnya jangan mengurangi atau menambahkan yang sudah ada dan jangan mengganggu fungsi yang sudah jalan"

Template: Collectors (4), Basemaps (5), Add Basemap (6), beranda (7), peta koleksi data (8).

## Kondisi sekarang — fitur yang wajib tetap (jadi AC tiap task)
- **Beranda** (`lib/screens/menu_screen.dart` + `lib/widgets/home/`):
  - AppBar hijau: judul "Terestria", indikator koneksi, ⋮ About / Logout (alur logout aman tetap);
  - header: sapaan sesuai jam, nama depan, tagline, avatar inisial → Profile;
  - `HomeStatusSection`: banner tracking aktif → panel tracking; kartu kesiapan → layar Readiness; kartu antrean sync (jumlah record/foto, Sync now, progres, offline, status auto-sync, ketuk → alasan gagal);
  - menu 3 kelompok: Survey (Projects, Layers, Basemaps), Tools (Navigation, Analysis, Readiness), Account & device (Notifications + badge belum dibaca, Location, Settings, Profile);
  - tarik untuk menyegarkan; kartu status disegarkan saat kembali dari layar lain.
- **Collector** (`lib/widgets/project/manage_collectors_dialog.dart`, dibuka dari ⋮ kartu project):
  - daftar collector; owner ditandai; tombol hapus hanya untuk owner dan bukan untuk dirinya;
  - cari user lewat API (debounce 500 ms) → tambah **hanya dari hasil cari**; "Added"; pesan error / tidak ditemukan; petunjuk;
  - "Unsaved changes", Save Changes (PATCH, lalu simpan lokal, kembalikan project baru), Cancel/Close; non-owner hanya melihat ("View Only").
- **Project dari server** (`lib/widgets/project/cloud_project_dialog.dart`, Create project → From server):
  - muat project lokal + cloud; loading / error + Retry / kosong / tidak ditemukan;
  - cari (nama, deskripsi, pembuat); centang banyak; project yang sudah ada ditandai "Added" dan tak bisa dipilih;
  - info: tipe geometri (warna), pembuat, deskripsi, jumlah field, jumlah data, collector (2 + sisa);
  - "N selected", Cancel, Add Selected → simpan lokal → kembalikan jumlah.
- **Basemap** (`lib/screens/basemap/basemap_management_screen.dart` + `lib/widgets/basemap/basemap_list_item.dart`):
  - daftar: ketuk = jadikan aktif (GeoPDF yang belum siap tidak bisa); lencana tipe + zoom; progres & pesan proses GeoPDF; pesan gagal; URL template;
  - ⋮ Edit (TMS) / Delete (bukan bawaan, bukan yang aktif) dengan konfirmasi; tombol Cache Management; indikator koneksi;
  - Add → `AddBasemapTypeDialog` (Cloud / TMS / GeoPDF) → `CloudBasemapDialog` (cek online) / `TmsBasemapDialog` (nama wajib, URL wajib berisi {z} {x} {y}, atribusi opsional, zoom min/max 0–20 dengan min ≤ max, kotak info format) / alur GeoPDF (peringatan iOS, pilih file, analisis, beri nama, proses di latar).
- **Pemilih basemap** (`lib/screens/basemap/basemap_selector_sheet.dart`, di layar koleksi data; navigasi & peta notifikasi punya salinan privat yang isinya sama): daftar, tanda aktif, ketuk = pilih + tutup, "Manage" → layar basemap.

## Keputusan desain
1. **Palet tetap `AppTheme`.** Teal template → `primaryGreen`. Aksen kuning template (FAB, Add point) → tetap hijau seperti sekarang; tidak ada warna baru. Warna status: `warningColor` (proses, tracking), `errorColor` (gagal, masalah), hijau (aktif, siap).
2. **Bahasa visual template**, lewat komponen bersama (T8):
   - AppBar terang (`lightAppBar`) dengan tombol kembali/tutup berbentuk ubin dan judul tebal;
   - kartu putih radius 18: ubin ikon di kiri, judul tebal, subjudul abu, lencana pil di kanan; yang aktif/terpilih bergaris hijau 2 px;
   - tombol utama hijau penuh radius 16.
3. **Fitur 1:1 — tidak ada fitur atau data baru.** Bagian template yang tak ada di app tidak ditambahkan:
   - beranda: tanpa GPS/satelit/koordinat, jumlah project, ukuran peta offline, ubin Collect/Tracking. Kartu hijau berisi status sync yang sudah ada;
   - collector: tanpa jumlah record per collector, tanpa tambah lewat email/ketik manual (tetap dari hasil cari). Kalimat "each collector can edit and delete only their own records" tidak dipakai (tidak dijamin app);
   - basemap: tanpa lencana Offline/Cloud/Online dan ukuran cache per basemap (tidak dicatat app).
4. **Dialog collector & project server jadi layar penuh** (`Dialog.fullscreen`); pemanggil dan nilai kembalinya tetap.
5. **Tambah basemap jadi satu layar "Add Basemap"** (template 6): pilihan sumber From Cloud | TMS URL | GeoPDF di atas.
   - TMS = form; zoom memakai satu slider rentang 0–20 (fungsinya sama dengan dua slider lama).
   - Cloud / GeoPDF = penjelasan + tombol yang menjalankan alur lama apa adanya.
   - Edit TMS memakai form yang sama tanpa pilihan sumber.
6. **Satu pemilih basemap:** navigasi & peta notifikasi memakai `BasemapSelectorSheet` bersama (isinya sama); salinan privatnya dihapus.
7. **Peta koleksi data (template 8) dan layar lain menunggu Checkpoint D** — lihat Pertanyaan terbuka.

## Tasks

### Fase 4 — Layar yang disebut user
- **T8 — Komponen bersama template.**
  - Isi: `lib/widgets/common/template_parts.dart` — `TileIconButton` (ubin 44×44), `StatusPill` (lencana tipis/penuh), `TemplateCard` (kartu radius 18, ketuk, garis terpilih).
  - AC: ukuran/warna sesuai keputusan 2; ketuk memanggil callback; terpilih = garis hijau 2 px.
  - Verifikasi: `flutter test test/widgets/template_parts_test.dart`.
- **T9 — Beranda.**
  - Isi: header terang (sapaan + nama + tagline, indikator koneksi, ⋮, avatar); kartu hijau status sync; ubin kesiapan & tracking berdampingan; menu 4 kolom berupa ubin ikon + label (Projects menonjol).
  - AC: semua fitur beranda di atas tetap; muat di 360 dp dengan teks ×1.5.
  - Verifikasi: test beranda (teks & aksi kartu status, badge, 360 dp ×1.5).
- **T10 — Collectors.**
  - Isi: layar penuh: judul "Collectors", kalimat siapa yang bisa menambah data, kotak cari, daftar kartu (avatar inisial, nama, "you", lencana Owner/Collector, hapus), hasil cari bertombol Add, bar simpan.
  - AC: semua fitur collector di atas tetap; nilai kembali sama.
  - Verifikasi: test widget (owner vs non-owner, tambah dari hasil, hapus, simpan memanggil service & mengembalikan project, "Unsaved changes").
- **T11 — Project dari server.**
  - Isi: layar penuh: kotak cari (`ProjectSearchField`), kartu project (ubin geometri, nama, ringkasan, collector, centang / "Added"), bar "N selected · Cancel · Add selected".
  - AC: semua fitur project server di atas tetap.
  - Verifikasi: test widget dengan service palsu (loading, error + Retry, cari, pilih, "Added" tak bisa dipilih, kembalikan jumlah).
- **T12 — Daftar basemap.**
  - Isi: AppBar terang "Basemaps" + tombol "Cache" + indikator koneksi; kartu basemap (ubin, nama, tipe · zoom / URL / pesan gagal, lencana Active / persen proses / Failed, ⋮ Edit/Delete); FAB "+ Add".
  - AC: semua fitur daftar basemap di atas tetap.
  - Verifikasi: test `BasemapListItem` (aktif, proses + persen, gagal, menu Edit hanya TMS, PDF belum siap tak bisa diketuk).
- **T13 — Tambah/edit basemap.**
  - Isi: layar "Add Basemap" (keputusan 5); `TmsBasemapDialog` (edit) memakai form yang sama.
  - AC: validasi sama (nama wajib; URL wajib berisi {z} {x} {y}); zoom 0–20, min ≤ max; Cloud/GeoPDF menjalankan alur lama; nilai kembali TMS = `Basemap` seperti sebelumnya.
  - Verifikasi: test form (validasi, rentang zoom, hasil Save, pilihan Cloud/GeoPDF).
- **T14 — Pemilih basemap.**
  - Isi: `BasemapSelectorSheet` bergaya kartu (aktif bergaris hijau + lencana Active, tombol Manage); navigasi & peta notifikasi memakai sheet ini.
  - AC: ketuk = pilih + tutup; Manage membuka layar basemap; perilaku tiga layar peta sama.
  - Verifikasi: test sheet dengan daftar basemap palsu.

#### Checkpoint D
- Test hijau; analyze tidak memburuk.
- **(User, di HP)** beranda, collector, project dari server, daftar/tambah/edit basemap, pemilih basemap di tiga peta.
- User memutuskan Fase 5.

### Fase 5 — Layar lain (disetujui user 9 Okt: "sesuaikan"; data collector nanti saja)
Pola sama dengan Fase 4: AppBar terang `templateAppBar` (ubin kembali, judul tebal, aksi gelap), banner gradien hijau diganti kartu/kalimat, kartu putih radius 18 (`TemplateCard`), lencana pil, tombol utama hijau radius 16. Logika, teks aksi, dan alur tidak berubah; test lama layar ini harus tetap hijau.
- **T16 — Readiness** (`field_readiness_screen.dart`): ringkasan, butir checklist, uji GPS ulang, panduan pabrikan.
- **T17 — Profile** (`profile_screen.dart`): kartu info akun, aksi yang ada.
- **T18 — Layers** (`layers_screen.dart`): daftar layer, aktif/nonaktif, aksi kartu, FAB tambah, keadaan kosong.
- **T19 — Settings + GPS settings** (`settings_screen.dart`, `gps_settings_screen.dart`): semua bagian & kontrol tetap, header gradien → kartu.
- **T20 — Notifications + pengaturan** (`notifications_screen.dart`, `notification_settings_screen.dart`): daftar, tandai dibaca, hapus, filter, pengaturan.
- **T21 — Analysis** (`analysis_types_screen.dart`, `analysis_companies_screen.dart`, `analysis_files_screen.dart`): cari, daftar, unduh/buka PDF, jadikan basemap.
- **T22 — Cache management** (`cache_management_screen.dart`): kartu ringkasan (gradien → hijau rata), daftar cache per basemap, aksi hapus/unduh.
- **T23 — Location provider** (`location_provider_screen.dart`): pilihan provider (HP / Emlid), koneksi, data langsung, panduan.

#### Checkpoint E
- Test hijau; analyze tidak memburuk.
- **(User, di HP)** delapan kelompok layar di atas.

### Ditunda
- **T15 — Peta koleksi data seperti template 8** (keputusan user 9 Okt: "untuk data collector nanti saja").

## Risiko
| Risiko | Dampak | Mitigasi |
|---|---|---|
| Fitur hilang saat tata ulang | Tinggi | Inventaris fitur di atas jadi AC; test widget untuk aksi penting tiap layar |
| Dialog jadi layar penuh mengubah perilaku kembali/hasil | Sedang | Tetap `showDialog` + `Navigator.pop(hasil)`; test nilai kembali |
| Overflow di 360 dp / teks besar | Sedang | Test 360×740; beranda juga dengan teks ×1.5 |
| Satu pemilih basemap untuk tiga peta | Rendah | Isi salinan privat identik (pilih, tanda aktif, Manage); callback tiap layar tetap |

## Pertanyaan terbuka (default dipakai bila tidak dijawab)
1. Peta koleksi data (template 8): **ditunda** (user, 9 Okt).
2. "Yang lain": **dijawab** — Layers, Settings + GPS settings, Profile, Notifications, Location provider, Analysis, Readiness, Cache management (Fase 5).
