# Implementation Plan: Sync lanjutan dari LociMap (fitur 1, 2, 3, 5, 6, 7, 8)

Spec: `tasks/spec-sync.md` dan `tasks/spec-sync-<id>.md` (semua disetujui user 2026-12-14). Todo: `tasks/todo-sync.md`.
Repo: terestria (`main`), gis-backend (`dev1`), gis-dashboard (`dev1`). Satu commit per tugas, di repo yang disentuh tugas itu.

## Keputusan arsitektur
- **Satu tanda versi** `X-Terestria-Sync: 2` dan satu helper server `sync_level(request)`. Semua perilaku baru yang bisa membingungkan app lama memeriksa helper ini. Tanpa header, test kontrak app lama harus tetap hijau.
- **Satu migrasi DB HP (v9 → v10)** untuk semua kolom baru (`form_version` di project dan record, status verifikasi, `lastSyncErrorCode`, `rejectedWhileEditing`, `deletedOnServer`, `accessLost`). Migrasi v10 boleh bertambah selama belum dirilis; setiap tambahan punya test upgrade v9 → v10.
- **Server: logika di modul murni** (`mobile/sync_level.py`, `mobile/form_versions.py`, `mobile/history.py`, `mobile/membership.py`) supaya bisa dites tanpa DB. Alur penuh di `tests_*_db.py`, yang jalan di CI karena PC ini tidak boleh membuat DB test.
- **Migrasi server hanya menambah:** kolom nullable atau bernilai default dan tabel baru, masing-masing dengan langkah mundur.
- **Hak hapus record** (perbaikan temuan) berlaku untuk semua app, karena menutup celah keamanan. App tidak pernah memanggil DELETE; yang terdampak hanya dashboard, yang ikut menyembunyikan tombolnya.

## Dependency graph
```
auto-sync-default (T1)
sync-compat (T2 server, T3 app)
  ├─ form-version (T4, T5 server → T6 dashboard, T7 app)
  │    └─ needs-fixing (T8 server → T9 dashboard, T10–T11 app)
  ├─ server-deleted (T12 server → T13 app)
  └─ access-lost (T14 server → T15 app)
needs-fixing + server-deleted
  ├─ record-history (T16 server → T17 app)
  └─ notify-refresh (T18 server → T19 app)
T20 dokumen kontrak + pemeriksaan akhir
```

## Tugas

### Fase 1 — Fondasi
- **T1 (terestria) auto-sync-default.** Migrasi sekali `auto_sync_default_on_v1`. File: `lib/services/settings_service.dart`, test baru. Verifikasi: `flutter test test/services/settings_auto_sync_default_test.dart`.
- **T2 (gis-backend) sync-compat server.** `mobile/sync_level.py`, `mobile/tests_sync_level.py`, `mobile/tests_old_app_contract.py` (murni) dan `mobile/tests_old_app_contract_db.py` (CI); cek konfigurasi proxy/deploy untuk header. Verifikasi: `manage.py check`, unittest murni.
- **T3 (terestria) sync-compat app.** Header di `ApiService`; `test/models/old_app_parser_test.dart`; helper fake server lama. Verifikasi: `flutter test`.

**Checkpoint 1:** semua test hijau; `manage.py check` bersih.

### Fase 2 — Versi form
- **T4 (gis-backend)** `Project.form_version`, tabel `geoform_project_form_versions`, migrasi + data migration versi 1, versi naik saat `form_fields` berubah (semua jalur simpan project). File: `models.py`, `migrations/0024_*`, `mobile/form_versions.py`, `serializers.py`/`views.py`, test.
- **T5 (gis-backend)** `GeoData.form_version`, validasi per versi, status `outdated_form`, pembaca status (ekspor, tile, statistik, backfill). Test kontrak app lama tetap hijau.
- **T6 (gis-dashboard)** label, warna, dan filter "Old form". Verifikasi: `tsc`, lint.
- **T7 (terestria)** DB v10 (kolom `form_version`), project menyimpan versi, record/draft/tracking mencatatnya, push mengirimnya, edit memperbarui versi.

**Checkpoint 2:** test ketiga repo hijau; test kontrak app lama hijau.

### Fase 3 — Perlu diperbaiki, record terhapus, akses dicabut
- **T8 (gis-backend)** status `rejected`, `POST geodata/{id}/reject/`, reset saat isi diedit, notifikasi `record_rejected` ke collector.
- **T9 (gis-dashboard)** tombol Reject + dialog alasan, label "Rejected", filter; tombol Delete hanya untuk yang berhak (pasangan T12).
- **T10 (terestria)** kolom status verifikasi, `lastSyncErrorCode`, `rejectedWhileEditing`; diisi dari pull dan respons push.
- **T11 (terestria)** `lib/utils/needs_fixing.dart`, layar Needs fixing, banner Home, tap notifikasi membuka layar itu.
- **T12 (gis-backend)** `soft_delete_geodata` (+`updated_at`) di semua jalur hapus; hak DELETE (semua app); dengan header: tombstone di pull, `409 deleted_on_server`, restore.
- **T13 (terestria)** penerapan tombstone (hapus otomatis atau tandai), 409, Discard/Send again di konflik dan Needs fixing.
- **T14 (gis-backend)** `mobile/membership.py`, `POST projects/access/`, dengan header: push `403 not_a_member` / `410 project_deleted`.
- **T15 (terestria)** cek akses sesudah pull, dialog ekspor (LocalBackupService per project), hapus, view-only, akses kembali.

**Checkpoint 3:** test semua repo hijau; APK debug ter-build.

### Fase 4 — Riwayat dan notifikasi
- **T16 (gis-backend)** tabel `geoform_geodata_history`, `mobile/history.py`, ditulis di semua jalur tulis dalam transaksi yang sama, `GET geodata/{id}/history/`.
- **T17 (terestria)** bagian History di detail record (online, offline, server lama).
- **T18 (gis-backend)** bentuk `data` notifikasi (string), `retrieve` 410 untuk record terhapus dengan header.
- **T19 (terestria)** `push_dispatcher.dart`: unduh record dari notifikasi (foreground, dibuka, awal), tap membuka record, entri inbox.
- **T20** kontrak `docs/sync-push-contract.md` + `docs/sync-delta-api-contract.md` (tabel per level), seluruh test ketiga repo, `flutter analyze`, APK debug, ringkasan untuk deploy.

**Checkpoint akhir:** deploy server ke staging dan uji di HP (app 4.6.3 dan app baru berdampingan), dilakukan bersama user. Push ke remote, deploy, dan rilis app menunggu persetujuan user.

## Risiko dan mitigasi
| Risiko | Dampak | Mitigasi |
|---|---|---|
| Test `_db` gis-backend tidak bisa dijalankan di PC ini | Tinggi | Logika di modul murni dengan unittest lokal; test `_db` ditulis untuk CI; uji di staging sebelum production |
| Hak hapus baru menyulitkan supervisor yang bukan pembuat project | Sedang | Dashboard menyembunyikan tombol dengan aturan yang sama; disebut jelas di ringkasan sebelum deploy |
| Tambah kolom di `geoform_geodata` (tabel besar) | Sedang | Kolom nullable tanpa default = perubahan metadata di PostgreSQL (cepat); data migration hanya untuk project |
| Penulisan riwayat menambah waktu push | Rendah | Satu INSERT per record di transaksi yang sama; `bulk_sync` memakai `bulk_create` |
| Proxy menyaring header baru | Sedang | Dicek di T2; tanpa header app baru tetap jalan seperti app lama |
| Notifikasi reject juga diterima app lama | Rendah | Notifikasi biasa (judul dan isi); tidak ada perilaku baru |

## Di luar lingkup
Sync tim, cek ulang record lama saat form berubah, reject massal, tab History di dashboard, view-only untuk project nonaktif.
