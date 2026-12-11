# SPEC — Location Provider "Phone RTK" (Raw GNSS + InaCORS)

> Status: **draft, menunggu persetujuan user** · Tanggal: 2026-12-08
> Repo: **terestria** (Flutter, package `geoform_app`, Android) + **gis-backend** (Django, untuk Fase 3).
> Spec sebelumnya (Form & Aturan Project) diarsip di `tasks/spec-form-rules.md`.

## 1. Objective

**Siapa:** surveyor yang mengambil data di HP Android tanpa receiver RTK eksternal.

**Masalah sekarang:**
- Provider **Phone** memakai posisi jadi dari Android (`geolocator`). Akurasinya 1–5 m di area terbuka, dan lebih buruk lagi di bawah kanopi.
- Provider **Emlid** akurat, tetapi butuh receiver eksternal.
- Developer option *Force full GNSS measurements* tidak berpengaruh ke app, karena app tidak membaca data mentah GNSS.

**Yang dibangun:** provider ketiga, **Phone RTK** (`LocationProvider.rawGnss`).
1. **Cek kemampuan HP.** Provider bisa dipilih hanya bila HP mengirim *carrier phase* (ADR). Bila tidak, app menolak dan menjelaskan alasannya: HP tidak mendukung, Android terlalu lama, atau L1 saja.
2. **Rekam data mentah GNSS.** Selama provider aktif, `GnssMeasurement` dan navigation message direkam per sesi ke file RINEX di HP, lengkap dengan full tracking (Android 12+).
3. **RTK real-time saat online.**
   - NTRIP client mengambil koreksi RTCM3 dari caster (InaCORS, atau caster lain yang dikonfigurasi).
   - RTKLIB (C, lewat NDK) menghitung posisi.
   - Hasilnya menjadi `GeoPoint` dengan `fixQuality` fix/float/dgps/autonomous, seperti Emlid. Filter **Required fix quality** ikut berlaku.
4. **Saat offline:** posisi memakai solusi single/SPP dari RTKLIB, dengan fallback ke GPS HP. Data mentah tetap direkam.
5. **PPK di server setelah sync (Fase 3).**
   - File data mentah sesi di-upload.
   - Server mengunduh RINEX InaCORS terdekat dan menjalankan RTKLIB.
   - Server menghitung koordinat terkoreksi untuk tiap titik berdasarkan timestamp.
   - Hasil disimpan **terpisah**; koordinat asli tidak ditimpa (lihat Boundaries).

### Keputusan user (2026-12-08)
| Aspek | Keputusan |
|---|---|
| Pendekatan | Cara B: RTKLIB di dalam Terestria sebagai provider baru (bukan app eksternal + mock location). |
| Koreksi data offline | PPK **di server setelah sync**. |
| HP tanpa carrier phase | Provider tetap tampil, tapi menolak saat dipilih + menjelaskan alasannya. |
| Akun InaCORS | **Sudah ada** (2026-12-08). Caster default `nrtk.big.go.id:2001`. Kredensial diisi user langsung di HP, tidak pernah lewat chat/repo. Pengaturan caster tetap generik (bisa base estate / caster lain). |

### Asumsi (koreksi sebelum disetujui)
1. **Hanya Android.** iOS tidak membuka data mentah GNSS, jadi provider disembunyikan di iOS.
2. **Minimum Android 7 (API 24)** untuk raw measurement. Full tracking otomatis hanya di Android 12+ (API 31). Di Android 9–11, layar meminta user menyalakan *Force full GNSS measurements* di Developer options.
3. **RTKLIB demo5** (fork rtklibexplorer, lisensi BSD-2) di-vendor sebagai source C di `android/app/src/main/cpp/rtklib/`. Ini satu-satunya dependency baru, dan disetujui lewat pilihan cara B. Tidak ada package Dart baru.
4. **NTRIP client memakai modul stream RTKLIB** (NTRIP v1, dengan GGA dikirim ke caster untuk mountpoint VRS/MAX). Tidak ada implementasi NTRIP terpisah di Dart.
5. **Ephemeris** diambil dari navigation message HP (`GnssNavigationMessage`) dan dari RTCM ephemeris (1019/1020/1042/1046) bila mountpoint mengirimnya.
6. **Konstelasi:** GPS, Galileo, BeiDou, GLONASS (float saja untuk GLONASS), dual-frequency bila HP mendukung (L1/E1/B1 + L5/E5a).
7. **Mode RTK kinematik**, untuk point dan tracking. Point diambil dari rata-rata solusi selama jendela capture (default 10 detik, hanya epoch dengan kualitas ≥ syarat).
8. **Koordinat RTK disimpan 8 desimal.** Pembulatan 6 desimal (~11 cm) di `LocationConfig.coordinateDecimals` tidak berlaku untuk provider ini maupun Emlid.
9. **Tinggi** = tinggi elipsoid WGS84, sama seperti Emlid.
10. *(Diubah 2026-12-11, lihat Fase 2b di `tasks/plan-raw-gnss.md`)* **Background:** RTK berjalan selama foreground service tracking yang sudah ada aktif. Bila Android mematikan raw measurement di background, ini dicatat di diagnostik, bukan diakali.
11. **Data mentah disimpan per sesi** di storage app (`rawgnss/<session>.obs` + `.nav`, RINEX 3.04). Sesi lebih dari 30 hari yang sudah ter-upload dihapus otomatis.
12. **Kredensial NTRIP** disimpan di secure storage per HP, bukan di project dan bukan dikirim ke server.
13. **Mountpoint otomatis (default) atau manual.**
    - App mengambil *sourcetable* caster (daftar `STR` berisi lat/lon tiap mountpoint), lalu menyimpannya di cache untuk dipakai saat offline.
    - Posisi awal diambil dari GPS HP. Aturan pemilihan:
      0. *(Diubah Des 2026)* Mountpoint **nearest** (`nmea=1`, bukan jaringan; mis. `Nearest-rtcm3` InaCORS) selalu diutamakan: caster memilih stasiun terdekat dari GGA, berlaku juga di luar jaringan. Koordinat sourcetable mountpoint ber-GGA tidak dipakai untuk jarak. MAX (MAC) paling akhir karena tidak didukung RTKLIB. GGA dikirim dari posisi GPS HP sebelum ada solusi. Syarat kualitas standar Phone RTK = "Corrected" (Fix, atau DGPS/Float dengan akurasi ≤ 2 m). "Nearest" dikenali dari nama mountpoint. Peringatan jarak memakai posisi base nyata (RTCM 1005/1006).
      1. Bila ada mountpoint **jaringan** (VRS/MAX/iMAX, ditandai `nmea=1` / nama jaringan) yang mencakup lokasi, mountpoint itu yang dipakai. Server membuat base virtual dari GGA yang dikirim app.
      2. Bila tidak ada, dipilih stasiun tunggal **terdekat**, dengan jarak dan nama stasiun ditampilkan.
    - **Pindah mountpoint** hanya bila ada stasiun lain yang lebih dekat ≥ 5 km dan selisihnya ≥ 20 %. Pindah tidak dilakukan selama jendela capture point berlangsung, karena pindah base membuat fix hilang beberapa detik.
    - Peringatan muncul bila jarak ke base > 20 km, karena akurasi turun.
    - User tetap bisa mengunci mountpoint secara manual.
    - Base yang dipakai di tiap epoch dicatat di sesi, untuk PPK Fase 3.
14. **Fase 3 (server) tidak menimpa `geoform_geodata`.**
    - Hasil PPK masuk tabel baru `geodata_correction`, yang menyimpan koordinat terkoreksi, kualitas, sigma, dan stasiun yang dipakai.
    - Kapan atau apakah koordinat terkoreksi menggantikan geometri asli diputuskan Sandi & Popo setelah plan Fase 3 disetujui.

## 2. Tech Stack
- **Mobile:** Flutter `^3.5.1`, Kotlin (plugin native baru `RawGnssPlugin`), C/NDK `27.0.12077973` lewat CMake (`externalNativeBuild`), RTKLIB demo5. `geolocator` tetap dipakai untuk provider Phone dan fallback.
- **Backend (Fase 3):** Django 4.2 + Celery, RTKLIB `rnx2rtkp` (binary di image Docker), PostgreSQL/PostGIS, OSS untuk file RINEX.

## 3. Kontrak Data

### 3.1 Channel native ↔ Dart
- `MethodChannel('terestria/raw_gnss')`:
  - `capabilities()` → `{api, hasRawMeasurements, hasCarrierPhase, hasL5, constellations[], fullTrackingSupported, forceFullTrackingRequired}`
  - `start({ntrip?: {host, port, mountpoint, user, password, sendGga}, elevationMaskDeg, sessionId})`
  - `stop()`
  - `sessionFiles(sessionId)` → `[path]`
- `EventChannel('terestria/raw_gnss/solution')`: tiap epoch mengirim
  `{t, lat, lon, h, q, ns, sdn, sde, sdu, age, ratio, ntrip: {state, bytes}}`
  - `q` memakai kode RTKLIB (1 fix, 2 float, 4 dgps, 5 single), lalu dipetakan dengan `rtklibQualityLabel` yang sudah ada.
  - Field tambahan per epoch: `pdop, hdop, vdop, gdop`, `baselineKm`, `base: {mountpoint, lat, lon}`, `rtcmBps`, `rtcmMsgs` (tipe pesan RTCM yang diterima + umur).
- `EventChannel('terestria/raw_gnss/satellites')`, 1 Hz: daftar satelit, tiap item berisi
  `{sys, prn, az, el, signals: [{band: 'L1'|'L5'|'E1'|'E5a'|'B1'|'B2a'|'G1', cn0, adrValid, cycleSlip, lockSec}], used, hasEph, inBase}`.
  - Sumber: `GnssStatus` + `GnssMeasurement` (HP) dan status satelit RTKLIB (`used`, `inBase` = satelit yang juga diterima dari base).

### 3.1b Layar status GNSS (setara controller GPS geodetik)
Layar **GNSS Status** dibuka dari banner status di peta koleksi data dan dari Location Provider. Ada 5 tab:
1. **Solusi**
   - Status besar berwarna: FIX (hijau), FLOAT (kuning), DGPS/SINGLE (oranye), NO FIX (merah).
   - Posisi lat/lon (8 desimal), tinggi elipsoid, dan UTM (zona + E/N).
   - σN/σE/σU (cm), akurasi horizontal dan vertikal.
   - PDOP/HDOP/VDOP.
   - Umur koreksi (age), AR ratio, waktu GPST dan UTC.
   - Lama sejak fix terakhir, dan persentase epoch FIX selama sesi.
2. **Skyplot**
   - Polar plot azimut/elevasi. Warna per konstelasi (GPS, GLONASS, Galileo, BeiDou, QZSS); satelit yang dipakai berisi, yang tidak dipakai kosong.
   - Garis elevation mask.
   - Filter per konstelasi.
3. **Sinyal (SNR)**
   - Bar C/N0 per satelit per frekuensi (L1 dan L5 berdampingan), dengan warna ambang <25 / 25–35 / >35 dB-Hz.
   - Rover dan base ditampilkan berdampingan bila RTCM MSM membawa C/N0 base.
   - Rata-rata C/N0 per konstelasi.
4. **Satelit (tabel)**
   - Kolom: sistem, PRN, elevasi, azimut, C/N0 per band, used, ephemeris, lock time, ADR valid / cycle slip.
   - Ringkasan per konstelasi: *tracked / used*.
5. **Koreksi & Base**
   - Status NTRIP (connecting/streaming/error + pesan).
   - Caster, mountpoint, nama stasiun, jarak ke base (baseline).
   - Throughput (B/s), daftar pesan RTCM yang diterima beserta umurnya.
   - Satelit yang sama-sama terlihat rover dan base.
   - Kemampuan HP: API, carrier phase, L5, full tracking.

Ringkasan kecil (status, jumlah satelit used/tracked, σH, age) juga tampil di banner peta. Semua tab diperbarui 1 Hz dan nyaman dibaca di layar 360 dp.

### 3.2 `GeoPoint`
*(Diubah 2026-12-11)* Field opsional `samples`, `sdNorth`, `sdEast`, `sdUp` untuk titik hasil rata-rata, lokal dan ekspor saja. Field `fixQuality`, `accuracy` (= √(sdn²+sde²)), dan `satelliteCount` diisi dari solusi. Semua titik punya `timestamp` GPS, yang menjadi kunci pencocokan PPK di Fase 3.

### 3.3 Sesi (DB lokal, tabel baru `raw_gnss_sessions`)
`id, started_at, ended_at, obs_path, nav_path, device_model, uploaded_at, ppk_status`.
- Record `GeoData` tidak berubah.
- Pencocokan titik ↔ sesi memakai rentang waktu, ditambah penanda `source = 'rawGnss'` di sesi tracking (`TrackSource.rawGnss`).

### 3.4 Server (Fase 3, detail di plan Fase 3)
- `POST /mobile/raw-gnss/sessions/` (multipart RINEX) → simpan ke OSS.
- Celery job PPK → `geodata_correction(geodata_id, point_index, lat, lon, h, q, sdn, sde, base_station, processed_at)`.

## 4. Commands
**Mobile** (`D:\Developments\terestria`):
```
flutter test                 # baseline diukur ulang di T1
flutter analyze              # 0 error; warning tidak boleh bertambah
flutter build apk --debug    # memastikan CMake/NDK RTKLIB ikut terbangun
```
**Backend (Fase 3):** perintah test mengikuti `tasks/spec-form-rules.md` §4.

## 5. Project Structure (file baru / disentuh)
**Mobile**
- `android/app/src/main/cpp/rtklib/` (vendor), `android/app/src/main/cpp/rawgnss_jni.c`, `CMakeLists.txt`
- `android/app/src/main/kotlin/.../RawGnssPlugin.kt` (GnssMeasurement → RTKLIB `obsd_t`, RINEX writer, JNI)
- `android/app/build.gradle` (`externalNativeBuild`)
- `lib/services/gps/raw_gnss_service.dart` (channel, status, capability)
- `lib/services/gps/raw_gnss_capability.dart` (logika murni: layak/tidak + alasan)
- `lib/services/location_service_v2.dart` (enum `LocationProvider.rawGnss`, routing stream)
- `lib/services/tracking/*` (`TrackSource.rawGnss`)
- `lib/screens/location/location_provider_screen.dart` (kartu Phone RTK, pengaturan NTRIP, status)
- `lib/widgets/collection/gps_status_banners.dart`, `lib/services/readiness/*`
- `lib/screens/location/gnss_status_screen.dart` + `lib/widgets/gnss/` (skyplot, bar SNR, tabel satelit, panel koreksi) dengan `CustomPainter`, tanpa package chart baru
- `lib/services/gps/gnss_status_model.dart` (logika murni: ringkasan per konstelasi, warna ambang, UTM, % fix)

**Backend (Fase 3):** app `mobile` (model, view upload, task PPK).

## 6. Code Style
- Ikuti pola yang ada: logika murni dipisah dari plugin/widget (contoh: `emlid_parsers.dart`), dan plugin Kotlin mengikuti pola `PdfTilesPlugin.kt`.
- Komentar dan nama test dalam bahasa Indonesia; teks UI dalam bahasa Inggris.
- Kode RTKLIB vendor tidak diubah. Penyesuaian dilakukan di file JNI sendiri.

## 7. Testing Strategy
TDD: test merah dulu, satu commit per task.
- **Unit (Dart):** pemetaan capability → alasan penolakan; parser event solusi → `GeoPoint`; rata-rata capture point (hanya epoch yang lolos syarat); routing provider; pemetaan `TrackSource`.
- **Native:** konversi GnssMeasurement → pseudorange/carrier diuji dengan JUnit memakai sampel log GnssLogger yang disimpan di `android/app/src/test/resources/`. RTKLIB sendiri tidak diuji ulang.
- **Widget (360 dp):** kartu provider (layak / tidak layak / butuh Developer option), form NTRIP, banner status RTK, kelima tab GNSS Status dengan data contoh (tanpa overflow).
- **Unit (Dart):** ringkasan konstelasi, ambang warna C/N0, konversi UTM, penghitung % FIX, posisi titik skyplot dari az/el.
- **Manual (user, di HP):**
  - cek kemampuan di 2–3 tipe HP lapangan;
  - RTK di area terbuka dan di bawah kanopi, dibandingkan dengan titik Emlid atau BM;
  - mode offline → data mentah terekam;
  - file RINEX bisa diolah di RTKLIB desktop.

## 8. Boundaries
- **Always**
  - TDD per task; `flutter analyze` tidak memburuk.
  - Provider Phone dan Emlid tetap berperilaku sama.
  - Kredensial NTRIP tidak pernah di-log atau dikirim ke server.
- **Ask first**
  - Dependency selain RTKLIB.
  - Semua perubahan backend Fase 3, terutama yang menyentuh `geoform_geodata`: plan harus disetujui **Sandi & Popo** dulu.
  - Mengubah kolom foto, menghapus data, atau menulis ke master Snowflake: tetap dilarang tanpa izin.
- **Never**
  - Menyentuh `lib/config/api_config.dart`, perubahan lokal `pubspec.yaml`, atau stash "temporary api_config changes".
  - Menimpa koordinat asli record dengan hasil PPK tanpa persetujuan.
  - Push atau deploy tanpa diminta.

## 9. Success Criteria
1. Di HP yang tidak layak, memilih Phone RTK memunculkan alasan yang jelas, dan provider tidak aktif.
2. Di HP yang layak, provider aktif dan file RINEX sesi terekam. File itu bisa diolah RTKLIB desktop dengan RINEX InaCORS (dicek manual).
3. Dengan mode otomatis, app memilih mountpoint jaringan/terdekat dari sourcetable, menampilkan nama dan jaraknya, dan pindah sesuai aturan asumsi 13. Dengan akun NTRIP, status NTRIP (connecting/streaming/error + byte) dan kualitas solusi tampil. Titik dengan Required fix quality = Fix hanya tersimpan saat `q = fix`.
4. Point dan tracking dengan provider ini tersimpan dengan `fixQuality`, akurasi, dan 8 desimal. Tracking tercatat sebagai sumber "Phone RTK".
5. Layar GNSS Status menampilkan solusi, DOP, σ, skyplot, bar SNR per frekuensi, tabel satelit, dan status koreksi/base sesuai §3.1b, diperbarui 1 Hz.
6. Saat offline, posisi tetap jalan (single atau fallback GPS HP) dan data mentah tetap direkam.
7. (Fase 3) Setelah sync, sesi ter-upload dan koreksi PPK muncul di tabel terpisah tanpa mengubah record asli.

## 10. Open Questions
1. ~~Akun InaCORS~~ — sudah ada. Sisa: mountpoint mana yang dipakai per estate (dipilih user di HP dari sourcetable).
2. **Unduhan RINEX InaCORS dari server.** Apakah boleh diotomatisasi, dan apakah ada API? Default: dicek saat plan Fase 3. Bila tidak ada API, Fase 3 memakai unggah RINEX base manual oleh admin.
3. **Hasil PPK menggantikan geometri asli?** Keputusan Sandi & Popo. Default: tidak, hasil disimpan terpisah.
4. **Jendela capture point 10 detik.** Default 10 detik; bisa diatur di Settings bila perlu.

## Fase pengerjaan (rinci di plan)
- **Fase 1:** cek kemampuan + rekam RINEX (tanpa RTK). Hasilnya sudah bisa dipakai untuk uji kelayakan dengan RTKLIB desktop.
  Tab Skyplot, Sinyal, dan Satelit sudah dikerjakan di fase ini (datanya dari HP, tanpa RTK), supaya kualitas sinyal tiap tipe HP bisa langsung dinilai. Tab Solusi dan Koreksi & Base lengkap di Fase 2.
- **Fase 2:** RTKLIB NDK + NTRIP → provider Phone RTK real-time terintegrasi ke koleksi data dan tracking.
- **Fase 3:** upload sesi + PPK di server (butuh persetujuan Sandi & Popo).
