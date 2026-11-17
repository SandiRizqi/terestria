# Todo: Record tracking besar + Tracking Aktif seperti LociMap

Detail di `tasks/plan-tracking-large.md`. terestria `main`; T3 di gis-backend `dev1`. Baseline: `flutter test` 1166 · `flutter analyze` 0 error / 29 warning.

### Fase 0 — Segera
- [ ] T0: Cadangan GeoJSON + KML jejak user dari `gps/*.csv` export; pesan ke user: jangan uninstall / hapus data / hapus project sebelum update.

### Fase 1 — Record besar
- [ ] T1: Baca `points` besar bertahap (`substr` per 256 KB) di semua query geo_data — record lama yang terlanjur besar terbaca lagi tanpa migrasi.
- [ ] T1b: Daftar yang tidak menggambar geometri memakai query ringkas tanpa `points` (saran 5).
- [ ] T2: Satu baris bermasalah tidak menjatuhkan daftar / sync / "pending sync"; UI "N record tidak bisa dibuka".
- [ ] T3: gis-backend `dev1`: `DATA_UPLOAD_MAX_MEMORY_SIZE` 32 MB; push line 20 k titik diterima.
- [ ] T4: Timeout push geodata mengikuti ukuran payload (`uploadTimeoutFor`).

### Checkpoint A
- [ ] `flutter test` hijau; analyze tidak memburuk; test backend lokal + CI hijau.
- [ ] Emulator Android: record 20 k titik tampil di daftar & ter-sync ke backend dev.
- [ ] (User) Deploy backend dulu, lalu rilis app.
- [ ] (User, HP user tadi) update tanpa hapus data → record 19.167 titik tampil → Sync berhasil.

### Fase 2 — Tracking Aktif seperti LociMap
- [ ] T5: Ubin "Tracking" di beranda → panel Tracking Aktif; Open → peta koleksi data.
- [ ] T6: Gaya panel Tracking Aktif seperti LociMap design 15 (palet AppTheme terestria).

### Checkpoint B
- [ ] Test hijau; (User, di HP) ubin Tracking, panel baru, Open langsung ke peta koleksi data.
