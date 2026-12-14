# Todo: Sync lanjutan dari LociMap

Rencana: `tasks/plan-sync.md`. Spec: `tasks/spec-sync.md`.

## Fase 1 — Fondasi
- [x] T1 (terestria) Auto-sync dinyalakan sekali
- [x] T2 (gis-backend) `sync_level` + test kontrak app lama
- [x] T3 (terestria) Header `X-Terestria-Sync` + parser tahan key baru
- [x] Checkpoint 1 (flutter test 1659 hijau; gis-backend: test kontrak app lama hijau di PostGIS lokal, 15 kegagalan lama tidak bertambah)

## Fase 2 — Versi form
- [ ] T4 (gis-backend) Versi form project + tabel versi
- [ ] T5 (gis-backend) Versi form di record + status `outdated_form`
- [ ] T6 (gis-dashboard) Label/filter "Old form"
- [ ] T7 (terestria) DB v10, versi form di record dan push
- [ ] Checkpoint 2

## Fase 3 — Perlu diperbaiki, record terhapus, akses dicabut
- [ ] T8 (gis-backend) Reject + notifikasi
- [ ] T9 (gis-dashboard) Tombol Reject, label Rejected, tombol Delete sesuai hak
- [ ] T10 (terestria) Simpan status verifikasi dan kode penolakan upload
- [ ] T11 (terestria) Layar Needs fixing + banner Home
- [ ] T12 (gis-backend) Hapus: `updated_at`, hak DELETE, tombstone, 409, restore
- [ ] T13 (terestria) Tombstone, 409, Discard / Send again
- [ ] T14 (gis-backend) Keanggotaan, `projects/access`, 403/410 pada push
- [ ] T15 (terestria) Akses dicabut: ekspor, hapus, view-only
- [ ] Checkpoint 3

## Fase 4 — Riwayat dan notifikasi
- [ ] T16 (gis-backend) Tabel riwayat + endpoint
- [ ] T17 (terestria) Bagian History
- [ ] T18 (gis-backend) Data notifikasi + `retrieve` 410
- [ ] T19 (terestria) Notifikasi memicu unduh record
- [ ] T20 Kontrak, seluruh test, APK debug
- [ ] Checkpoint akhir (bersama user): staging + uji HP
