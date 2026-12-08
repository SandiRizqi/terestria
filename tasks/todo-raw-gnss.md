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
- [ ] T9: `LocationProvider.rawGnss` + `TrackSource.rawGnss`, gating fix, rata-rata capture, 8 desimal, fallback + test
- [ ] T10: Tab Solusi & Koreksi/Base + banner peta + widget test
- [ ] **Checkpoint B** (User, lapangan): Fix/Float terbuka vs kanopi vs Emlid; tracking; offline → online

## Fase 3 — PPK server
- [ ] Plan terpisah; persetujuan Sandi & Popo sebelum mulai
