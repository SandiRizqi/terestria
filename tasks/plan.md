# Rencana: Bawa perbaikan LociMap mobile ke terestria (nomor 1–9)

Status: disusun 2026-11-12. Branch: terestria **`main`**; satu task web di gis-dashboard **`dev1`**. gis-backend tidak diubah.
Plan sebelumnya: `tasks/plan-collectors-labels.md` / `tasks/todo-collectors-labels.md`; item yang belum selesai dibawa ke `tasks/todo.md`.

## Latar
LociMap mobile = impor terestria `71a2f24` (2026-11-02, M1 `04c805b`). terestria `main` belum berubah sejak itu, jadi perbaikan umum di LociMap mobile setelah impor belum ada di terestria. Rencana ini membawa 9 perbaikan umum (bukan workspace/billing/team sync/dark mode/desain LociMap).

**Cara membawa:** kode LociMap sudah berbeda (desain ulang, token warna dark mode, workspace), jadi **tidak di-cherry-pick**. Tiap task memakai commit LociMap sebagai acuan, ditulis ulang mengikuti kode terestria (AppTheme terestria, tanpa token LociMap), dengan test yang diadaptasi dari test LociMap.

## Daftar perbaikan & acuan

| # | Masalah di terestria | Acuan LociMap | Bukti di terestria |
|---|---|---|---|
| 1 | Field Ya/Tidak wajib hanya bisa dijawab "Yes" (validasi "must be checked"). Server sudah menerima `false` (`gis-backend/mobile/validation.py:23`). | `fd83da5` | `lib/utils/field_values.dart` (`fieldValueIssue`), `lib/widgets/dynamic_form.dart` (FormField checkbox) |
| 1w | Sama di web dashboard: edit atribut menolak "No"; input hanya kotak "Yes". | `fd83da5` (web) | gis-dashboard `components/mobilesurveyproject/fieldTypes.ts:199-200`, `components/FieldValueInput.tsx:229-234` |
| 2 | Navigasi meminta izin lokasi latar belakang → Android membuka halaman izin di luar app. | `be25142` | `lib/screens/navigation/navigation_screen.dart`, `lib/services/location_service_v2.dart` |
| 3 | Peta koleksi data tanpa posisi terbuka di Jakarta zoom 15; badge koordinat menampilkan Jakarta seolah lokasi nyata. | `ba09707`, `f29ea09`, `7fe1228`, test `1f943de` | `data_collection_screen.dart:107`, `:3441` (`LatLng(-6.2088, 106.8456)`) |
| 3n | Peta notifikasi terbuka di Jakarta. | `461b120` | `notification_map_screen.dart:88`, `:1665` |
| 4 | "Open" di panel Tracking Aktif membuka daftar data, bukan peta koleksi data project itu. | `945efc3` | `menu_screen.dart`, `projects_screen.dart`, `project_detail_screen.dart` |
| 5 | Label layer tidak tampil di peta Navigasi. | `5e61cc6` | `navigation_screen.dart` (label field diabaikan) |
| 6 | Hapus layer hanya dari bawah sheet Edit Style. | `7dca30b` | `lib/screens/layers/layers_screen.dart` |
| 7 | Basemap cloud ber-URL sama dengan bawaan ditandai "Added", tidak bisa ditambah. | `fc71880` | `lib/models/basemap_model.dart`, `lib/widgets/basemap/cloud_basemap_dialog.dart` |
| 8 | Tombol Insert/Delete editor geometri terpotong di HP sempit. | `25e1a53` | `lib/screens/project/geometry_editor_screen.dart` |
| 9 | Pesan backup menyebut nama tombol yang salah. | `c6f387a` | `lib/widgets/backup/backup_actions.dart` |

## Keputusan desain
1. **Ya/Tidak wajib** = harus dijawab: tampil sebagai pilihan **Yes / No** yang awalnya kosong; jawaban mana pun lolos; field opsional tetap checkbox seperti sekarang. Nilai tersimpan tetap `true`/`false` (server tidak berubah).
2. **Titik awal peta** dipusatkan di satu helper `lib/utils/map_center.dart` (sama dengan LociMap): PDF bergeoreferensi → tengahnya; ada posisi → posisi zoom 15; tidak ada → ikhtisar Indonesia zoom 5. Posisi pertama yang datang belakangan memindahkan kamera **sekali**, kecuali user sudah menggeser peta. Badge koordinat menulis "No location yet" sampai peta digeser atau posisi datang.
3. **Tambah point tidak berubah**: perbaikan peta hanya kamera & badge (titik tetap dari GPS / pusat peta seperti sekarang).
4. Setiap task = satu commit + test; `flutter analyze` tidak memburuk.

## Dependency graph
```
T1 Ya/Tidak wajib (app) ── T2 Ya/Tidak wajib (web dashboard, dev1)      [independen dari yang lain]
T3 map_center + peta koleksi data ── T4 badge "No location yet" + pusat nyata
                                  └─ T5 peta notifikasi
T6 izin Navigasi ── T8 label di peta Navigasi                          [sama-sama navigation_screen]
T7 Open dari Tracking Aktif · T9 hapus layer · T10 basemap cloud · T11 tombol editor geometri · T12 pesan backup
```

## Tasks

### Fase 1 — Data & kerja lapangan (prioritas tinggi)
**T1 — App: Ya/Tidak wajib bisa dijawab "No".** (S)
- AC: `fieldValueIssue` checkbox wajib: `true`/`false` lolos, kosong → "is required" (tidak lagi "must be checked"); form: field wajib tampil `Yes`/`No` (SegmentedButton) awalnya kosong, validator "Choose Yes or No", tersimpan `true`/`false`; field opsional tetap CheckboxListTile; mode pinned tetap read-only; nilai lama `"true"`/`1` tetap terbaca Yes.
- Verifikasi: unit `test/utils/field_values_test.dart`; widget test dynamic form (wajib: kosong ditolak, pilih No → tersimpan `false`; opsional tetap checkbox); `test/services/field_safety_test.dart` disesuaikan bila mengandalkan "must be checked".
- Files: `lib/utils/field_values.dart`, `lib/widgets/dynamic_form.dart`, test.

**T2 — Web dashboard (gis-dashboard `dev1`): Ya/Tidak wajib bisa "No".** (S)
- AC: `fieldTypes.ts` checkbox wajib lolos untuk `true`/`false`, kosong → "is required"; `FieldValueInput` field wajib = pilihan Yes/No awalnya kosong, opsional tetap checkbox; builder: default "No" untuk checkbox wajib tetap `false`.
- Verifikasi: `npm test` (fieldTypes.test.mjs), `tsc` baseline, lint per file vs HEAD, `next build`.
- Files: `components/mobilesurveyproject/fieldTypes.ts`, `components/FieldValueInput.tsx`, builder state bila ada default checkbox, test.

**T3 — Peta koleksi data tanpa posisi membuka ikhtisar Indonesia.** (M)
- AC: helper `lib/utils/map_center.dart` (`mapStart`, `moveToLateFix`, konstanta zoom); kamera awal: PDF → tengahnya, posisi → zoom 15, tanpa posisi → Indonesia zoom 5; fix pertama yang telat memindahkan kamera sekali kecuali user sudah menggeser; tidak ada koordinat Jakarta tersisa di `data_collection_screen.dart`.
- Verifikasi: unit `test/utils/map_center_test.dart`; screen test `test/screens/collector_map_start_test.dart` (tanpa izin/GPS → ikhtisar; fix telat → pindah; user geser → tidak dipindah).
- Files: `lib/utils/map_center.dart`, `lib/screens/data_collection/data_collection_screen.dart`, test.

**T4 — Badge koordinat: pusat peta nyata saat dibuka, "No location yet" tanpa posisi.** (S)
- AC: badge memakai pusat awal yang sama dengan peta di frame pertama lalu sinkron dari kamera di `onMapReady`; saat ikhtisar tanpa posisi badge menulis "No location yet" sampai peta digeser atau posisi datang; tombol Add point tidak berubah.
- Verifikasi: unit `map_center_test.dart` (fungsi teks/pusat badge); screen test badge.
- Files: `data_collection_screen.dart`, `map_center.dart`, test.

**T5 — Peta notifikasi tidak berpusat di Jakarta.** (S)
- AC: buka di ikhtisar Indonesia; pindah ke posisi user sekali setelah diketahui, kecuali sudah fit ke geometri notifikasi / rute, atau user sudah menggeser.
- Verifikasi: test logika (helper `moveToLateFix`) + `flutter test`; tidak ada Jakarta tersisa di `notification_map_screen.dart`.
- Files: `lib/screens/notifications/notification_map_screen.dart`, test.

**T6 — Navigasi tidak meminta izin lokasi latar belakang.** (S)
- AC: layar Navigasi meminta izin lokasi "saat dipakai" saja; tidak memanggil permintaan `always`/latar belakang; pelacakan/koleksi data yang butuh latar belakang tidak berubah.
- Verifikasi: `test/screens/navigation_permission_test.dart`.
- Files: `navigation_screen.dart`, `location_service_v2.dart`, test.

**T7 — "Open" di panel Tracking Aktif membuka peta koleksi data.** (S)
- AC: dari panel Tracking Aktif (beranda & daftar project), "Open" membuka peta koleksi data untuk sesi project itu di atas daftar datanya, sehingga Back kembali ke daftar data.
- Verifikasi: widget test di `test/screens/project_detail_layout_test.dart` (atau test panel).
- Files: `menu_screen.dart`, `projects_screen.dart`, `project_detail_screen.dart`, test.

**Checkpoint A** — `flutter test` hijau; analyze 0 error, warning tidak bertambah; `grep` tidak menemukan `-6.2088` di `lib/`; gis-dashboard test/tsc/lint/build hijau; (User, di HP) form Ya/Tidak wajib, buka peta tanpa GPS / dalam gedung, Navigasi tanpa halaman izin latar belakang, Open dari Tracking Aktif.

### Fase 2 — Kenyamanan (prioritas sedang–rendah)
**T8 — Label layer di peta Navigasi.** (S)
- AC: `layerLabelAnchors` di `lib/widgets/map/layer_label_marker.dart` (point, titik tengah line, centroid polygon, satu per bagian multi-geometri); peta Navigasi menampilkan label field layer memakai `buildLayerLabelMarker`.
- Verifikasi: unit `test/widgets/map/layer_label_marker_test.dart` (anchor per tipe geometri).
- Files: `layer_label_marker.dart`, `navigation_screen.dart`, test.

**T9 — Menu ⋮ di kartu layer: Edit style & Delete layer.** (S)
- AC: tiap kartu di layar Layers punya menu ⋮ (Edit style, Delete layer) dengan konfirmasi yang sama seperti sekarang.
- Verifikasi: widget test di `test/screens/template_screens_test.dart`.
- Files: `lib/screens/layers/layers_screen.dart`, test.

**T10 — Basemap cloud ber-URL sama dengan bawaan bisa ditambahkan.** (XS)
- AC: penanda "Added" di dialog basemap cloud hanya untuk basemap cloud yang sudah ditambahkan, bukan basemap bawaan dengan URL sama.
- Verifikasi: unit `test/models/basemap_cloud_added_test.dart`.
- Files: `basemap_model.dart`, `cloud_basemap_dialog.dart`, test.

**T11 — Tombol editor geometri tidak terpotong.** (XS)
- AC: di lebar 320–360 px "Move here" satu baris sendiri, Insert & Delete berbagi baris berikutnya; tidak ada teks terpotong.
- Verifikasi: widget test `test/screens/geometry_editor_buttons_test.dart` (lebar 320).
- Files: `geometry_editor_screen.dart`, test.

**T12 — Pesan backup tidak menyebut tombol yang salah.** (XS)
- AC: pesan yang dipakai dua tombol berbeda tidak menyebut nama tombol tertentu.
- Verifikasi: `test/widgets/backup_actions_test.dart`.
- Files: `backup_actions.dart`, test.

**Checkpoint B (selesai)** — `flutter test` hijau; analyze 0 error, warning tidak bertambah; (User, di HP) label di Navigasi, hapus layer dari menu, tambah basemap cloud, editor geometri di HP sempit.

## Risiko & mitigasi
| Risiko | Dampak | Mitigasi |
|---|---|---|
| Kode LociMap sudah berbeda (desain/dark mode) → port salah tempel | Sedang | Tulis ulang per task di atas kode terestria; test diadaptasi dari LociMap; tidak cherry-pick |
| Data lama checkbox wajib bernilai `false` dulu dianggap tidak valid, kini valid | Rendah | Sesuai perilaku server (sudah menerima `false`); hanya melonggarkan validasi lokal |
| Kamera tidak pindah ke posisi karena dianggap "user menggeser" | Sedang | Logika di helper murni + test (fix telat, geser, PDF) |
| Perubahan izin Navigasi memutus pelacakan latar belakang | Tinggi bila salah | Hanya jalur layar Navigasi; tracking/koleksi data tidak disentuh; test izin |

## Di luar cakupan
Fitur khusus LociMap: workspace & akun, billing, team sync (M9), Needs fixing / penolakan supervisor, versi form, riwayat record, pengosongan foto, dark mode, desain ulang. Keputusan produk (watermark default menyala, Advanced settings, Auto-sync untuk semua) tidak dikerjakan kecuali diminta.
