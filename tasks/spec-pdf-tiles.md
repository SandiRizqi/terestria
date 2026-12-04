# Spec: Basemap PDF dirender per tile sesuai zoom

> Status: **Draft — menunggu persetujuan** · Tanggal: 2026-12-04 · Branch: `main`
> Keputusan user (2026-12-04): Android **dan** iOS sekaligus; tile dibuat **saat dibutuhkan + cache**;
> basemap PDF lama **otomatis** memakai tile bila PDF aslinya masih bisa dibaca.

## 1. Objective

Basemap PDF sekarang disimpan sebagai **satu gambar overlay** untuk seluruh halaman. Untuk PDF
berhalaman besar (contoh `EBL_TPH_OM.pdf`, halaman 8 × 5 m, kebun ± 8,6 km), gambar itu dibatasi
± 6.000 px (dan ditampilkan ≤ 4.096 px) agar HP tidak kehabisan memori → ± 2 m/piksel. Di zoom
dekat peta buram dan label kecil (nomor TPH, nama jalan) hilang.

**Yang dibangun:** basemap PDF dirender **per tile slippy-map** langsung dari PDF (vektor) di HP,
pada skala yang sesuai zoom, lalu di-cache. Di zoom berapa pun hasilnya setajam PDF aslinya,
memori per tile kecil, dan tetap jalan offline (PDF ada di HP).

**Pengguna:** surveyor/collector di lapangan yang memakai peta PDF kebun sebagai basemap
(koleksi data, navigasi, peta notifikasi), sering offline, HP Android kelas menengah dan iPhone.

**Sukses berarti:**
- `EBL_TPH_OM.pdf` di zoom 19–20: teks label blok/jalan/TPH terbaca seperti saat PDF dibuka di
  PC pada skala yang sama; garis tajam (bukan kotak-kotak piksel).
- Import dan pemakaian PDF besar tidak pernah membuat app mati (Android & iOS).
- PDF A4–A0 biasa tetap bekerja; tampilan zoom jauh tidak lebih buruk dari sekarang.

## 2. Perilaku (acceptance criteria)

### 2.1 Import
- **A1** Saat import (file picker maupun unduhan Analysis Report), PDF **disalin** ke
  `<documents>/basemaps/<id>/source.pdf`. Path file picker (cache sementara) tidak lagi diandalkan.
- **A2** Overlay `overlay.png` tetap dibuat seperti sekarang (batas 6.144 px / 24 juta piksel) —
  dipakai sebagai tampilan zoom jauh dan latar saat tile belum siap.
- **A3** Basemap menyimpan info render tile: path `source.pdf`, indeks halaman (0), ukuran halaman
  (pt), dan batas geografis halaman penuh (sudah ada: `pdfMin/MaxLat/Lon`).
- **A4** Import tidak lebih lambat dari sekarang secara berarti (tidak ada pre-render tile).

### 2.2 Tampilan di peta (DataCollection, Navigation, Notification Map)
- **B1** Layer basemap PDF = **overlay (bawah) + TileLayer PDF (atas)**. Tile yang belum siap
  memperlihatkan overlay buram di bawahnya — tidak pernah kotak kosong/putih.
- **B2** Tile dirender untuk zoom `zTileMin..zTileMax`:
  - `zTileMin` = zoom terkecil di mana resolusi overlay (m/px) lebih kasar dari tile; di bawahnya
    cukup overlay (hemat render).
  - `zTileMax` = 21 (lebih dari itu: overzoom tile 21).
- **B3** Tile 256 logical px, dirender **512 × 512 px** (tajam di layar DPR 2–3).
- **B4** Hanya tile yang **beririsan** dengan halaman PDF yang dirender; tile di luar → transparan
  tanpa memanggil renderer.
- **B5** Pemetaan geografis **sama persis dengan overlay sekarang** (`OverlayImage` flutter_map:
  sudut halaman diproyeksikan ke Web Mercator lalu linear). Overlay dan tile harus berimpit
  (selisih ≤ 1 px pada zoom 20).
- **B6** Cache hit → tampil tanpa render. Miss → render di thread latar (native), simpan ke cache,
  tampilkan. Target: tile pertama tampil ≤ 1 s di emulator Pixel 6 untuk `EBL_TPH_OM.pdf`.
- **B7** Request tile yang sudah tidak terlihat (user geser/zoom cepat) **dibatalkan** sebelum
  render bila belum mulai.
- **B8** Render berjalan **satu per satu per dokumen** (renderer PDF tidak thread-safe) di thread
  latar; UI tidak pernah tersendat (tidak ada render di main thread).
- **B9** Gagal render satu tile (mis. memori) → tile itu transparan + log `W BASEMAP` sekali per
  sesi, bukan crash; overlay tetap terlihat.

### 2.3 Basemap PDF lama
- **C1** Saat basemap PDF lama dibuka: bila `source.pdf` belum ada dan `pdfPath` lama masih bisa
  dibaca → salin ke `source.pdf`, simpan info render (A3), langsung pakai tile.
- **C2** Bila PDF asli tidak bisa dibaca → tetap overlay saja, tanpa error ke user; log `I BASEMAP`.

### 2.4 Hapus & cache
- **D1** Hapus basemap PDF → hapus cache tile-nya **dan** folder `basemaps/<id>/` (sekarang folder
  tidak ikut terhapus).
- **D2** Cache tile PDF punya kunci versi render; mengubah algoritma render (naikkan versi) →
  tile lama tidak dipakai lagi.
- **D3** Halaman Cache management menampilkan ukuran cache tile PDF per basemap dan bisa
  menghapusnya (tile akan dirender ulang saat dibutuhkan).

### 2.5 Platform
- **E1 Android:** renderer native di `MainActivity.kt` (`PdfRenderer` + `Matrix` skala/translasi
  untuk sub-area halaman) → PNG bytes.
- **E2 iOS:** renderer native di `AppDelegate.swift` (`CGPDFDocument`/`CGPDFPage` digambar ke
  `CGContext` 512 × 512 dengan transform sub-area) → PNG bytes. Channel dan kontrak sama dengan
  Android.
- **E3** Kontrak channel `io.github.sandirizqi.terestria/pdf_tiles` (baru):
  - `open(path) → {docId, pageCount, pages:[{widthPts, heightPts}]}`
  - `renderTile(docId, page, left, top, width, height, sizePx) → Uint8List PNG` — area dalam
    **pt halaman, origin kiri-atas**.
  - `close(docId)`.
  Error: `PlatformException` dengan kode `FILE_NOT_FOUND`, `OUT_OF_MEMORY`, `RENDER_ERROR`,
  `INVALID_PAGE`.
- **E4** Dokumen dibuka sekali per basemap aktif dan ditutup saat basemap diganti/peta ditutup.

## 3. Tech stack & batasan

- Flutter (Dart 3), `flutter_map` 7.x (`TileProvider` + cancel loading), `sqflite` lewat
  `TileCacheSqliteService` (pola `RoadTileProvider`).
- Android: `android.graphics.pdf.PdfRenderer` (API 21+, minSdk app 24), Kotlin.
- iOS: CoreGraphics `CGPDFDocument` (tanpa dependensi baru), Swift.
- **Tidak** menambah dependensi pub/Gradle/CocoaPods baru.
- Plugin `printing` tetap dipakai hanya untuk overlay di iOS (seperti sekarang).

## 4. Commands

```
Test (semua):        C:\flutter\bin\flutter test
Test (fitur):        C:\flutter\bin\flutter test test/services/basemap/
Analyze:             C:\flutter\bin\flutter analyze
Build debug Android: C:\flutter\bin\flutter build apk --debug
Pasang ke emulator:  adb install -r build\app\outputs\flutter-apk\app-debug.apk
Build rilis:         C:\flutter\bin\flutter build appbundle --release
iOS (Mac, user):     flutter build ios --release   /  flutter run -d <iphone>
```

## 5. Struktur proyek (rencana)

```
lib/services/basemap/
  pdf_tile_math.dart          # murni: tile z/x/y → area halaman (pt), Mercator, zTileMin/zTileMax, irisan
  pdf_tile_renderer.dart      # klien channel pdf_tiles (open/renderTile/close) + antrean & pembatalan
  pdf_tile_provider.dart      # TileProvider: cache SQLite → renderer → PNG
  pdf_source_store.dart       # salin source.pdf, migrasi basemap lama (C1/C2), hapus folder (D1)
lib/widgets/map/basemap_layers.dart   # overlay + TileLayer PDF
lib/models/basemap_model.dart         # field info render (path source, halaman, ukuran pt)
android/app/src/main/kotlin/.../PdfTilesPlugin.kt   # renderer Android (didaftarkan di MainActivity)
ios/Runner/PdfTilesPlugin.swift                     # renderer iOS (didaftarkan di AppDelegate)
test/services/basemap/
  pdf_tile_math_test.dart
  pdf_tile_provider_test.dart   # renderer & cache palsu
  pdf_source_store_test.dart
```

## 6. Code style

Ikuti pola yang ada: komentar Bahasa Indonesia, teks UI & pesan ke user dalam **English**,
log lewat `logInfo/logWarn/logError(tag: 'BASEMAP')`, logika murni dipisah agar teruji.

```dart
/// Area halaman PDF (pt, origin kiri-atas) yang ditutup tile z/x/y, atau null
/// bila tile tidak beririsan dengan halaman. Pemetaan linear di Web Mercator,
/// sama dengan OverlayImage flutter_map (B5).
PageRect? pageRectForTile(int z, int x, int y, PdfPageGeo page) { ... }
```

## 7. Testing strategy

- **Unit (mayoritas):** `pdf_tile_math` — tile di tengah/tepi/luar halaman, konsistensi dengan
  posisi overlay (B5) pada beberapa zoom, `zTileMin` untuk A4 vs halaman 8 × 5 m.
- **Provider dengan renderer palsu:** cache hit tidak memanggil renderer; miss memanggil sekali
  lalu menyimpan; tile di luar halaman tidak memanggil renderer; error renderer → tile transparan
  tanpa exception; pembatalan sebelum render tidak memanggil renderer.
- **Source store:** salin saat import, migrasi C1/C2, hapus folder D1 (direktori sementara).
- **Native:** tidak ada test otomatis; diuji manual:
  - Android (saya, emulator Pixel 6): import `EBL_TPH_OM.pdf`, zoom 14→21, geser cepat, offline,
    ganti basemap, hapus; pantau logcat (tidak ada crash/ANR) dan memori.
  - iOS (user, Mac + iPhone/simulator): langkah sama.
- Semua test lama tetap hijau; `flutter analyze` tidak memburuk.

## 8. Boundaries

- **Always:** render native di thread latar; batas ukuran bitmap per tile; tutup resource PDF di
  `finally`; test hijau sebelum commit; satu commit per task.
- **Ask first:** dependensi baru; mengubah format penyimpanan basemap di luar penambahan field;
  menghapus jalur overlay lama; push ke `main` / rilis.
- **Never:** render di main thread; menyalin bitmap penuh halaman ke Dart; menghapus PDF/basemap
  user tanpa aksi user; mengubah tampilan basemap TMS/online.

## 9. Success criteria (cek akhir)

1. `EBL_TPH_OM.pdf` (Android emulator & HP user, iOS di Mac user): zoom 19–20 label terbaca, tidak
   ada crash, overlay & tile berimpit.
2. PDF A4/A1 lama dan baru: tampil benar di 3 layar peta, zoom jauh & dekat.
3. Offline (mode pesawat): tile yang belum di-cache tetap dirender dari PDF.
4. Hapus basemap → cache & folder hilang; Cache management menampilkan & bisa menghapus cache tile.
5. Basemap PDF lama dengan PDF asli masih ada → otomatis tajam; tanpa PDF asli → tetap overlay.
6. `flutter test` & `flutter analyze` bersih; build appbundle & build iOS sukses.

## 10. Open questions (default bila tidak dijawab)

1. `zTileMax` = 21? (default: **21**)
2. Batas ukuran cache tile PDF per basemap? (default: **tanpa batas**, bisa dihapus manual di
   Cache management)
3. Halaman selain halaman 1 (PDF multi-halaman)? (default: **hanya halaman 1**, seperti sekarang)
