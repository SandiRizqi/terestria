# Rencana: Collectors tersimpan dari HP + label layer tidak terpotong

Status: disusun 2026-10-30 dari hasil review (collectors tidak tersimpan setelah ditambah dari HP; label layer terpotong). Branch: **`main`** (mobile dikerjakan di `main`; web FE/BE di `dev1`).
Plan sebelumnya: `tasks/plan-template-restyle.md` / `tasks/todo-template-restyle.md`; item manual yang belum selesai dibawa ke `tasks/todo.md`.
Backend (`gis-backend`) **tidak diubah**: `PATCH /mobile/projects/{id}/` untuk pembuat project sudah benar (`mobile/serializers.py:170-197`).

## Temuan review (dasar rencana)

| # | Temuan | Lokasi | Status |
|---|---|---|---|
| 1 | Simpan collectors = `PATCH /mobile/projects/{id}/` langsung ke server; lokal hanya disimpan bila server menerima. Project yang **belum ada di server** (belum pernah sync) → 404 → snackbar "Not found." dan collectors **hilang** (tidak tersimpan di mana pun). Sync project tidak membawa `collectors` (`projectPayload`). | `lib/widgets/project/manage_collectors_dialog.dart:159`, `lib/services/collector_service.dart:73`, `lib/services/sync_service.dart:387-401` | Terbukti dari kode |
| 2 | User melapor collectors tetap tidak tersimpan untuk project yang **sudah** di-sync. Kode app & backend untuk jalur itu benar; penyebab belum diketahui. Saat ini status HTTP & isi respons gagal **tidak dicatat** di log diagnostik, jadi tidak bisa dilacak dari HP. | `collector_service.dart:83-92` | Perlu bukti (pesan error / log / cek DB read-only) |
| 3 | Label layer: `Marker(width: 32)` + `maxWidth: 32`, tinggi 20 → label > ±5 karakter dipotong "…". Kode sama disalin di dua layar; versi koleksi data masih `withOpacity` (deprecated). | `lib/screens/data_collection/data_collection_screen.dart:967`, `lib/screens/notifications/notification_map_screen.dart:904` | Terbukti dari kode |

## Keputusan desain
1. **Collectors tetap lewat PATCH** (bukan ditambahkan ke payload sync): salinan lama di HP tidak menimpa perubahan collectors dari dashboard web.
2. **Project belum ada di server → kirim project dulu, lalu ulangi PATCH sekali.** Memakai `SyncService.syncProject` yang sudah ada. Bila kirim project gagal (offline / ditolak), dialog tetap terbuka dengan pesan yang menjelaskan tindakan (mis. "Sambungkan internet lalu simpan lagi"), daftar yang dipilih tidak hilang.
3. **Pesan gagal yang jelas + tercatat**: status HTTP dan cuplikan respons masuk log diagnostik (`logWarn`, tag `CLOUD`) supaya kasus #2 bisa dilacak dari "Export log" di HP.
4. **Label layer**: satu widget bersama; lebar mengikuti teks (diukur `TextPainter`) + padding, maks **160 px**; lebih panjang → **2 baris**, baru "…" setelah baris kedua; tetap mengapung di atas titik (anchor bawah-tengah). Ukuran font/warna sama seperti sekarang.

## Dependency graph
```
T1 CollectorService: status + pesan + log ──► T2 Dialog: push project lalu ulangi (404)
                                               │
T3 (butuh bukti user) penyebab kasus "sudah sync" ◄── log dari T1
T4 widget label bersama + ukur ──► T5 pakai di peta koleksi data ──► T6 pakai di peta notifikasi
```

## Tasks

### Fase 1 — Collectors
**T1 — Hasil simpan collectors membawa status, pesan jelas, dan tercatat di log.**
- AC: `CollectorUpdateResult` punya `statusCode` (null bila koneksi gagal); fungsi murni `collectorSaveErrorMessage(statusCode, body)` → 404 "Project ini belum ada di server…", 403 "Hanya pembuat project…", 401 sesi habis, koneksi/timeout "Tidak ada koneksi…", lainnya pesan server atau umum; respons gagal dicatat `logWarn` (status + cuplikan ≤200 karakter, tanpa token).
- Verifikasi: unit test pesan per status; `flutter test`; `flutter analyze` tidak memburuk (baseline 0 error / 29 warning).
- Files: `lib/services/collector_service.dart`, `test/services/collector_service_test.dart` (baru). Ukuran: S.

**T2 — Dialog collectors: project belum di server → kirim project dulu, lalu simpan collectors.**
- AC: Save → PATCH; bila 404 → `syncProject(project)` (hook test `syncProject`) → berhasil → PATCH diulang **sekali** → sukses: simpan lokal + dialog tertutup seperti sekarang; push gagal / PATCH ulang gagal → dialog tetap terbuka, daftar pilihan tetap, snackbar pesan dari T1; status selain 404 tidak memicu push. Indikator saving tetap tampil selama dua langkah.
- Verifikasi: widget test di `test/widgets/manage_collectors_dialog_test.dart` (404→push→sukses; 404→push gagal; 403 tanpa push; sukses langsung tanpa push); `flutter test`.
- Files: `lib/widgets/project/manage_collectors_dialog.dart`, test. Ukuran: S–M.

**Checkpoint A** — test hijau; analyze tidak memburuk; (User, di HP) buat project baru → tambah collector **sebelum** sync → tersimpan; project yang sudah sync → tambah collector → tersimpan, cek di HP collector/dashboard.

**T3 — (diblokir: butuh bukti) penyebab collectors tidak tersimpan pada project yang sudah di-sync.**
- Butuh salah satu: pesan yang muncul setelah Save, log diagnostik HP setelah T1 terpasang, atau izin cek DB production **read-only** (`SELECT` collectors project itu).
- AC: penyebab ditemukan + test reproduksi + perbaikan; atau terbukti tertutup oleh T2.

### Fase 2 — Label layer
**T4 — Widget label layer bersama dengan ukuran mengikuti teks.**
- AC: `lib/widgets/map/layer_label_marker.dart`: fungsi `layerLabelSize(String label, {TextScaler?})` (murni, `TextPainter`) → lebar = teks + padding, dibatasi 160; teks yang lebih panjang → tinggi 2 baris; `buildLayerLabelMarker(LatLng, String)` → `Marker` dengan ukuran itu + jarak 12 ke titik, anchor bawah-tengah, `maxLines: 2`, `ellipsis` hanya setelah baris kedua; `withValues(alpha:)`.
- Verifikasi: unit test ukuran (label pendek ≥ lebar teks & < 160; label panjang = 160 & 2 baris; teks kosong/1 huruf tetap punya lebar minimum); widget test label 25 karakter tampil utuh (tanpa "…") dan label sangat panjang dipotong di baris 2.
- Files: `lib/widgets/map/layer_label_marker.dart`, `test/widgets/layer_label_marker_test.dart`. Ukuran: S.

**T5 — Peta koleksi data memakai label bersama.**
- AC: `_buildLabelMarker` di `data_collection_screen.dart` diganti pemanggilan widget bersama (semua 6 titik pemanggilan: point, multipoint, line, multiline, polygon, multipolygon); tidak ada perubahan lain di layar.
- Verifikasi: `flutter test`; analyze; (User, di HP) layer dengan label panjang.
- Files: `lib/screens/data_collection/data_collection_screen.dart`. Ukuran: XS.

**T6 — Peta notifikasi memakai label bersama.**
- AC: `_buildLabelMarker` di `notification_map_screen.dart` diganti widget bersama; duplikat dihapus.
- Verifikasi: `flutter test`; analyze.
- Files: `lib/screens/notifications/notification_map_screen.dart`. Ukuran: XS.

**Checkpoint B (selesai)** — `flutter test` hijau; `flutter analyze` 0 error, warning tidak bertambah; (User, di HP) label pendek/sedang/panjang di peta koleksi data dan peta notifikasi: utuh, tidak tumpang tindih dengan titik.

## Risiko & mitigasi
| Risiko | Dampak | Mitigasi |
|---|---|---|
| Push project otomatis dari dialog mengirim perubahan form lokal yang belum di-sync | Sedang | Hanya pembuat project yang bisa membuka simpan collectors (server juga cek pembuat); sama dengan menekan Sync; hanya terjadi bila server menjawab 404 |
| Label 160 px bertumpuk di peta padat | Sedang | Maks 160 + 2 baris; label tetap di atas titik; bila masih ramai, opsi lanjutan: sembunyikan label di zoom rendah (di luar cakupan) |
| Pengukuran teks beda di HP (skala font sistem) | Rendah | `layerLabelSize` menerima `TextScaler` dari `MediaQuery`; test dengan skala 1.0 dan 1.3 |
| Penyebab kasus "sudah sync" (#2) bukan di jalur yang diperbaiki | Sedang | T3 eksplisit; log dari T1 membuatnya bisa dilacak |

## Di luar cakupan
- Mengubah backend atau payload sync project.
- Label di peta navigasi (tidak menampilkan label layer).
- PPT riwayat bug (diminta terpisah; dibuat setelah rencana ini atau sesuai arahan user).
