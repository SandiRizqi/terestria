# Todo: Basemap PDF per tile

Plan: [plan-pdf-tiles.md](plan-pdf-tiles.md) · Spec: [spec-pdf-tiles.md](spec-pdf-tiles.md).
Satu task = satu commit. Setelah selesai: tandai `[x]` dan tulis ringkasan hasil + jumlah test.

## Phase 1 — Android ujung ke ujung
- [x] T1: Matematika tile ↔ halaman PDF (`pdf_tile_math.dart`) + test — 8 test; posisi tile = OverlayImage (≤ 1 px di z15–20), `tileMinZoom` dari resolusi overlay
- [x] T2: Renderer tile Android (`PdfTilesPlugin.kt`) + klien Dart (`pdf_tile_renderer.dart`, antrean, batal) + test — 7 test klien; plugin: satu thread per dokumen, bitmap 512 dipakai ulang, OOM → `OUT_OF_MEMORY`; build debug sukses (uji render nyata di T4)
- [x] T3: Import menyimpan `source.pdf` + info halaman di model + test — `PdfSourceStore` (salin atomik), field `pdfSourcePath`/`pdfPageWidthPts`/`pdfPageHeightPts` + `hasPdfTileSource`; 8 test baru; suite 1.225 lulus
- [x] T4: `PdfTileProvider` + overlay & TileLayer di `buildBasemapLayers` + test — `PdfTileSource` (cache → render → simpan; gagal/batal/di luar halaman = transparan tanpa cache) + registri `PdfTileSources` (maks 2 PDF terbuka); TileLayer `pdf-tiles-<id>` mulai `tileMinZoom` (overlay 4096 px) s/d native z21; 17 test baru; suite 1.242 lulus
- [x] **Checkpoint A**: emulator — `EBL_TPH_OM.pdf` tajam z19–20, berimpit, tanpa crash, offline; review user — impor ulang "EBL_tiles": label TPH tajam di zoom dekat (EBL lama di posisi sama buram), cache `tiles_pdftile_<id>_v1.db` terisi, tanpa crash. Offline tidak diuji terpisah (tile dari PDF lokal, tanpa jaringan). Review user menyusul.

## Phase 2 — Kelengkapan Android
- [x] T5: Migrasi basemap PDF lama (salin PDF asli bila masih ada; bila tidak, overlay saja) — `PdfSourceStore.migrate` (salin `pdfPath` lama, baca ukuran halaman lewat renderer native, simpan; gagal → overlay saja, tidak dicoba ulang dalam sesi); `PdfOverlayController` memigrasi setelah overlay siap → `PdfOverlaySpec.tileBasemap`; 10 test baru; suite 1.252 lulus; emulator: "EBL" lama → "kini memakai tile tajam"
- [x] T6: Hapus basemap → cache tile + folder hilang; versi cache; Cache management — hapus basemap PDF (`BasemapService.deleteBasemap`, semua pemanggil) → tutup PDF, hapus `tiles_pdftile_<id>_*` (semua versi, -wal/-shm) + folder `basemaps/<id>/` (id yang bisa keluar folder ditolak); Clear All TMS tidak menyentuh tile PDF; Cache management menampilkan & menghapus tile PDF per basemap; 11 test baru; suite 1.262 lulus; emulator: hapus EBL_tiles → folder & cache hilang, basemap lain utuh
- [ ] T7: Ketahanan & lifecycle (tutup dokumen, log error sekali, `zTileMin`)
- [ ] **Checkpoint B**: spec §9 (Android) terbukti; test/analyze/appbundle sukses

## Phase 3 — iOS
- [ ] T8: Renderer tile iOS (`PdfTilesPlugin.swift`, `AppDelegate`, `project.pbxproj`)
- [ ] **Checkpoint C**: (User, Mac) uji iOS; push + rilis atas izin
