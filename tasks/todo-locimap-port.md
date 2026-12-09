# Todo: Port fitur LociMap

Spec `tasks/spec-locimap-port.md` · Plan `tasks/plan-locimap-port.md`.
Verifikasi umum tiap task: `flutter test` hijau, `flutter analyze` ≤ 399 issue / 29 warning,
`grep -rniE "locimap|LociMap" lib` kosong, satu commit per task.

## P1 Kompas

- [x] **C1 Sensor & matematika** — ✅ angles, WMM2025 (semua nilai uji NOAA lolos), tilt, barometric_altitude, HeadingSource/MotionSource, `sensors_plus ^7.1.1`, `NSMotionUsageDescription`. `compass_status` + test barometer pindah ke C2 (butuh `compass_state`/controller).
  - Acceptance: `angles` (normalisasi, rata-rata melingkar), WMM2025 (deklinasi + kuat medan),
    `tilt` (pitch/roll), `barometric_altitude`, `compass_status` (ok/needsCalibration/interference/
    unavailable), antarmuka `HeadingSource`/`MotionSource`/`PressureSource` + implementasi nyata.
    `sensors_plus` ditambahkan; iOS `NSMotionUsageDescription` (teks Terestria).
  - Verify: test unit (nilai referensi NOAA WMM, 359°→1°, ambang kalibrasi/gangguan); `flutter build apk --debug`.
  - Files: `lib/services/compass/{heading_source,motion_source,wmm,wmm2025_cof,tilt,barometric_altitude,compass_status}.dart`, `lib/utils/angles.dart`, `pubspec.yaml`, `ios/Runner/Info.plist`, `test/compass/*`

- [x] **C2 Controller, posisi, format, prefs** — ✅ `FixSource {phone, emlid, phoneRtk}` + label, `rtkSourceFor(provider)`, `PositionFix.fromRtk` membawa `fixQuality`; `PositionSource.rtk()` mengikuti provider aktif. UTM memakai `toUtm` LociMap (sudah diuji, memberi band huruf) — tidak lewat `prj_projection.dart`. Test layar status/utara pindah ke C3.
  - Acceptance: `CompassController` + `CompassState` (heading magnetik/sejati, akurasi, status, tilt,
    tekanan, ketinggian); `PositionReadout` dari Phone RTK / Emlid / Phone GPS dengan aturan NA;
    `coordinate_formats` Decimal/DM/DMS/UTM (UTM via `prj_projection.dart`); `CompassPrefs`.
  - Verify: test controller dengan sumber palsu; test format; test sumber posisi (RTK streaming vs stale → GPS HP).
  - Depends: C1
  - Files: `lib/services/compass/{compass_controller,compass_state,position_readout,compass_prefs}.dart`, `lib/utils/coordinate_formats.dart`, tests

- [x] **C3 Layar Compass dari menu utama** — ✅ layar + semua widget kompas (dial, panel, readouts, banner, target picker, lock bar, clinometer, sheet) dan `compass_target` disalin sekaligus karena panel LociMap sudah memuat K4–K6; token baru `AppTheme.borderColor/primarySoft/warningSoft`. Test a11y hanya mode terang (gelap menunggu D2). Sisa C4–C6: pemasangan di peta collect/navigasi.
  - Acceptance: item **Compass** di menu; dial, kotak angka dua kolom, pilihan format & utara
    (diingat), banner kalibrasi/gangguan; warna `AppTheme` Terestria; NA berwarna sekunder.
  - Verify: test widget layar (NA, banner, ganti format); test menu entry; golden sementara terang.
  - Depends: C2
  - Files: `lib/screens/compass/compass_screen.dart`, `lib/widgets/compass/{compass_dial,compass_panel,compass_readouts,compass_status_banner}.dart`, `lib/screens/menu_screen.dart`, tests

- [x] **C4 Sheet dari peta collect & navigasi** — ✅ tombol **Compass** di layar collect dan navigasi membuka sheet; `CompassButton` dan heading-up tetap.
  - Acceptance: tombol buka kompas sebagai sheet di layar collect dan navigasi; `CompassButton` jarum
    utara peta tetap ada dan tetap berfungsi.
  - Verify: test sheet; test layar collect yang sudah ada tetap hijau.
  - Depends: C3
  - Files: `lib/widgets/compass/compass_sheet.dart`, `data_collection_screen.dart`, `navigation_screen.dart`, tests

- [x] **C5 Arah & jarak ke tujuan** — ✅ koordinat ketikan atau record (pilih record → ketuk di peta collect).
  - Acceptance: tujuan dari koordinat ketikan atau record project (garis/poligon = centroid);
    panah tujuan di dial, jarak dan azimuth tujuan; hapus tujuan.
  - Verify: test `compass_target` (bearing/jarak), test kartu tujuan.
  - Depends: C3
  - Files: `lib/services/compass/compass_target.dart`, `lib/widgets/compass/target_picker.dart`, `compass_panel.dart`, tests

- [x] **C6 Kunci azimuth/kemiringan → form, clinometer** — ✅ `CompassFormTarget` menulis ke `_formData` + simpan draft; widget kompas di-`ignore prefer_const` sampai D2.
  - Acceptance: kunci, salin, isi ke field `number`/`decimal`/`text` record yang sedang dibuat; field
    terakhir diingat per project; tab clinometer dengan kunci yang sama.
  - Verify: test lock bar, test clinometer, test isi ke form di layar collect; test aksesibilitas terang/gelap.
  - Depends: C4
  - Files: `lib/widgets/compass/{azimuth_lock_bar,clinometer_view}.dart`, `compass_panel.dart`, `compass_prefs.dart`, `data_collection_screen.dart`, tests

### Checkpoint P1 — uji user di HP

## P2 Keamanan

- [x] **S1 Token login di Keystore/Keychain** — ✅ `AuthService.secureStorage` (flutter_secure_storage 10, iOS first_unlock_this_device); token lama di prefs + `user_data` dipindah lalu dihapus; gagal baca → null (login ulang); logout/Reset App menghapus. `test/flutter_test_config.dart` memakai storage tiruan di memori.
  - Acceptance: `flutter_secure_storage` (iOS `first_unlock_this_device`); baca pertama memindahkan
    `auth_token` dan token di `user_data`, lalu keduanya dihapus dari prefs; logout & Reset App
    menghapus token; gagal baca → dianggap belum login.
  - Verify: test migrasi token (prefs lama → secure, prefs bersih), test logout/reset, test gagal baca.
  - Files: `lib/services/auth_service.dart`, `lib/services/auth_token_store.dart`, `lib/services/app_reset/app_reset_service.dart`, `pubspec.yaml`, `test/flutter_test_config.dart`, tests

- [x] **S2 Backup Android dimatikan** — ✅ manifest + `data_extraction_rules.xml`, dijaga `test/android_backup_rules_test.dart`; APK debug ter-build.
  - Acceptance: `android:allowBackup="false"` + `android:dataExtractionRules="@xml/data_extraction_rules"`
    yang mengecualikan cloud-backup dan device-transfer.
  - Verify: `flutter build apk --debug`; cek manifest hasil merge.
  - Files: `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/res/xml/data_extraction_rules.xml`

### Checkpoint P2 — update APK di atas versi lama tetap login

## P3 Dark mode

- [x] **D1 Setting Theme System/Light/Dark** — ✅ `AppSettings.themeMode` (+ getter `darkMode` lama, JSON tetap menulis `darkMode`); `SettingsService.isDark` mengikuti pilihan/kecerahan HP (`didChangePlatformBrightness`); Settings → SegmentedButton Theme.
  - Acceptance: `AppSettings.themeMode`; `darkMode` lama → Dark/Light; tanpa setting → System;
    Settings menampilkan pilihan tiga nilai; `MaterialApp.themeMode` mengikuti.
  - Verify: test model (migrasi bool), test SettingsService, test widget Settings.
  - Files: `lib/models/settings/app_settings.dart`, `lib/services/settings_service.dart`, `lib/screens/settings/settings_screen.dart`, `lib/main.dart`, tests

- [x] **D2 Token AppTheme ikut mode** — ✅ `AppTheme.darkMode` + 8 token layar jadi getter (`LightPalette` const untuk `lightTheme`); `SettingsService` mengatur `AppTheme.darkMode`; `rebuildAllElements` di main. `const` pembungkus dihapus otomatis di 51 file (skrip, tanpa perubahan lain); `lightAppBar` status bar terang di mode gelap. Test a11y kompas sekarang terang + gelap. Analyze 395.
  - Acceptance: `AppTheme.darkMode` notifier mengikuti mode efektif (termasuk System + kecerahan
    sistem); token layar jadi getter; `LightPalette` const untuk `ThemeData`; ganti mode membangun ulang
    seluruh widget tanpa kehilangan state. Kode masih terkompilasi (`const` yang rusak dihapus di file
    yang perlu saja).
  - Verify: test token terang/gelap; test ganti mode mempertahankan isian TextField.
  - Depends: D1
  - Files: `lib/theme/app_theme.dart`, `lib/main.dart`, `lib/services/settings_service.dart`, file yang gagal kompilasi karena `const`

- [x] **D3 Sweep layar collect, navigasi, peta, tracking** — ✅ dikerjakan bersama D4 (skrip + tinjau).
  - Acceptance: tidak ada `Colors.white`/`grey[..]` terang hard-coded sebagai latar/teks; tombol &
    overlay peta terbaca di dua mode; peringatan merah tetap merah di mode terang.
  - Verify: golden sementara terang/gelap (collect, navigasi, panel tracking).
  - Depends: D2
  - Files: `lib/screens/data_collection/*`, `lib/screens/navigation/*`, `lib/widgets/map/*`, `lib/widgets/collection/*`

- [x] **D4 Sweep layar project, layers, basemap, settings, notifikasi, dialog** — ✅ ±350 baris: latar putih kartu/sheet/dialog → `cardBackground` (cincin marker & lingkaran dikecualikan), abu 50–900 → `inputBackground/borderColor/textSecondary/textPrimary`, black87/54 di teks → token teks; token baru `primaryText` (hijau terang untuk teks/ikon di mode gelap) dan `inkFill` (chip/tombol terpilih). File PDF/laporan tidak disentuh.
  - Acceptance: sama dengan D3 untuk kelompok layar ini; sheet transparan tanpa drag handle nyasar.
  - Verify: golden sementara terang/gelap (detail project, layers, basemap, settings, notifikasi).
  - Depends: D2
  - Files: `lib/screens/{project,layers,basemap,settings,notifications,profile,readiness}/*`, `lib/widgets/*`

- [x] **D5 Cek akhir** — ✅ golden gelap: Settings, GPS settings, Location provider, Compass, Projects, Layers, Profile; diperbaiki: teks hijau kontras rendah, chip terpilih putih-di-atas-putih. Layar peta collect/navigasi belum bisa dirender di test (plugin peta) → dicek user di HP. `test/_tmp` dihapus.
  - Acceptance: golden semua layar utama terang/gelap dilihat; sisa warna diperbaiki; `test/_tmp` dihapus.
  - Depends: D3, D4

### Checkpoint P3 — user cek dark mode di HP

## P4 Database v9

- [x] **G0 Test SQLite sungguhan** — ✅ `sqflite_common_ffi` + `sqlite3 ^2.4.0` (dev; sqlite3 3.x tidak cocok dengan ffi 2.3.6), `test/support/sqlite_db.dart`, `test/services/db_sqlite_test.dart`.
  - Acceptance: `sqflite_common_ffi` (dev); `test/support/sqlite_db.dart` membuka DB in-memory dengan
    `_onCreate`/`_onUpgrade` asli.
  - Verify: test contoh simpan/baca `GeoData` di SQLite sungguhan.
  - Files: `pubspec.yaml`, `test/support/sqlite_db.dart`, `lib/services/database_service.dart` (hook test bila perlu)

- [x] **G1 Satu pintu GeoDataStore (skema v8)** — ✅ `lib/services/geo_data_store.dart` (`put`, `putIfUnchanged`, `update`, `deleteIds`, `deleteProject`, `clearAll`, `count`, `attributes`, `full`, `projectStats`); `DatabaseService` dan `deleteGeoDataRows` memanggilnya. Test perilaku di SQLite sungguhan (`geo_data_store_test`) lolos sebelum dan sesudah pemindahan; test penjaga `geo_data_store_guard_test`.
  - Acceptance: semua SQL `geo_data` pindah ke `GeoDataStore` (`put`, `putIfUnchanged`, `deleteIds`,
    `deleteProject`, `clearAll`, `full`, `attributes`); `DatabaseService` memanggilnya; perilaku sama.
    Test penjaga: `'geo_data'` di `lib/` hanya di pintu dan migrasi.
  - Verify: seluruh test DB yang ada hijau + test penjaga.
  - Depends: G0
  - Files: `lib/services/geo_data_store.dart`, `lib/services/database_service.dart`, tests

- [x] **G2 Skema v9 + migrasi + cadangan** ⚠️ risiko tinggi — ✅ disetujui user 2026-12-09 ("kerjakan task sisanya"). `geo_data_geometry` + view `geo_data_full`; migrasi create-copy-drop-rename di transaksi `onUpgrade` dengan cek jumlah baris; statistik dihitung saat migrasi dan setiap tulis; tulis/hapus kedua tabel dalam satu transaksi. Cadangan `geoform.db.pre-v9.bak` (+ `-wal`/`-journal` bila ada) dihapus setelah v9 terbuka dan setiap record punya koordinat terbaca; bila ada baris rusak cadangan disimpan (terhapus saat reset logout). `deleteProject` kini juga menghapus konflik sync project itu (review opsional #3). Skema v8 dibekukan di `test/support/schema_v8.dart` (dicek identik dengan kode v8 sebelum diubah). 9 test migrasi + 4 test statistik.
  - Acceptance: tabel `geo_data_geometry` 1:1 dengan statistik; `geo_data` dibangun ulang tanpa
    `points`; migrasi dalam transaksi; salinan `<db>.pre-v9.bak` dibuat sebelum upgrade dan dihapus
    setelah v9 terbuka dan semua record terbaca; instalasi baru = skema upgrade.
  - Verify: test migrasi v8→v9 (titik, garis, poligon, 20k titik, belum ter-sync, baris rusak, konflik);
    test skema instalasi baru == hasil upgrade; test statistik geometri.
  - Depends: G1
  - Files: `lib/services/database_service.dart`, `lib/services/geo_data_store.dart`, `lib/utils/geometry_stats.dart`, tests

### Checkpoint P4-A — user uji upgrade dari APK lama berisi data (WAJIB)

- [x] **G3 Daftar record & hitungan tanpa koordinat** — ✅ `loadGeoDataListChecked` membaca atribut + statistik (tanpa `points`); record daftar `pointsOmitted` tidak bisa disimpan (`StateError`) dan membaca titiknya gagal assert. Buka detail, edit, ekspor, dan konflik mengambil record penuh dulu. Koordinat rusak ditandai `pointCount = -1` → tetap dihitung "could not be opened". 6 test daftar + 1 widget test.
  - Acceptance: detail project memuat record ringkas (jumlah titik, panjang, luas tanpa `points`);
    "N record could not be opened" tetap bekerja.
  - Depends: G2
  - Files: `lib/screens/project/project_detail_screen.dart`, `lib/widgets/geo_data_list_item.dart`, `lib/services/storage_service.dart`, tests

- [x] **G4 Peta per area layar** — ✅ `ViewportRecords`: indeks semua record tanpa titik + record penuh yang kotak batasnya beririsan dengan layar (+50% tiap sisi); geser di dalam area termuat tidak membaca DB; permintaan lama yang selesai belakangan diabaikan. Collect memuat ulang setelah peta berhenti 200 ms, navigasi 300 ms; simpan/edit memanggil ulang indeks sehingga record baru langsung tampil. Cek duplikat tetap memakai semua record. `getGeoDataByIds` per 500 id. 6 test viewport + 1 test DB.
  - Acceptance: collect dan navigasi memuat record yang kotak batasnya beririsan dengan area layar
    (+margin), memuat ulang saat peta berhenti digeser; record baru/diubah langsung tampil.
  - Depends: G2
  - Files: `data_collection_screen.dart`, `navigation_screen.dart`, `geo_data_store.dart`, tests

- [ ] **G5 Versi 4.6.0** — hanya setelah user setuju rilis
  - Files: `pubspec.yaml` (baris `version:` saja)

### Checkpoint P4-B — project besar cepat, tanpa regresi peta/sync/ekspor

## Perbaikan hasil review (2026-12-09)

- [x] **R1 Tombol Compass di peta terlihat di mode gelap** — ikon `LightPalette.textPrimary` (tombol peta selalu putih); test penjaga `test/widgets/map_tool_button_colors_test.dart`.
- [x] **R2 Teks hex gelap tertinggal di kartu gelap** — ✅ `Color(0xFF1F2937/374151)` → `textPrimary`, `0xFF4B5563/6B7280` → `textSecondary`.
- [x] **R3 Teks `Colors.grey`** → ✅ `AppTheme.textSecondary` (45 tempat bersama R2). `Colors.black45` adalah scrim impor OSM, sengaja tetap. Test penjaga `test/theme/hard_coded_text_colors_test.dart`.
- [x] **R4 Token dari versi lama menang saat migrasi** — ✅ token di prefs selalu ditulis ke secure storage (hanya versi lama yang menulisnya, jadi selalu terbaru); test `a token written by an older version after a downgrade replaces the stored one` menggantikan test lama yang mengunci perilaku sebaliknya.
- [x] **R5 Sisa dark mode dari cek emulator** — ✅ peta collect: tombol kembali, pil geometri, "Ready", ikon penyedia lokasi ikut tema; akurasi pakai `successText`/`warningText` (token baru, terang di mode gelap); chip "Synced"/peringatan di kartu project; teks status hijau/oranye tua di 20+ layar. Dikembalikan ke putih: teks/ikon di atas chip berwarna dan overlay putih transparan di header hijau yang keliru diganti skrip D4 (mis. "Phone GPS", kualitas fix, banner navigasi). Status bar menu utama ikut tema (`AppTheme.statusBarStyle`); peta tetap ikon gelap. Test penjaga diperluas: `Colors.black87/54` (kecuali bertanda `// light surface`) dan teks berwarna `cardBackground`; diuji dengan mutasi.
