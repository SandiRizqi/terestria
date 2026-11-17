# Rencana: Record tracking besar bisa dibaca & di-sync + tampilan Tracking Aktif seperti LociMap

Status: disusun 2026-11-17. Branch: terestria **`main`**; satu task backend di gis-backend **`dev1`**.
Ditulis di file terpisah atas permintaan user (rencana port LociMap di `tasks/plan.md` dibiarkan).

## Kasus (log user 2026-11-16, terestria-log-20261116-215050.zip)
- Tracking line "akses samarinda EBL" 14:18–21:33 (dengan jeda) → disimpan sebagai **satu record** `75b879d4…` berisi **19.167 titik**; sesi tracking lalu dihapus (normal).
- Langsung setelah simpan, setiap baca gagal: `DatabaseException(Row too big to fit into CursorWindow …)` di `loadGeoData` (daftar data project), `getUnsyncedGeoData` (sync: "0 record(s)" → `Sync failed`) dan cek "pending sync" semua project.
- Error jaringan siang hari (Handshake / No connection) hanya di sync notifikasi; bukan penyebab.

## Akar masalah (terbukti dari kode)
| # | Masalah | Lokasi |
|---|---|---|
| A | Semua titik = satu teks JSON di `geo_data.points`; ±194 B/titik (8 field, ISO timestamp) → 19.167 titik ≈ **3,7 MB** dalam satu sel. Android membaca per baris lewat `CursorWindow` (±2 MB) → gagal setelah ±10.800 titik (±3 jam @1 Hz). **Menulis tidak dibatasi**, jadi simpan berhasil lalu tidak bisa dibaca. | `lib/services/database_service.dart:489` (tulis), `:507` `loadGeoData`, `:631` `getUnsyncedGeoData`, `:793` `geoDataFromRow` |
| B | Satu baris besar menggagalkan **seluruh query** (`SELECT *`): semua record project itu tak tampil & tak ter-sync; cek "pending sync" global gagal. `_mapRows` hanya melewati baris yang gagal di-decode, bukan error kursor. | `database_service.dart:736`, `field_readiness_service.dart:123`, `sync_service.dart:622` |
| ~~C~~ | ~~Backend menolak body > 2,5 MB.~~ **Keliru (dikoreksi 2026-11-17, review):** `DATA_UPLOAD_MAX_MEMORY_SIZE` hanya dicek saat `request.body` dibaca; push geodata lewat DRF membaca stream langsung → JSON 3,8 MB diterima (200) dengan batas default. T3 di-revert. Gateway apis.tap-agri.com lolos 8 MB (dicek 2026-11-16). | `gis-backend/gisbackend/settings.py` |
| D | Timeout POST tetap **90 s**; 3,7 MB di jaringan lapangan lambat bisa lewat 90 s. Foto sudah memakai `uploadTimeoutFor(bytes)`. | `lib/config/api_config.dart:58,72`, push geodata di `sync_service.dart` |

## Keputusan desain
1. **Baca bertahap, tanpa ubah skema.** Batas Android hanya saat *membaca* satu baris sekaligus; `substr(points, i, n)` per potongan (≤ 256 KB) tetap bisa dibaca. Query `geo_data` memilih kolom tanpa `points` mentah (`length(points)` + `points` hanya bila kecil), lalu titik besar dirakit dari potongan `substr`. **Record yang sudah terlanjur besar di HP user otomatis terbaca lagi setelah update** — tanpa migrasi DB, tanpa menyentuh data tersimpan.
2. **Record tetap satu** (satu jalan = satu feature). Tidak dipecah otomatis; server & web menerima line 19 k titik. (Lihat Pertanyaan terbuka #1.)
3. **Backend menaikkan batas body** cukup untuk tracking panjang (usulan 32 MB; ±150 k titik) — hanya batas parsing di memori, bukan batas file.
4. **Timeout push geodata mengikuti ukuran payload** (pakai pola `uploadTimeoutFor`).
5. **Tampilan Tracking Aktif seperti LociMap, palet tetap AppTheme terestria** (aturan restyle: tata letak template, warna app). "Open" ke peta koleksi data sudah ada sejak T7 `145f4a8` (belum dirilis); ditambah ubin **Tracking** di beranda seperti LociMap.

## Dependency graph
```
T0 cadangan GeoJSON user (tanpa kode, segera)
T1 baca bertahap (app) ──► T2 query tahan baris besar (list/unsynced/pending) ──► T4 timeout push ∝ ukuran
T3 batas body backend (dev1) ───────────────────────────────────────────────────┘ (push end-to-end butuh T1+T3+T4)
T5 ubin Tracking di beranda ──► T6 gaya panel Tracking Aktif (LociMap design 15)
```

## Tasks

### Fase 0 — Segera (tanpa rilis)
**T0 — Cadangan jejak user dari CSV export.** Buat GeoJSON (LineString) & KML dari `gps/*.csv` (19.211 titik, waktu/akurasi/kecepatan) untuk user; catatan: isian form tidak ada di CSV. Pesan ke user: **jangan uninstall, jangan "Hapus data", jangan hapus project** sampai update terpasang.

### Fase 1 — Record besar (terestria `main` + gis-backend `dev1`)
**T1 — Baca kolom `points` besar secara bertahap.** (M)
- AC: helper `readGeoDataRows(where, args, orderBy)` dipakai `loadGeoData`, `getGeoDataById`, `getUnsyncedGeoData`, dan query geo_data lain yang memakai `geoDataFromRow`: kolom `points` hanya diambil langsung bila `length(points) ≤ 256 KB`; selain itu dirakit dari `substr` per 256 KB (urut) lalu di-decode. Hasil identik dengan jalur lama untuk record kecil; tulis tidak berubah.
- Verifikasi: test (sqflite ffi) record 20 k titik (±3,9 MB) → `loadGeoData` / `getUnsyncedGeoData` / by-id mengembalikan titik identik; test SQL memastikan tidak ada `SELECT *` / `points` mentah untuk baris besar (cek query yang dikirim lewat database spy atau `length` per potongan ≤ 256 KB); record kecil tetap lewat jalur langsung.
- Files: `lib/services/database_service.dart`, `test/services/large_points_read_test.dart`.

**T1b — Daftar tidak memuat titik bila tidak perlu (saran 5).** (M)
- AC: layar/daftar yang tidak menggambar geometri memakai query ringkas tanpa `points` (id, atribut, status sync, jumlah titik); titik dimuat saat record dibuka / digambar di peta. Hasil tampilan sama.
- Verifikasi: test query ringkas tidak menyentuh kolom `points` + test layar memakai jalur ringkas; perilaku daftar sama.
- Files: `database_service.dart`, `storage_service.dart`, pemakai daftar (ditentukan saat build), test.

**T2 — Satu baris bermasalah tidak menjatuhkan seluruh daftar.** (S)
- AC: bila satu baris tetap gagal dibaca/di-decode, baris itu dilewati + dicatat (id, ukuran) dan sisanya tetap kembali; daftar data project, sync, dan cek "pending sync" tidak gagal total; UI menampilkan "N record tidak bisa dibuka" (bukan daftar kosong / "Could not load the records").
- Verifikasi: test dengan satu baris JSON rusak + baris normal → normal tetap kembali, jumlah rusak dilaporkan.
- Files: `database_service.dart`, `project_detail_screen.dart` (pesan), test.

**T3 — Backend menerima body besar untuk geodata.** (S, gis-backend `dev1`)
- AC: `DATA_UPLOAD_MAX_MEMORY_SIZE` = 32 MB (konstanta di settings + komentar alasan); `FILE_UPLOAD_MAX_MEMORY_SIZE` tidak berubah. Push line 20 k titik diterima & tersimpan; record kecil tidak berubah.
- Verifikasi: test tanpa DB (setting ≥ 32 MB; request JSON 4 MB lolos parsing `request.data`) + test DB CI POST `/mobile/geodata/` 20 k titik → 200/201 & geom LineString 20 k vertex; `manage.py check`.
- Files: `gisbackend/settings.py`, `mobile/tests_large_geodata*.py`.

**T4 — Timeout push geodata mengikuti ukuran.** (S)
- AC: push geodata memakai timeout `uploadTimeoutFor(ukuran body)` (minimal tetap 90 s); payload 3,7 MB dapat waktu cukup di jaringan lambat; record kecil tidak berubah.
- Verifikasi: unit test timeout yang dipilih untuk body 50 KB vs 4 MB; test push dengan ApiService tiruan menerima timeout lebih besar.
- Files: `lib/services/sync_service.dart` (+ `api_service.dart` bila perlu parameter timeout), test.

**Checkpoint A** — `flutter test` hijau, analyze tidak memburuk; backend test lokal + CI hijau; (emulator Android) rekam/sisipkan record 20 k titik → daftar data tampil, sync berhasil ke backend dev; (User) deploy backend **sebelum** rilis app; (User, HP user tadi) update app tanpa hapus data → record 19.167 titik tampil → Sync berhasil.

### Fase 2 — Tracking Aktif seperti LociMap (terestria `main`)
**T5 — Ubin "Tracking" di beranda.** (S)
- AC: grid beranda punya ubin **Tracking** ("Active tracks", setelah Projects) yang membuka panel Tracking Aktif; **Open** di panel langsung ke peta koleksi data project itu (Back ke daftar data) — sama dengan LociMap `menu_screen.dart:373-381`.
- Verifikasi: widget test beranda (ubin ada, tap → panel); test Open → `DataCollectionScreen` (pola `project_detail_layout_test`).
- Files: `lib/screens/menu_screen.dart`, test.

**T6 — Gaya panel Tracking Aktif seperti LociMap (design 15).** (S)
- AC: sheet tanpa pegangan seret; judul 22 w700; kartu sesi putih sudut 16 tanpa garis tepi; ikon geometri di lingkaran lembut; ukuran teks seperti LociMap; **warna dari AppTheme terestria** (bukan token teal/dark mode LociMap); fungsi (Pause/Resume, Stop & simpan, Open, hapus) tidak berubah.
- Verifikasi: widget test panel yang ada tetap hijau + cek gaya kartu (radius 16, tanpa side border); tidak ada overflow di 360 px.
- Files: `lib/widgets/tracking/active_tracking_panel.dart`, test.

**Checkpoint B** — test hijau; (User, di HP) ubin Tracking, panel baru, Open langsung ke peta koleksi data.

## Risiko & mitigasi
| Risiko | Dampak | Mitigasi |
|---|---|---|
| Test ffi tidak punya batas CursorWindow → bug bisa lolos test | Tinggi | Test memastikan jalur substr dipakai (bukan hanya hasil); Checkpoint A di **emulator Android** dengan record 20 k titik |
| App dirilis sebelum backend dinaikkan → push besar tetap ditolak | Tinggi | Urutan: deploy backend (T3) → rilis app; pesan error push menyebut ukuran |
| User menghapus data / uninstall sebelum update | Tinggi | T0: pesan ke user segera + cadangan GeoJSON dari CSV |
| Record 19 k titik berat di peta/daftar | Sedang | Hanya dirakit saat dibaca (sudah terjadi saat simpan); ukur waktu di emulator |
| Gateway membatasi body di atas 8 MB | Rendah | Record ±40 k titik (±11 jam) masih < 8 MB; cek batas gateway sebelum menaikkan lebih |

## Pertanyaan terbuka
1. Tracking sangat panjang: tetap **satu record** (usulan), atau pecah otomatis per N titik (mis. 5.000) dengan atribut sama?
2. LociMap mobile punya kode simpan/baca yang sama (fork terestria) → bug yang sama. Bawa perbaikan ke LociMap juga (di luar rencana ini)?
