# Implementation Plan: Port fitur LociMap (kompas, keamanan, dark mode, DB v9)

Spec: `tasks/spec-locimap-port.md` (disetujui 2026-12-09). Todo: `tasks/todo-locimap-port.md`.
Sumber kode: `D:\Developments\locimap\mobile` (hanya dibaca, tidak diubah).

## Overview
Empat modul yang saling bebas, dikerjakan berurutan P1 → P2 → P3 → P4, masing-masing diakhiri
checkpoint uji di HP oleh user. Kode LociMap disalin per file lalu disesuaikan (warna `AppTheme`
Terestria, sumber posisi Phone RTK, teks "Terestria"), bukan cherry-pick.

## Architecture Decisions
- **Kompas di belakang antarmuka sensor** (`HeadingSource`, `MotionSource`, `PressureSource`) seperti
  LociMap, supaya semua logika diuji dengan sumber palsu. `flutter_compass` tetap dipakai untuk heading;
  `sensors_plus` untuk magnetometer, accelerometer, barometer.
- **Posisi kompas memakai helper RTK generik** `LocationServiceV2.isRtkStreaming` /
  `trackRtkLocation()` yang sudah ada, jadi Phone RTK dan Emlid ditangani satu jalur; fallback GPS HP
  membaca `Position` langsung (butuh `altitudeAccuracy`, `speed`, `floor`).
- **Format koordinat & sudut**: helper baru `coordinate_formats.dart`/`angles.dart` disalin; UTM
  memanggil `utmZone(...).forward` di `prj_projection.dart` (tidak menduplikasi rumus).
- **Token**: `TokenStore` kecil di atas `flutter_secure_storage`, bisa dipalsukan di test;
  `AuthService` satu-satunya pemakai. `KeystoreSecretStore` (NTRIP) tidak disentuh.
- **Dark mode**: `AppTheme.darkMode` (`ValueNotifier<bool>`) + token jadi getter `_pick(light, dark)`;
  `LightPalette` const untuk `ThemeData`. `SettingsService` menghitung mode efektif dari
  `ThemeMode` + kecerahan sistem. Penghapusan `const` di 79 tempat bersifat mekanis, dipecah per
  kelompok layar supaya diff bisa direview.
- **DB v9**: persis keputusan D1–D7 LociMap `plan-geometry.md`, versi 8 → 9. `GeoDataStore` dibuat
  dulu di atas skema v8 (refactor murni), baru skema berubah — supaya migrasi adalah perubahan kecil
  di satu file.

## Dependency graph
```
P1  C1 sensor & matematika ─┬─ C2 controller + posisi + format
                            └──────────┬── C3 layar kompas (menu)
                                       ├── C4 sheet dari peta collect & navigasi
                                       ├── C5 arah ke tujuan
                                       └── C6 kunci azimuth → form + clinometer
P2  S1 token secure storage    S2 backup Android
P3  D1 setting Theme ── D2 token AppTheme getter ── D3/D4 sweep layar ── D5 cek golden + sisa warna
P4  G0 SQLite FFI ── G1 GeoDataStore (v8) ── G2 skema v9 + migrasi ── G3 daftar tanpa koordinat
                                                                  └── G4 peta per area layar
                                                                  G5 rilis 4.6.0
```

## Task List

### Fase P1 — Kompas
- C1 Sensor & matematika (M)
- C2 Controller, posisi, format koordinat, prefs (M)
- C3 Layar Compass dari menu utama (M)
- C4 Sheet kompas dari peta collect & navigasi (S)
- C5 Arah & jarak ke tujuan (S)
- C6 Kunci azimuth/kemiringan → form, tab clinometer (M)

**Checkpoint P1 (user):** kompas di HP dibandingkan dengan kompas fisik/app lain; utara sejati vs
magnetik; NA tampil saat sensor tidak ada; azimuth masuk ke field form.

### Fase P2 — Keamanan
- S1 Token login di Keystore/Keychain + pindah otomatis + hapus saat logout/reset (M)
- S2 Backup Android dimatikan (XS)

**Checkpoint P2 (user):** update APK di atas versi lama → tetap login; logout → login ulang normal.

### Fase P3 — Dark mode
- D1 Setting Theme System/Light/Dark (S)
- D2 Token `AppTheme` ikut mode + rebuild saat ganti (M)
- D3 Sweep layar: collect, navigasi, widget peta, tracking (M)
- D4 Sweep layar: project, layers, basemap, settings, notifikasi, dialog lain (M)
- D5 Cek golden terang/gelap layar utama + perbaiki sisa (S)

**Checkpoint P3 (user):** semua layar utama dalam mode gelap; ganti mode saat mengisi form tidak
menghilangkan isian.

### Fase P4 — DB v9
- G0 Test SQLite sungguhan (S)
- G1 Satu pintu `GeoDataStore`, skema tetap v8 (M)
- G2 Skema v9 + migrasi + cadangan file + statistik (M, **risiko tinggi**)

**Checkpoint P4-A (user, wajib sebelum lanjut):** APK lama berisi data → upgrade → semua record
(titik, garis, poligon, tracking panjang, belum ter-sync, konflik) utuh dan ter-sync.

- G3 Daftar record & hitungan tanpa koordinat (S)
- G4 Peta collect & navigasi memuat per area layar (M)
- G5 Versi 4.6.0 (XS, setelah user setuju rilis)

**Checkpoint P4-B:** project besar terbuka cepat; tidak ada regresi peta/sync/ekspor.

## Risks and Mitigations
| Risiko | Dampak | Mitigasi |
|---|---|---|
| Migrasi v9 gagal di HP user → data terlihat hilang | Tinggi | Transaksi `onUpgrade` + salinan `.pre-v9.bak`; test FFI dengan data v8 nyata (baris rusak, 20k titik); checkpoint P4-A sebelum rilis |
| Hapus `const` di 77 file menimbulkan regresi tampilan | Sedang | Dipecah D3/D4; golden sementara terang/gelap; analyze tidak memburuk |
| `flutter_secure_storage` gagal baca (Keystore rusak setelah restore) | Sedang | Gagal baca = diminta login ulang, bukan crash; data lokal tidak disentuh |
| Sensor berbeda tiap HP (tanpa barometer/magnetometer) | Rendah | Semua angka NA bila sensor tidak ada; status `unavailable` |
| `sensors_plus`/`flutter_secure_storage` bentrok versi dengan paket lain | Rendah | Cek `flutter pub get` + build APK di task pertama yang menambah paket |
| Teks/warna LociMap ikut tersalin | Rendah | Grep `LociMap\|locimap\|teal` di `lib/` sebagai bagian verifikasi tiap task |

## Open Questions
Tidak ada (semua dijawab di spec §10).
