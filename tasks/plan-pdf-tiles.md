# Implementation Plan: Basemap PDF dirender per tile

Status: **DRAFT — menunggu review** · Tanggal: 2026-12-04 · Branch: `main` · Spec: [spec-pdf-tiles.md](spec-pdf-tiles.md)

## Overview

Basemap PDF ditampilkan sebagai overlay (lapisan bawah) + `TileLayer` yang tile-nya dirender
native dari `source.pdf` sesuai zoom, di-cache di SQLite. Android dulu sampai bisa diuji ujung ke
ujung di emulator, lalu basemap lama, pembersihan, ketahanan, dan terakhir renderer iOS dengan
kontrak channel yang sama.

## Architecture Decisions

- **Channel baru `io.github.sandirizqi.terestria/pdf_tiles`** (`open`/`renderTile`/`close`),
  plugin terpisah `PdfTilesPlugin.kt` / `PdfTilesPlugin.swift` (pola `RoutingPlugin`,
  `DeviceHealthPlugin`); channel lama `.../python` (`pdfToImage` untuk overlay) tidak diubah.
- **Satu thread render per dokumen** (Android: single-thread executor; iOS: serial
  `DispatchQueue`): `PdfRenderer` tidak thread-safe dan hanya boleh satu halaman terbuka.
- **Pemetaan geografis = OverlayImage** (sudut halaman → Web Mercator → linear) agar tile dan
  overlay berimpit; seluruh matematika di modul murni `pdf_tile_math.dart` (teruji).
- **Cache lewat `TileCacheSqliteService`** dengan basemapId `pdftile_<id>_v<versi>` → versi render
  naik = cache baru (D2) tanpa migrasi.
- **Pembatalan** lewat `TileProvider.supportsCancelLoading` (flutter_map 7.0.2): request dibuang
  dari antrean Dart sebelum dikirim ke native.
- **Layer**: `buildBasemapLayers` mengembalikan `[fallback, overlay, TileLayer PDF]` untuk basemap
  PDF yang punya info render; 4 layar peta (DataCollection, Navigation, Notification Map,
  Geometry Editor) otomatis ikut karena memakai fungsi ini.
- **Basemap model**: tambah `pdfSourcePath`, `pdfPageWidthPts`, `pdfPageHeightPts` (nullable,
  JSON kompatibel mundur).

## Dependency graph

```
T1 pdf_tile_math (murni)
 └── T2 renderer Android + klien Dart (channel, antrean, batal)
      └── T3 import menyimpan source.pdf + info halaman (model)
           └── T4 PdfTileProvider + layer peta  ── Checkpoint A (emulator: tajam, tidak crash)
                ├── T5 migrasi basemap PDF lama
                ├── T6 hapus folder + versi cache + Cache management
                └── T7 ketahanan & lifecycle (zTileMin, error sekali log, tutup dokumen)
                     └── Checkpoint B (Android lengkap)
                          └── T8 renderer iOS (kontrak sama) ── Checkpoint C (user, Mac)
```

## Task List

### Phase 1 — Jalur Android ujung ke ujung

**T1: Matematika tile ↔ halaman PDF** (S)
- Fungsi murni: tile z/x/y → area halaman (pt, origin kiri-atas) atau null bila tidak beririsan;
  `zTileMin` dari resolusi overlay; `zTileMax` = 21.
- Acceptance: tile di tengah/tepi/luar halaman benar; posisi sama dengan OverlayImage (≤ 1 px di
  z20) untuk batas `EBL_TPH_OM.pdf`; `zTileMin` A4 < halaman 8 × 5 m.
- Verify: `flutter test test/services/basemap/pdf_tile_math_test.dart`
- Files: `lib/services/basemap/pdf_tile_math.dart`, test-nya.

**T2: Renderer tile Android + klien Dart** (M)
- `PdfTilesPlugin.kt` (didaftarkan di `MainActivity`): `open`, `renderTile` (512 px,
  `Matrix` skala+translasi, `OutOfMemoryError` → error `OUT_OF_MEMORY`), `close`; executor
  satu thread per dokumen; resource ditutup di `finally`.
- `pdf_tile_renderer.dart`: open/render/close lewat channel, antrean serial per dokumen,
  pembatalan request yang belum dikirim.
- Acceptance: test klien dengan channel palsu (urutan serial, batal tidak memanggil native,
  error → exception bertipe); build debug Android sukses.
- Verify: `flutter test test/services/basemap/pdf_tile_renderer_test.dart`; `flutter build apk --debug`.
- Files: `PdfTilesPlugin.kt`, `MainActivity.kt`, `pdf_tile_renderer.dart`, test-nya.

**T3: Import menyimpan `source.pdf` + info halaman** (S)
- Importer menyalin PDF ke `basemaps/<id>/source.pdf` dan mengisi `pdfSourcePath`,
  `pdfPageWidthPts/HeightPts` (dari MediaBox yang sudah dibaca). Field baru di model + JSON.
- Acceptance: test importer/store: file tersalin, field terisi; JSON lama tanpa field tetap terbaca.
- Verify: `flutter test test/services/pdf/ test/services/basemap/pdf_source_store_test.dart`
- Files: `basemap_model.dart`, `pdf_basemap_importer.dart`, `pdf_source_store.dart`, test-nya.

**T4: `PdfTileProvider` + layer peta** (M)
- Provider: cache hit → tampil; miss → renderer → simpan cache → tampil; tile di luar halaman →
  transparan tanpa render; error → transparan. `buildBasemapLayers`: overlay + TileLayer
  (`tileSize` 256, `maxNativeZoom` 21, `minZoom` = `zTileMin`).
- Acceptance: test provider dengan renderer & cache palsu (hit/miss/luar/error/batal); test
  `basemap_layers` (urutan layer, tanpa info render → overlay saja seperti sekarang).
- Verify: `flutter test`; emulator: import `EBL_TPH_OM.pdf` → zoom 19–20 label terbaca.
- Files: `pdf_tile_provider.dart`, `basemap_layers.dart`, test-nya.

### Checkpoint A — Android ujung ke ujung (review dengan user)
- [ ] Semua test hijau, analyze tidak memburuk.
- [ ] Emulator: `EBL_TPH_OM.pdf` tajam di z19–20, overlay & tile berimpit, geser/zoom cepat tanpa
  crash/ANR, mode pesawat tetap jalan. Screenshot sebelum/sesudah ke user.

### Phase 2 — Kelengkapan Android

**T5: Migrasi basemap PDF lama** (S)
- Saat basemap PDF tanpa `pdfSourcePath` disiapkan: `pdfPath` lama terbaca → salin ke
  `source.pdf`, baca ukuran halaman, simpan → tile; tidak terbaca → overlay saja + log info.
- Acceptance: test store (ada/tidak ada PDF lama); dipanggil dari `PdfOverlayController`.
- Files: `pdf_source_store.dart`, `pdf_overlay_controller.dart`, test-nya.

**T6: Hapus & cache** (S)
- Hapus basemap PDF → hapus cache `pdftile_*` + folder `basemaps/<id>/`. Cache management
  menampilkan & bisa menghapus cache tile PDF. Versi render di kunci cache.
- Acceptance: test hapus (folder & cache hilang); tampil di Cache management (cek emulator).
- Files: `basemap_service.dart`, `pdf_source_store.dart`, `cache_management_screen.dart`,
  `tile_cache_sqlite_service.dart` (bila perlu), test-nya.

**T7: Ketahanan & lifecycle** (S)
- Dokumen ditutup saat basemap diganti/peta ditutup; error render dicatat sekali per sesi;
  `zTileMin` dipakai (tidak render di zoom jauh); log ringkas `BASEMAP` (dokumen dibuka, tile
  gagal).
- Acceptance: test renderer/provider (close dipanggil, log sekali); emulator: ganti basemap
  berulang, keluar-masuk peta, profil memori stabil.
- Files: `pdf_tile_renderer.dart`, `pdf_tile_provider.dart`, `basemap_layers.dart` / controller.

### Checkpoint B — Android lengkap
- [ ] Success criteria spec §9 no. 1 (Android), 2, 3, 4, 5 terbukti di emulator.
- [ ] `flutter test`, `flutter analyze`, `flutter build appbundle --release` sukses.

### Phase 3 — iOS

**T8: Renderer tile iOS** (M)
- `PdfTilesPlugin.swift` (didaftarkan di `AppDelegate`): `CGPDFDocument`, serial
  `DispatchQueue` per dokumen, gambar sub-area ke `CGContext` 512 × 512 (flip y), PNG; error
  dengan kode yang sama. Tambahkan file ke target Runner (`project.pbxproj`).
- Acceptance: kontrak identik dengan Android (dokumentasi di plugin); Dart tidak berubah.
- Verify: **user di Mac**: `flutter build ios`, jalankan, import `EBL_TPH_OM.pdf`, zoom 19–20.
- Files: `ios/Runner/PdfTilesPlugin.swift`, `AppDelegate.swift`, `Runner.xcodeproj/project.pbxproj`.

### Checkpoint C — Selesai
- [ ] User: iOS lulus langkah uji spec §7.
- [ ] Push + rilis atas izin user.

## Risks and Mitigations

| Risk | Impact | Mitigation |
|------|--------|------------|
| Render satu tile lambat untuk halaman vektor sangat padat (renderer mem-parse seluruh halaman tiap tile) | Med | Ukur di T4 (target ≤ 1 s); bila lambat: tile 512 → mencakup 2×2 tile 256 sekaligus, atau naikkan `zTileMin` |
| `PdfRenderer` menolak beberapa PDF (terenkripsi/fitur tak didukung) | Med | Error per tile → transparan, overlay tetap terlihat; log sekali |
| Posisi tile bergeser dari overlay (proyeksi) | Med | T1 menguji kesamaan dengan OverlayImage; cek visual di Checkpoint A |
| Edit `project.pbxproj` tanpa Mac | Med | Perubahan minimal & mengikuti pola file Swift lain; user build di Mac di Checkpoint C |
| Cache tile membesar | Low | Bisa dihapus di Cache management (D3); batas ukuran = open question |

## Open Questions (default bila tidak dijawab)
- `zTileMax` 21 · cache tanpa batas · hanya halaman 1 (spec §10).
