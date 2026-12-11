# Todo: Location Provider "Phone RTK" (Raw GNSS + InaCORS)

Plan: [plan-raw-gnss.md](plan-raw-gnss.md) · Spec: [../SPEC.md](../SPEC.md).
Satu task = satu commit. Setelah selesai: tandai `[x]` dan tulis ringkasan hasil + jumlah test.
Baseline (2026-12-08, `main` 12c9150): `flutter test` 1.270 lulus · `flutter analyze` 0 error · 29 warning (398 issue total).

## Fase 1 — Diagnostik & perekam (tanpa RTK)
- [x] T1: Cek kemampuan HP (`capabilities()` + probe 15 detik, `RawGnssCapability.evaluate`) + test — `GnssHub` (satu pendaftaran GPS + measurement full tracking API 31+ + status), `RawGnssPlugin.capabilities` (probe ≤15 s, berhenti di 10 epoch / NOT_SUPPORTED), `evaluateRawGnss` 5 alasan + catatan L1; 14 test baru; suite 1.284 lulus; apk debug terbangun
- [x] T2: Stream satelit 1 Hz + `GnssStatusModel` (ringkasan konstelasi, ambang C/N0, skyplot) + test — `SatelliteStream.kt` (GnssStatus + GnssMeasurement digabung, lock time sendiri, tick 1 s, berhenti saat batal), `GnssCodes.band`; `GnssSnapshot` (ringkasan, filter, dual-freq), `cn0Level`, `skyplotOffset`; JUnit dipasang (2 test JVM); 11 test Dart baru; suite 1.295 lulus
- [x] T3: Layar GNSS Status — tab Skyplot, Sinyal, Satelit, Kemampuan (Android saja) + widget test 360 dp — `GnssStatusScreen` 5 tab (Solution & Base: placeholder + panel kemampuan), `Skyplot` (CustomPainter, mask 15°), `SnrBars` (per band, ambang warna), `SatelliteTable` + ringkasan konstelasi, filter konstelasi; tombol "GNSS Status" di Location Provider (Android); 6 widget test 360 dp; suite 1.301 lulus
- [x] T4: `GnssObsConverter` + `RinexObsWriter` (RINEX 3.04) + JUnit — `GnssObsConverter` (pseudorange GPS/GAL/QZS/IRN per minggu, BDS −14 s, GLONASS hari UTC(SU); aritmetika Long; buang TOW belum diketahui / ketidakpastian > 500 ns; carrier dari ADR + LLI; doppler) + `RinexObsWriter` (body bertahap, header di akhir, tipe obs tetap per sistem, waktu dibulatkan 100 ns) + `llhToEcef`; 12 JUnit baru (data sintetis — log GnssLogger nyata tidak tersedia, validasi nyata di Checkpoint A)
- [x] T5: Sesi rekam: start/stop, daftar, Share/Delete, pembersihan 30 hari + test — `RawGnssRecorder.kt` (body `.part` → `.obs` + header saat stop; `.part` yatim dipulihkan dengan `recoveryHeader`; posisi perkiraan dari fix GPS pertama), metode `startRecording`/`stopRecording`/`recordingStatus`/`finalizeOrphans`; Dart `RawGnssRecordings` (sidecar json, list, delete, `deleteOlderThan`); tombol rekam + banner epoch di GNSS Status; layar Recordings (Share, Delete, bersihkan > 30 hari). Penyimpangan plan: pembersihan ada di layar Recordings, bukan Cache management. 1 JUnit + 9 test Dart baru; suite 1.310 lulus; apk debug terbangun
- [ ] **Checkpoint A** (User, HP nyata): kemampuan 2–3 HP; SNR terbuka vs kanopi; rekam 10 menit di titik diketahui → RTKLIB desktop + InaCORS → go/no-go Fase 2

## Fase 2 — RTK real-time (dirinci ulang setelah Checkpoint A)
- [x] T6: Vendor RTKLIB demo5 + CMake/JNI smoke + catat ukuran APK — RTKLIB demo5 `75a2e56` (b34L) di `cpp/rtklib` tanpa perubahan (kecuali `rcv/comnav.c`, `rcv/tersus.c` tidak disalin: tidak ada di build resmi & tidak terkompilasi), `CMakeLists.txt` + `externalNativeBuild`, `rtk_engine.c` (JNI), `RtkNative.kt`, metode `rtkVersion` + test Dart; apk debug terbangun; `librtkengine.so` debug: arm64 1,2 MB · armv7 1,0 MB · x86 1,5 MB · x86_64 1,3 MB (APK debug 237 MB → dicek ulang di release)
- [x] T7: Mesin RTK (rtksvr: rover JNI + base NTRIP + GGA) → EventChannel solusi — `RtkEngine.kt` (executor satu thread: open/poll 1 s/processEpoch; `roverArrays` buang GLONASS svid FCN, SBAS, obs kosong; `solutionEvent`), `rtk_engine.c` (opsi HP: kinematik, nf=3, GPS+GAL+BDS+QZS, eratio 300, AR kontinu; base dari 1005/1006 = ARP; GGA tiap 10 s; laju byte & umur pesan RTCM), metode `startRtk`/`stopRtk`/`rtkRunning` + EventChannel `solution`; Dart `RtkSolution` + `solutions()`/`startRtk()`; 3 JUnit + 5 test Dart baru; apk debug terbangun. Belum diuji dengan stream NTRIP nyata (butuh HP + akun)
- [x] T8: Profil caster + kredensial Keystore + sourcetable + mountpoint otomatis/manual + test
  - Hasil: `ntrip_sourcetable.dart` (parser STR + pilih otomatis asumsi 13), `ntrip_caster.dart` (profil, cache sourcetable 7 hari, fetch NTRIP v1 lewat Socket, kunci manual), `SecureStore.kt` (AES-GCM Keystore; channel secureWrite/Read/Delete). Password tidak pernah di SharedPreferences. 20 test baru.
- [x] T9: `LocationProvider.rawGnss` + `TrackSource.rawGnss`, gating fix, rata-rata capture, 8 desimal, fallback + test
  - Hasil: `phone_rtk_controller.dart` (start/stop, mountpoint otomatis + cek ulang 5 menit, tidak ganti saat capture, `captureAveraged` 10 dtk, 8 desimal), `LocationProvider.rawGnss` + `TrackSource.rawGnss` (enum ditambah di akhir; index prefs aman), helper generik `isRtkProvider/isRtkConnected/isRtkStreaming/trackRtkLocation`, fallback GPS HP saat RTK stale, kartu Phone RTK di Location Provider (cek kelayakan, tolak + alasan, form caster, daftar mountpoint). Readiness check belum membedakan Phone RTK (dianggap GPS HP).
- [x] T10: Tab Solusi & Koreksi/Base + banner peta + widget test
  - Hasil: `rtk_panels.dart` (RtkSolutionPanel: status warna, % FIX, lat/lon 8 desimal, tinggi elipsoid, UTM, σ N/E/U, ratio, DOP, umur koreksi, UTC/GPST; RtkCorrectionsPanel: status NTRIP, mountpoint, bps, base, baseline, satelit bersama, pesan RTCM + umur, peringatan tanpa ephemeris), `phoneRtkBannersFor` di banner peta, tab GNSS Status tersambung ke PhoneRtkController. 11 test baru; suite 1.356 hijau; analyze 0 error · 29 warning (baseline).
- [ ] **Checkpoint B** (User, lapangan): Fix/Float terbuka vs kanopi vs Emlid; tracking; offline → online

## Fase 3 — PPK server
- [ ] Plan terpisah; persetujuan Sandi & Popo sebelum mulai

## Perbaikan review c3d5782 (2026-12-11)
Probe akun user 2026-12-11: `Nearest-rtcm3` mengirim observasi, 1006, dan ephemeris 1019/1020; vrs/imax/max tidak mencakup -0.5, 117.15.
- [x] R1: Satu thread mesin native; `close()` lama tidak bisa mematikan mesin baru
- [x] R2: `stop()` membatalkan `start()` yang masih menunggu jaringan; retry/pindah mountpoint tidak saling tabrak
- [x] R3: Pilihan Fix yang disengaja tidak diturunkan migrasi
- [x] R4: Peringatan tanpa ephemeris berdasarkan waktu (90 dtk), bukan 5 kB
- [x] R5: "Nearest" hanya dari nama mountpoint, bukan semua yang `nmea=1`
- [x] R6: Banner jarak base nyata dan banner tanpa akun
- [x] R7: "Corrected" hanya menerima akurasi ≤ 2 m
- [x] R8: Save tidak me-restart RTK tanpa perubahan; tes koneksi menjeda mesin
- [x] R9: Force full GNSS bisa dimatikan dari app
- [x] R10: Ganti stasiun base me-reset filter dan menunggu posisi base baru
- [x] R11: Probe mendengarkan lebih lama dan menampilkan jarak base
- [ ] **Checkpoint** (User, HP nyata): Float di tempat terbuka dengan `Nearest-rtcm3`

## Fase 2b — Pelajaran lapangan `nethunter-gnss` (2026-12-11)
- [x] L1: RINEX QZSS `J01`; waktu ambigu dibuang (11); loncatan jam (10)
- [x] L2: GGA dibekukan sampai pindah 2 km (4); kunci stasiun (5)
- [x] L3: Rekam koreksi dan data mentah otomatis (6)
- [x] L4: Rata-rata titik tahan pencilan (3); sebaran & jumlah sampel (8)
- [x] L5: Bandingkan dengan GPS HP (2)
- [x] L6: Tetap jalan saat layar mati / pindah app (1)
- [x] L7: Orbit harian BKG (9)
- [x] L8: Olah ulang di HP (7)
  - Hasil pada rekaman Xiaomi: sama dengan real-time (p50 3,1 m) ditambah ±35 detik posisi di awal karena orbit sudah lengkap; dengan koreksi sendiri olah ulang tidak lebih akurat, gunanya bila base lebih dekat/lebih lengkap. Bug yang ditemukan: LLI hilang dari RINEX bila carrier phase kosong (diperbaiki; rekaman lama tetap tanpa tanda itu).
  - Suite 1.588 hijau; analyze 0 error.
- [ ] **Checkpoint** (User, HP nyata): layar mati 5 menit tanpa jeda; titik 30 detik; olah ulang sesi

## Fase 2c — Hemat baterai & akun NTRIP (rincian di plan)
- [x] N1: Keluar akun yang bersih + logout Terestria menghentikan Phone RTK dan menghapus password NTRIP
- [x] N2: Simpan akun hanya bila diterima caster; status akun bertahan (← N1)
- [x] N3: Kartu akun: Authenticated, Check again, Switch account, Sign out (← N2)
- [ ] **Checkpoint 1** (User, HP nyata): sign in benar/salah, ganti user, sign out
- [x] N4: Tombol On/Off Phone RTK di peta dan Location Provider
- [x] N5: Peringatan saat masih menyala tanpa dipakai (tidak mati otomatis); tombol notifikasi benar-benar mematikan (← N4)
- [x] N6: Status "Force full GNSS" selalu terlihat, dengan cara mematikannya
- [ ] **Checkpoint 2** (User, HP nyata): baterai On vs Off 30 menit; peringatan; tracking layar mati

### Perbaikan review N1–N6 (2026-12-11, disetujui user: semua temuan + optional)
- [x] V1: Akun lama utuh bila penyimpanan gagal; Sign in memakai password yang diketik untuk daftar mountpoint; pesan error lama hilang setelah diterima
- [x] V2: Phone RTK tidak menyala tanpa akun; saklar punya Try again; uji `setPhoneRtkOn` / `ntripAccountChanged`
- [x] V3: App ditutup (Back di Android ≤ 11) dan tombol notifikasi menghentikan mesin langsung di native
- [x] V4: Akun NTRIP dihapus di langkah reset sendiri saat logout
- [x] V5: Semua aksi yang menghentikan mesin bertanya dulu saat tracking
- [x] V6: Folder sementara base `.gz` dihapus
- [x] V7: Peta pengambilan data bersih: Phone RTK hanya label di sebelah akurasi; saklar dan penjelasan di Location Provider (masukan user 2026-12-11)
- [x] V8: DB tidak lagi tertutup saat beberapa bagian membukanya bersamaan (instal baru)

## Fase 2d — Akurasi Phone RTK yang jujur (2026-12-11, disetujui user)
Temuan: pada rekaman Xiaomi akurasi yang tampil < 1 m padahal galatnya ±3,3 m (0 % di dalam angkanya). User: posisi bergeser pelan 10–20 m saat akurasi < 1 m, kembali benar saat koreksi putus.
- [x] A1: Akurasi Float/DGPS memuat galat HP yang tidak dilihat filter (≥ 3 m); Fix tetap
- [x] A2: Sinyal kembar (L1 C/A dan L1C) tidak saling menimpa
- [x] A3: GPS HP dipakai bila lebih akurat; batas beda posisi diperketat dari 15 m (← A1)
- [x] A4: Tracking Phone RTK tidak bolong selama GPS HP yang dipakai (← A3)
- [ ] A5: Syarat mutu: bawaan Phone RTK "Any"; teks tidak lagi menjanjikan < 2 m dari Float (← A1)
- [ ] **Menunggu user**: rekaman sesi yang bergeser 10–20 m, untuk mencari sumber fase yang melenceng. Setelan mesin (cek Doppler, batas fase, mulai ulang lebih cepat) sudah dicoba: tidak menolong.

### Ditunda (user 2026-12-11: "nanti saja", belum dikerjakan)
- [ ] GPS HP foreground (`PhoneGpsService`) tetap meminta posisi 1 Hz setelah keluar dari peta
  - Bukti: A22, `dumpsys location` di menu utama, provider Phone GPS, Phone RTK sudah berhenti. Dinyalakan di `LocationServiceV2.initialize`; tidak ada yang mematikannya saat layar ditutup.
  - Rencana: matikan 2 menit setelah tidak ada pemakai (peta, navigasi, kompas, layar lain); masuk lagi sebelum itu tidak menunggu.
  - Syarat: tidak dimatikan selama ada sesi tracking merekam. Jalur tracking terpisah (`BackgroundTrackingService` / `TrackingEngine`) tidak diubah. Phone RTK tetap tidak mati sendiri.
  - Uji: tracking berjalan, keluar peta > 2 menit, titik tetap masuk; posisi muncul lagi saat peta dibuka. Lalu coba di HP.
