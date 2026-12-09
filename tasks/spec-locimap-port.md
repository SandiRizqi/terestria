# Spec: Port fitur LociMap ke Terestria (kompas, keamanan, dark mode, database besar)

> Status: **disetujui** · 2026-12-09 · semua usulan di Open Questions disetujui user (lihat §10).
> Repo: **terestria** (Flutter, Android + iOS), branch `main`.
> Sumber: `D:\Developments\locimap\mobile`. LociMap adalah salinan Terestria per 2026-11-02 (M1 `04c805b`),
> tanpa riwayat git bersama. Port = salin lalu sesuaikan, bukan cherry-pick.
> File ini sengaja di `tasks/`, bukan `SPEC.md` root: `SPEC.md` masih spec Phone RTK dan dirujuk oleh
> komentar di kode (`ntrip_sourcetable.dart`, `RawGnssPlugin.kt`, dll).

## 1. Objective

Membawa empat perbaikan LociMap yang **tidak bergantung pada backend LociMap** ke Terestria:

| ID | Modul | Sumber LociMap | Nilai untuk user Terestria |
|---|---|---|---|
| P1 | Kompas lapangan | `f8da622`…`9af061c`, `tasks/spec-compass.md` | Membidik dan mencatat azimuth, menuju titik tanpa rute, cek kualitas GPS, ukur lereng, tanpa app lain |
| P2 | Keamanan data di HP | `eb8d35a`, `0faf3fc` | Token login tidak terbaca dari backup atau HP yang di-root |
| P3 | Dark mode penuh | M16 `9489c10`, `b3727ed`, `2799646` + fix `f710d1d`, `cc5267c`, `2a4c50a`, `7184caf`, `ccf5634` | Dark mode yang benar-benar gelap, plus pilihan System/Light/Dark |
| P4 | Database untuk record besar | `e6a3311`, `f23fc82`, `4de1e77`, `c80face`, `18b45a3`, `tasks/plan-geometry.md` | Daftar record dan peta tetap cepat pada project dengan tracking panjang |

Di luar cakupan: fitur yang butuh endpoint baru di gis-backend (sync tim, Needs fixing, riwayat record,
versi form, hapus akun, dll), branding LociMap, workspace, paket/pembayaran.

**Sukses bila:**
- Keempat modul berjalan di HP Android nyata (dan P1–P3 lolos test widget untuk iOS).
- Tidak ada fitur Terestria yang hilang atau berubah perilaku di luar yang ditulis di spec ini.
- Sync dengan gis-backend tidak berubah: payload dan response sama persis.
- `flutter test` hijau; `flutter analyze` tidak memburuk dari baseline (399 issue, 29 warning).

## 2. Keadaan Terestria sekarang (dicek 2026-12-09)

| Bagian | Terestria | LociMap |
|---|---|---|
| Versi app | `4.5.1+48` | `1.1.3+13` (penomoran sendiri, tidak dibandingkan) |
| Kompas | Hanya `CompassButton` (jarum utara peta) di `lib/widgets/map/compass_button.dart`; heading dari `flutter_compass ^0.8.0` untuk marker. `tasks/plan-compass.md` A2–B2 (heading-up peta) belum dikerjakan, **terpisah dari spec ini**. | Layar + sheet kompas, 12 file service + 8 widget, ±2.600 baris |
| Sensor | Tidak ada `sensors_plus` | `sensors_plus ^7.1.1` |
| Token login | SharedPreferences: `auth_token` **dan** di dalam JSON `user_data` (`auth_service.dart:16,15`) | `flutter_secure_storage ^10.3.4`, dipindah otomatis saat baca pertama |
| Backup Android | `allowBackup` tidak diset (bawaan **true**) | `allowBackup="false"` + `data_extraction_rules.xml` |
| iOS ATS | `NSAllowsArbitraryLoads = true` | Diganti `NSAllowsLocalNetworking` |
| Penyimpanan rahasia lain | NTRIP password via `KeystoreSecretStore` sendiri (Android Keystore, channel `rawgnss`) | – |
| Dark mode | Saklar bool `darkMode`; `ThemeData darkTheme` ada, tetapi 20 token `AppTheme` (`primaryGreen`, `textPrimary`, `cardBackground`, …) adalah `static const` warna terang. Dipakai di 77 file; 79 pemakaian di dalam `const`. | Token jadi getter yang ikut mode; `ThemeMode` System/Light/Dark; `rebuildAllElements` saat ganti |
| Database | DB v8. `geo_data.points` satu sel JSON. Sudah ada `LargeColumnReader`, `GeoDataAttributes`, `loadGeoDataChecked` (hasil backport sebelumnya). String `'geo_data'` hanya di `database_service.dart` (11×). | DB v13: tabel `geo_data_geometry` 1:1, `GeoDataStore` satu pintu, daftar tanpa koordinat, peta per area layar |
| Test DB | Tidak ada SQLite sungguhan | `sqflite_common_ffi` (dev) |

## 3. Kebutuhan per modul

### P1 Kompas lapangan

Ikuti `locimap/tasks/spec-compass.md` (K1–K6) dengan penyesuaian berikut.

- **Tempat buka:** item **Compass** di menu utama (layar penuh), dan tombol kompas sebagai sheet di
  layar collect dan navigasi. Tombol jarum utara peta yang sudah ada **tetap**.
- **K1 Sensor:**
  - heading + akurasi, status `ok / needsCalibration / interference / unavailable`;
  - utara sejati dari WMM2025 (Dart murni, koefisien resmi NOAA, berlaku 2025–2029);
  - gangguan magnet dari magnetometer (selisih > 25% dari medan WMM);
  - kemiringan (pitch/roll) dari accelerometer;
  - barometer: tekanan hPa dan ketinggian barometrik yang dikoreksi ke GPS;
  - semua sumber di belakang antarmuka supaya bisa dipalsukan di test.
- **K2 Posisi:** sumber mengikuti Location Provider Terestria:
  - **Phone RTK** (`rawGnss`) bila streaming → label "Phone RTK" + kualitas fix (FIX/FLOAT/…);
  - **Emlid** bila streaming → label "Emlid";
  - selain itu GPS HP → label "Phone GPS".
  - Format koordinat Decimal / DM / DMS / UTM; UTM memakai `prj_projection.dart` yang sudah ada.
- **K3 Tampilan:** dial, kotak angka dua kolom, pilihan format dan utara (diingat), banner kalibrasi.
  Gaya `AppTheme` Terestria (hijau), terang dan gelap.
- **K4 Arah ke tujuan:** koordinat ketikan atau record project (titik; garis/poligon = centroid).
- **K5 Kunci azimuth:** kunci, salin, atau isi ke field angka/teks di form record yang sedang dibuat.
  Field terakhir diingat per project.
- **K6 Clinometer:** tab kemiringan, bisa dikunci dan diisi ke form seperti azimuth.
- **Aturan angka:** nilai yang tidak tersedia atau tidak valid ditulis **NA**, bukan 0 atau kosong.
- **Izin:** iOS `NSMotionUsageDescription` (barometer). Android tidak butuh izin baru.
- **Dependency baru:** `sensors_plus` (versi dicek saat build; LociMap `^7.1.1`).

### P2 Keamanan data di HP

- **Token login:**
  - disimpan di `flutter_secure_storage` (Android Keystore; iOS Keychain `first_unlock_this_device`);
  - baca pertama setelah update memindahkan token lama, lalu menghapus **kedua** salinan di prefs
    (`auth_token` dan field token di `user_data`);
  - logout dan Reset App menghapusnya;
  - bila secure storage gagal dibaca, user diminta login ulang (bukan crash, bukan data hilang).
- **Backup Android:** `allowBackup="false"` + `data_extraction_rules.xml` yang mengecualikan semua
  domain dari cloud backup dan device transfer.
  - Akibat: data yang belum ter-sync tidak ikut pindah ke HP baru lewat Google backup. Ini sejalan
    dengan peringatan backup yang sudah ada di app (data harus di-sync atau diekspor).
- **iOS ATS:** lihat Open Question 1.
- **NTRIP password** tetap di `KeystoreSecretStore` yang sudah ada (tidak dipindah).

### P3 Dark mode penuh

- **Setting Theme:** pilihan **System / Light / Dark** di Settings (menggantikan saklar).
  `darkMode` lama dibaca sebagai `Dark`/`Light` supaya pilihan user tidak berubah; user baru → System.
- **Token `AppTheme` ikut mode:** token layar (`textPrimary`, `textSecondary`, `cardBackground`,
  `scaffoldBackground`, `inputBackground`, …) menjadi getter yang memilih warna terang atau gelap.
  Warna data peta (`pointColor`, `lineColor`, `polygonColor`) dan warna merek tetap sama di dua mode
  kecuali bila tidak terbaca.
- **Palet gelap:** memakai nilai `_dark*` yang sudah ada di `darkTheme` (`#111827`, `#1F2937`,
  `#374151`, `#9CA3AF`) + hijau yang dicerahkan untuk teks/ikon di atas latar gelap. Tidak memakai
  palet teal LociMap.
- **Ganti mode tanpa kehilangan state:** seluruh widget dibangun ulang (`rebuildAllElements`), form
  yang sedang diisi dan sesi tracking tidak hilang.
- **Bersihkan warna terang hard-coded** (`Colors.white`, `Colors.grey[100]`, dll) di layar dan dialog;
  overlay/tombol peta tetap terbaca di dua mode; peringatan tetap merah di mode terang.
- **Di luar cakupan:** warna di dalam PDF laporan dan watermark foto (tetap seperti sekarang).

### P4 Database untuk record besar (DB v9)

Ikuti `locimap/tasks/plan-geometry.md` (D1–D7), disesuaikan dengan Terestria v8 → **v9**.

- **Test SQLite sungguhan** (`sqflite_common_ffi`, dev dependency) sebelum menyentuh skema.
- **Satu pintu `GeoDataStore`:** semua tulis/hapus/baca `geo_data` lewat satu modul, bisa dipakai di
  transaksi. Test penjaga: string `'geo_data'` dan `'geo_data_geometry'` di `lib/` hanya muncul di
  file pintu dan migrasi.
- **Tabel `geo_data_geometry` 1:1:** `geoDataId PK, points TEXT, pointCount, minLat, minLng, maxLat,
  maxLng, lengthMeters, areaSqMeters`. Statistik dihitung saat tulis.
- **Migrasi v8 → v9:** bangun ulang `geo_data` tanpa kolom `points` (create-copy-drop-rename, bukan
  `DROP COLUMN`) di dalam transaksi `onUpgrade`; baris rusak tetap ikut pindah.
- **Salinan cadangan:** file DB disalin ke `<nama>.pre-v9.bak` sebelum upgrade, dihapus setelah v9
  terbuka dan semua record terbaca.
- **Pemakai:**
  - daftar record di detail project dan hitungan memakai record ringkas (tanpa koordinat, dengan
    jumlah titik, panjang, luas);
  - peta collect dan navigasi memuat record di area layar saja (kotak batas);
  - sync, ekspor, edit geometri, backup tetap memakai record penuh.
- **Tidak berubah:** model `GeoData` tetap membawa `points`; format sync dan API gis-backend sama.

## 4. Urutan build

```
P1 Kompas ──────────────┐
P2 Keamanan ────────────┤  (saling bebas; dikerjakan berurutan P1 → P2 → P3 → P4)
P3 Dark mode ───────────┤  P1 dibangun sudah memakai token yang aman untuk P3
P4 DB v9 ───────────────┘  T0 test FFI → T1 GeoDataStore (skema tetap) → T2 migrasi → T3/T4 pemakai
```

Checkpoint user setelah setiap modul (uji di HP nyata). **P4 tidak dirilis** sebelum uji upgrade dari
APK versi sekarang yang berisi data nyata (titik, garis, poligon, tracking panjang, record belum
ter-sync, konflik sync).

## 5. Commands

```
flutter test                      # semua test (sekarang 1.362)
flutter analyze                   # baseline 399 issue / 29 warning
flutter build apk --debug
flutter install --debug           # ke HP tersambung
```

Cek tampilan terang/gelap: test golden sementara di `test/_tmp` (720×1600 dan 1600×720, dpr 2),
dilihat lalu dihapus.

## 6. Struktur proyek (baru)

```
lib/services/compass/        sensor, WMM, posisi, target, prefs (P1)
lib/widgets/compass/         dial, panel, sheet, readouts, lock bar, clinometer (P1)
lib/screens/compass/         layar kompas dari menu (P1)
lib/utils/coordinate_formats.dart, angles.dart   (P1; cek dulu helper yang sudah ada)
lib/services/geo_data_store.dart                 (P4)
lib/utils/geometry_stats.dart                    (P4)
android/app/src/main/res/xml/data_extraction_rules.xml   (P2)
test/compass/, test/services/db_v9_migration_test.dart, test/support/sqlite_db.dart
```

## 7. Gaya kode

Ikuti kode Terestria: komentar Bahasa Indonesia, teks UI **Bahasa Inggris**, helper murni + test unit,
service di belakang antarmuka untuk dipalsukan. Kode LociMap disalin lalu nama/branding/warna diganti
ke Terestria (`AppTheme`, `template_parts.dart`).

## 8. Testing

- Unit: WMM (nilai referensi NOAA), sudut, format koordinat, tilt, barometer, target, migrasi token,
  `ThemeMode` dari setting lama, statistik geometri, migrasi v8→v9 (termasuk baris rusak dan record
  besar), test penjaga satu pintu.
- Widget: kompas (terang/gelap, NA, banner kalibrasi, lock → form), Settings Theme, layar utama dalam
  mode gelap (golden sementara).
- Manual (user): kompas vs kompas fisik/app lain, dark mode di layar-layar utama, upgrade DB di HP.

## 9. Boundaries

- **Selalu:** test dulu (RED → GREEN), satu commit per task, stage file eksplisit, `git add -f` untuk
  `tasks/*.md`, commit diakhiri `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- **Tanya dulu:** rilis P4 ke user; perubahan iOS ATS; menaikkan versi app; mengubah format sync.
- **Jangan:** sentuh `lib/config/api_config.dart`, stash "temporary api_config changes", atau perubahan
  lokal `pubspec.yaml`/repo LociMap; push tanpa diminta; menyalin branding, lisensi, atau kode yang
  memanggil API LociMap.

## 10. Keputusan (disetujui user 2026-12-09)

1. **iOS ATS tidak diubah.** `NSAllowsArbitraryLoads` tetap, supaya basemap TMS/WMS `http://` tetap
   tampil di iPhone. P2 hanya token + backup Android.
2. **Backup Android dimatikan** (`allowBackup="false"` + `data_extraction_rules.xml`).
3. **Default Theme user baru: System.** User lama tetap Light/Dark sesuai saklar sebelumnya.
4. **Kompas lengkap K1–K6**, termasuk barometer dan clinometer.
5. **Versi app naik ke `4.6.0`** saat rilis P4 (nomor build tetap naik +1).
