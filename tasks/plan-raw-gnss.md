# Implementation Plan: Location Provider "Phone RTK" (Raw GNSS + InaCORS)

Status: **DRAFT — menunggu review** · Tanggal: 2026-12-08 · Branch: `main` · Spec: [../SPEC.md](../SPEC.md)

## Overview

Fitur dibangun dalam tiga fase:
- **Fase 1** menambah alat diagnostik GNSS di HP: cek kemampuan, layar status satelit (Skyplot, Sinyal, Satelit), dan perekam RINEX. Provider Phone dan Emlid belum disentuh. Hasil fase ini sudah cukup untuk uji kelayakan RTK/PPK dengan RTKLIB desktop + data InaCORS sebelum RTKLIB masuk ke app.
- **Fase 2** memasukkan RTKLIB (NDK) + NTRIP dan menjadikannya provider **Phone RTK** di koleksi data dan tracking.
- **Fase 3** (server PPK) mendapat plan terpisah setelah disetujui Sandi & Popo.

## Architecture Decisions

- **Plugin native baru `RawGnssPlugin.kt`**, mengikuti pola `DeviceHealthPlugin`/`PdfTilesPlugin` dan didaftarkan di `MainActivity`.
  - `MethodChannel('io.github.sandirizqi.terestria/raw_gnss')`
  - `EventChannel('.../raw_gnss/satellites')`, `EventChannel('.../raw_gnss/solution')` (Fase 2)
- **Konversi GnssMeasurement → observasi** (pseudorange, carrier phase, doppler, C/N0, LLI) ditulis di Kotlin dalam kelas murni `GnssObsConverter`, diuji dengan JUnit memakai sampel log GnssLogger.
  - Fase 1: hasil konversi dipakai oleh writer RINEX Kotlin.
  - Fase 2: hasil konversi yang sama diteruskan ke RTKLIB lewat JNI (`obsd_t`), jadi tidak ada dua implementasi.
- **Logika tampilan murni di Dart** (`gnss_status_model.dart`): ringkasan konstelasi, warna ambang C/N0, posisi skyplot, UTM, % FIX. Widget hanya menggambar (`CustomPainter`).
- **Penyesuaian spec yang diusulkan plan (perlu persetujuan):**
  1. **Ephemeris:** decode `GnssNavigationMessage` *tidak* dikerjakan. Dukungannya tidak merata antar HP dan parsernya besar.
     - PPK desktop dan server (Fase 1/3) memakai file navigasi broadcast (BRDC dari BIG/IGS).
     - RTK real-time (Fase 2) memakai ephemeris RTCM dari mountpoint InaCORS (1019/1020/1042/1046), yang di-decode RTKLIB.
     - Bila mountpoint tidak mengirim ephemeris, Fase 2 menampilkan peringatan di tab Koreksi.
  2. **Indeks sesi di Fase 1 disimpan sebagai file sidecar `<id>.json`** di samping `.obs`. Tabel DB `raw_gnss_sessions` (spec §3.3) baru dibuat di Fase 3, saat status upload/PPK dibutuhkan. Fase 1 tidak perlu migrasi DB.
- **Kredensial NTRIP (Fase 2)** dienkripsi dengan Android Keystore (AES-GCM) di Kotlin dan disimpan di SharedPreferences. Tanpa package baru.
- **iOS:** semua menu Phone RTK / GNSS Status disembunyikan (`Platform.isAndroid`).

## Dependency graph

```
T1 capability (Kotlin probe + Dart evaluator)
 └── T2 satellites stream (Kotlin) + gnss_status_model (Dart)
      └── T3 layar GNSS Status: Skyplot / Sinyal / Satelit / Kemampuan
           └── T4 GnssObsConverter + writer RINEX obs (Kotlin, JUnit)
                └── T5 sesi rekam: start/stop, daftar, bagikan, bersihkan ── Checkpoint A (HP nyata + RTKLIB desktop)
                     └── T6 vendor RTKLIB + CMake + JNI smoke
                          └── T7 mesin RTK: rtksvr (obs dari T4 + NTRIP) → EventChannel solusi
                               ├── T8 profil caster + kredensial terenkripsi + sourcetable + mountpoint otomatis
                               └── T9 provider rawGnss di LocationServiceV2/tracking (gating fix, rata-rata capture, 8 desimal)
                                    └── T10 tab Solusi & Koreksi/Base + banner peta ── Checkpoint B (uji lapangan)
```

## Task List

### Fase 1 — Diagnostik & perekam (tanpa RTK)

**T1 — Cek kemampuan HP**
- Kotlin `capabilities()`:
  - mengambil API level dan `GnssCapabilities` (API 30+: `hasMeasurements`, `hasMeasurementCorrections`, full tracking);
  - menjalankan *probe* hingga 15 detik dengan `registerGnssMeasurementsCallback` untuk melihat ADR VALID, frekuensi L5/E5a, dan konstelasi.
- Dart `RawGnssCapability.evaluate()` → `eligible` / alasan: `not_android`, `api_too_low`, `no_raw`, `no_carrier_phase`, `needs_force_full_tracking`. Ada juga catatan tambahan `l1_only`.
- Acceptance: test unit untuk setiap alasan; `flutter build apk --debug` sukses.
- File: `RawGnssPlugin.kt`, `MainActivity.kt`, `lib/services/gps/raw_gnss_capability.dart`, `lib/services/gps/raw_gnss_service.dart`, test. **M**

**T2 — Stream satelit + model status**
- `EventChannel satellites` 1 Hz, gabungan dari `GnssStatus` (az/el/used/eph) dan `GnssMeasurement` (C/N0 per band, ADR valid, cycle slip, lock time).
- Dart `GnssStatusModel`: parse event, ringkasan *tracked/used* per konstelasi, rata-rata C/N0, ambang warna (<25 / 25–35 / >35), posisi skyplot dari az/el.
- Stream berhenti otomatis bila tidak ada listener, supaya baterai aman.
- Acceptance: test unit model; event kosong atau rusak tidak membuat crash. **M**

**T3 — Layar GNSS Status (Fase 1: Skyplot, Sinyal, Satelit, Kemampuan)**
- `gnss_status_screen.dart` dengan tab. Tab Solusi dan Koreksi tampil "Available with Phone RTK (phase 2)".
- `lib/widgets/gnss/`: `SkyplotPainter`, `SnrBars`, `SatelliteTable`, panel kemampuan.
- Pintu masuk: tombol "GNSS Status" di Location Provider (Android saja).
- Acceptance: widget test 360 dp dengan data contoh, tanpa overflow; filter konstelasi bekerja. **M**

**T4 — Konversi observasi + writer RINEX 3.04 (obs)**
- `GnssObsConverter`: pseudorange dari `ReceivedSvTimeNanos` (GPS/GAL/BDS/GLO/QZS, termasuk penanganan week/day rollover), carrier phase dari ADR (dengan LLI saat reset/slip), doppler, C/N0. Tanpa smoothing.
- `RinexObsWriter`: header (marker, receiver = model HP, posisi perkiraan, tipe obs per sistem) dan epoch.
- Acceptance: JUnit dengan sampel log GnssLogger (nilai pseudorange dicocokkan dengan referensi dalam ±1 m); file contoh lolos `convbin`/`rnx2rtkp` (dicek manual). **L → dipecah bila membengkak: converter dulu, writer kemudian.**

**T5 — Sesi rekam**
- Mulai/Stop rekam dari layar GNSS Status → `rawgnss/<sessionId>.obs` + `<sessionId>.json` (mulai, selesai, model HP, jumlah epoch, konstelasi).
- Daftar sesi: ukuran, durasi, tombol **Share** (`share_plus`, sudah ada) dan **Delete**.
- Full tracking diminta saat merekam (API 31+).
- Rekaman tetap berjalan selama layar dibuka atau foreground service tracking aktif.
- Pembersihan sesi lebih dari 30 hari ikut di **Cache management**.
- Acceptance: test Dart untuk indeks sesi, pembersihan, dan ringkasan; rekam 1 menit di HP menghasilkan file yang bisa dibuka. **M**

**Checkpoint A — (User, HP nyata)**
- Cek kemampuan di 2–3 tipe HP lapangan.
- Lihat Skyplot/SNR di area terbuka dan di bawah kanopi.
- Rekam 10 menit di titik yang koordinatnya sudah diketahui, lalu olah di RTKLIB desktop dengan RINEX + BRDC InaCORS. Saya bantu konfigurasi RTKLIB-nya.
- **Keputusan go/no-go Fase 2** berdasarkan akurasi yang didapat.

### Fase 2 — RTK real-time (rinci ulang setelah Checkpoint A)
- **T6:** vendor RTKLIB demo5 (`cpp/rtklib`, BSD-2) + `CMakeLists.txt` + `externalNativeBuild`. JNI smoke test: versi RTKLIB terbaca dari Dart. Ukuran APK dicatat.
- **T7:** mesin RTK. `rtksvr` dengan input rover dari JNI (`obsd_t` dari T4) dan base dari stream NTRIP, ditambah GGA ke caster. Solusi dikirim lewat `EventChannel solution` (spec §3.1).
- **T8:** profil caster (InaCORS default `nrtk.big.go.id:2001`), kredensial terenkripsi Keystore, ambil dan cache sourcetable, pemilihan mountpoint otomatis (logika murni Dart sesuai spec asumsi 13, diuji unit), serta kunci manual.
- **T9:** `LocationProvider.rawGnss` + `TrackSource.rawGnss`. Gating `Required fix quality`, rata-rata capture 10 detik, 8 desimal (Phone RTK + Emlid), fallback ke GPS HP saat offline/stale, dan readiness.
- **T10:** tab Solusi (DOP, σ, UTM, % FIX) dan tab Koreksi & Base, ditambah banner ringkas di peta.
- **Checkpoint B (User, lapangan):** Fix/Float di area terbuka dan di bawah kanopi dibandingkan dengan Emlid; tracking; offline → online.

### Fase 3 — PPK server
Plan terpisah: upload sesi, tabel `raw_gnss_sessions` + `geodata_correction`, Celery + `rnx2rtkp`, sumber RINEX base. **Perlu persetujuan Sandi & Popo sebelum dimulai.**

## Risks and Mitigations
| Risk | Impact | Mitigation |
|---|---|---|
| HP lapangan tidak mengirim ADR / L5 | High | T1 mendeteksi lebih dulu; Checkpoint A sebagai gerbang go/no-go |
| Konversi pseudorange salah (rollover, GLONASS) | High | JUnit dengan log nyata; validasi RINEX lewat RTKLIB desktop |
| Kanopi sawit sering memutus carrier phase | High | Diukur di Checkpoint A sebelum investasi Fase 2 |
| Raw measurement dimatikan Android di background | Med | Rekam selama foreground service; dicatat di diagnostik |
| Mountpoint tidak mengirim ephemeris RTCM | Med | Peringatan di tab Koreksi; dicek saat T7 dengan akun user |
| Ukuran APK bertambah karena RTKLIB (4 ABI) | Low | Dicatat di T6; bila besar, ABI x86 dipangkas dari release |
| Emulator tidak punya raw GNSS | Med | Verifikasi fitur native di HP nyata user; logika diuji unit |

## Verification per task
- `flutter test` dan `flutter analyze` (baseline di todo).
- `flutter build apk --debug` untuk setiap task yang menyentuh native.
- JUnit `android/gradlew :app:testDebugUnitTest` untuk converter (T4).

## Fase 2b — Pelajaran lapangan dari `nethunter-gnss` (disetujui user 2026-12-11: "oke buat perbaikan 1-11")
Nomor mengikuti daftar yang disetujui. Keputusan desain:
- **1 Layar mati / pindah app:** foreground service lokasi sendiri (`PhoneRtkService`) + wake lock, menyala bersama Phone RTK. Dilepas 30 menit setelah app ditinggalkan (baterai), lewat tombol di notifikasi, atau saat app ditutup dari recents. Tracking tetap memakai service lama.
- **2 Bandingkan dengan GPS HP:** selisih > max(15 m, 2,5 × akurasi HP) pada sebagian besar 30 detik terakhir → peringatan dan pindah ke GPS HP lewat jalur fallback yang sudah ada.
- **3 Rata-rata titik:** 30 detik (bisa diatur), kualitas terbaik saja, pencilan 3 σ kokoh (MAD) dibuang.
- **4 GGA:** posisi yang dikirim ke caster dibekukan sampai rover pindah > 2 km; tetap dikirim tiap 10 detik.
- **5 Kunci stasiun:** stasiun lama dipertahankan sampai diam 15 detik (< `maxtdiff` 30 detik, jadi posisi tidak putus), bukan 60 detik.
- **6 Rekam koreksi:** sesi otomatis selama Phone RTK jalan: `<id>.obs` + `<id>.rtcm3`. Tidak ada penghapusan otomatis; berhenti bila ruang < 500 MB.
- **7 Olah ulang di HP:** hasil tampil dan diekspor **terpisah**; koordinat record tidak diubah (SPEC §8). Base bisa dari rekaman sendiri atau berkas RINEX/RTCM3 yang dipilih user. PPK server (Fase 3) tidak disentuh.
- **8 Sebaran & jumlah sampel:** field opsional di `GeoPoint`, disimpan lokal dan di ekspor. **Tidak dikirim ke server** sebelum disetujui Sandi & Popo (menyentuh `geoform_geodata`).
- **9 Orbit BKG:** `BRDC00WRD_S_…MN.rnx.gz` (HTTPS) hanya mengisi satelit yang orbitnya belum datang dari caster.
- **10 Loncatan jam:** `HardwareClockDiscontinuityCount` berubah → carrier phase semua satelit ditandai terputus.
- **11 Waktu ambigu:** pseudorange dengan `STATE_MSEC_AMBIGUOUS` dibuang.

## Fase 2c — Hemat baterai & akun NTRIP (disetujui user 2026-12-11: "jangan mati otomatis kasih peringatan saja, lalu iya hanya 1 akun saja")

### Keadaan sekarang (dicek di kode)
- **"Force full GNSS measurements"**: tombol "Turn off" di app hanya muncul bila app punya `WRITE_SECURE_SETTINGS` (hanya lewat adb). HP biasa: begitu setelan menyala, kartunya hilang, jadi user tidak tahu setelannya masih menyala.
- Di source Android (`GnssMeasurementsProvider`, Android 11–13 dan main) setelan itu hanya dipakai saat ada app yang meminta data GNSS mentah. Android 12+ tidak membutuhkannya: app meminta full tracking sendiri (`GnssHub`, `setFullTracking(true)`) dan permintaan itu berakhir bersama Phone RTK. Vendor bisa berbeda.
- **Pemakai baterai sebenarnya: mesin Phone RTK.** Menyala saat peta dibuka, lalu tetap jalan di menu lain, dan sampai 30 menit setelah app ditinggalkan. Mematikannya hanya dengan ganti Location Provider. Tombol notifikasi "Pause in background" tidak menghentikan mesin.
- **Akun NTRIP**: user + password sudah tersimpan (password terenkripsi Keystore), tetapi disimpan walau belum terbukti benar, hasil tes hilang saat layar ditutup, dan tidak ada tombol keluar. Ganti user meninggalkan password lama di HP.
- **Bug saat logout Terestria**: `standardResetSteps` tidak menghentikan Phone RTK (mesin tetap memakai akun user lama) dan tidak menghapus password NTRIP terenkripsi.

### Keputusan desain
- **Tombol On/Off untuk Phone RTK**, bukan untuk setelan Android: Android tidak mengizinkan app biasa mengubah setelan itu. Off = raw GNSS, NTRIP, rekaman, dan wake lock berhenti; provider tetap Phone RTK dan app memakai GPS HP. Pilihan disimpan.
- **Tidak pernah mati otomatis; hanya peringatan.** Peta ditutup saat Phone RTK menyala dan tidak ada tracking → pesan "still on, uses battery" dengan tombol Turn off. App ditinggalkan 30 menit → notifikasi berubah menjadi peringatan; mesin tetap jalan (menggantikan jeda 30 menit dari L6). App ditutup dari recents tetap mengakhirinya.
- **Masuk = koreksi diuji sungguhan** (`probeMountpoint`), bukan sourcetable: InaCORS memberi sourcetable tanpa login.
  - `ok` / `noData` → akun diterima → simpan, "Authenticated".
  - `unauthorized` → tidak disimpan; akun lama tetap.
  - Lainnya (tanpa internet, mountpoint tidak ada, jawaban aneh) → tidak terbukti; user boleh "Save anyway" dan statusnya "Not verified".
- **Status akun** di prefs: `{state: verified|unverified|rejected, checkedAt}`, tanpa rahasia. Mesin yang berjalan ikut memperbarui: koreksi mengalir → verified, ditolak → rejected.
- **Satu akun aktif**, bukan daftar akun. Password tidak pernah ditampilkan atau dicatat.
- **Logout Terestria** ikut keluar dari akun NTRIP: profilnya memang sudah terhapus saat logout.
- Tidak ada dependency baru, perubahan server, atau perubahan `geoform_geodata`.

### Urutan & ketergantungan
N1 (hapus akun bersih) → N2 (status akun) → N3 (UI akun). N4 (On/Off) → N5 (peringatan). N6 berdiri sendiri.

#### N1: Keluar akun yang bersih + logout Terestria — **M**
- `NtripCasterStore.signOut()` menghapus user, mountpoint terkunci, status, dan semua password caster di HP; host/port tetap.
- Reset logout: Phone RTK berhenti **sebelum** berkas dihapus, lalu password dihapus. Gagal satu langkah tidak menghentikan yang lain.
- Uji: store (termasuk password user sebelumnya), urutan langkah reset. Berkas: `ntrip_caster.dart`, `SecureStore.kt`, `RawGnssPlugin.kt`, `app_reset_service.dart`, test.

#### N2: Simpan akun hanya bila diterima — **M**
- `signIn()` memakai hasil uji sesuai tabel keputusan di atas; akun lama tetap utuh bila akun baru ditolak.
- Status bertahan setelah app ditutup; diperbarui oleh mesin saat koreksi mengalir atau ditolak.
- Akun yang sudah tersimpan dari versi lama terbaca sebagai "Not verified", bukan hilang.
- Uji: tiap hasil uji, migrasi, pembaruan dari mesin. Berkas: `ntrip_caster.dart`, `phone_rtk_controller.dart`, test.

#### N3: Kartu akun di Location Provider — **M**
- Belum masuk: form + tombol **Sign in**. Sudah masuk: nama user, status (Authenticated + waktu cek / Not verified / Rejected), caster, tombol **Check again**, **Switch account**, **Sign out** (dengan konfirmasi). Form disembunyikan.
- Switch account: akun lama tetap dipakai sampai akun baru diterima; bisa dibatalkan. Sign out saat RTK jalan: mesin berhenti, app memakai GPS HP.
- Ikon Save di layar induk tidak lagi menyimpan password yang belum diuji; bila form terisi, user diminta Sign in dulu.
- Uji widget 360 px, termasuk password tidak pernah tampil. Berkas: `ntrip_account_card.dart` (baru), `phone_rtk_settings_card.dart`, `location_provider_screen.dart`, `phone_rtk_steps.dart`, test.

### Checkpoint 1
- [ ] Seluruh test hijau, analyze 0 error; user mencoba sign in benar/salah, ganti user, dan sign out di HP.

#### N4: Tombol On/Off Phone RTK — **M**
- Saklar di kartu Phone RTK (Location Provider) dan tombol di banner peta; Off tersimpan dan tidak dinyalakan lagi oleh layar lain.
- Off: mesin, NTRIP, rekaman, dan service berhenti; titik memakai GPS HP dengan label sumber yang benar.
- Tidak bisa Off saat titik sedang dirata-rata; saat tracking merekam dari Phone RTK muncul konfirmasi.
- Uji controller + widget. Berkas: `phone_rtk_controller.dart`, `location_service_v2.dart`, `gps_status_banners.dart`, `location_provider_screen.dart`, test.

#### N5: Peringatan saat masih menyala — **M**
- Meninggalkan peta dengan Phone RTK menyala dan tanpa tracking → pesan dengan tombol Turn off; tidak ada pesan saat tracking.
- App di latar belakang 30 menit tanpa tracking → notifikasi menjadi peringatan; mesin tidak dihentikan. Kembali ke app → notifikasi biasa lagi.
- Tombol notifikasi menjadi "Turn off" dan benar-benar mematikan.
- Berkas: `phone_rtk_controller.dart`, `raw_gnss_service.dart`, `data_collection_screen.dart`, `PhoneRtkService.kt`, `RawGnssPlugin.kt`, test.

#### N6: Status "Force full GNSS" selalu terlihat — **S**
- Kartu selalu menampilkan On / Off / tidak terbaca. Saat On: tombol mematikan (langsung bila diizinkan, selain itu membuka Developer options).
- Android 12+: "Not needed on this phone; you can turn it off". Android 9–11: dibutuhkan, dan hanya berpengaruh saat ada app yang membaca data GNSS mentah.
- Uji tiap kombinasi status × versi Android. Berkas: `force_full_gnss.dart`, `force_full_gnss_card.dart`, test.

### Checkpoint 2
- [ ] Seluruh test hijau; APK uji dipasang. User di HP: baterai 30 menit RTK On vs Off dibandingkan; peringatan dan tombol notifikasi bekerja; tracking layar mati tidak terputus.

### Risiko
| Risiko | Dampak | Mitigasi |
|---|---|---|
| Phone RTK lupa dimatikan | Baterai habis | Pesan saat meninggalkan peta + notifikasi peringatan 30 menit, keduanya dengan tombol Turn off |
| Akun ditolak sementara karena batas koneksi caster | Sedang | Mesin dijeda saat tes (sudah ada); status "Rejected" tidak menghapus akun |
| Sign in di lokasi tanpa internet | Sedang | "Save anyway", diverifikasi otomatis saat koreksi pertama mengalir |
