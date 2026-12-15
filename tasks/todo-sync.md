# Todo: Sync lanjutan dari LociMap

Rencana: `tasks/plan-sync.md`. Spec: `tasks/spec-sync.md`.

## Fase 1 — Fondasi
- [x] T1 (terestria) Auto-sync dinyalakan sekali
- [x] T2 (gis-backend) `sync_level` + test kontrak app lama
- [x] T3 (terestria) Header `X-Terestria-Sync` + parser tahan key baru
- [x] Checkpoint 1 (flutter test 1659 hijau; gis-backend: test kontrak app lama hijau di PostGIS lokal, 15 kegagalan lama tidak bertambah)

## Fase 2 — Versi form
- [x] T4 (gis-backend) Versi form project + tabel versi
- [x] T5 (gis-backend) Versi form di record + status `outdated_form`
- [x] T6 (gis-dashboard) Label/filter "Old form"
- [x] T7 (terestria) DB v10, versi form di record dan push
- [x] Checkpoint 2

## Fase 3 — Perlu diperbaiki, record terhapus, akses dicabut
- [x] T8 (gis-backend) Reject + notifikasi
- [x] T9 (gis-dashboard) Tombol Reject, label Rejected, tombol Delete sesuai hak
- [x] T10 (terestria) Simpan status verifikasi dan kode penolakan upload
- [x] T11 (terestria) Layar Needs fixing + banner Home
- [x] T12 (gis-backend) Hapus: `updated_at`, hak DELETE, tombstone, 409, restore
- [x] T13 (terestria) Tombstone, 409, Discard / Send again
- [x] T14 (gis-backend) Keanggotaan, `projects/access`, 403/410 pada push
- [x] T15 (terestria) Akses dicabut: ekspor, hapus, view-only
- [x] Checkpoint 3

## Fase 4 — Riwayat dan notifikasi
- [x] T16 (gis-backend) Tabel riwayat + endpoint
- [x] T17 (terestria) Bagian History
- [x] T18 (gis-backend) Data notifikasi + `retrieve` 410
- [x] T19 (terestria) Notifikasi memicu unduh record
- [x] T20 Kontrak, seluruh test, APK debug
- [ ] Checkpoint akhir (bersama user): staging + uji HP

## Perbaikan hasil review (2026-12-15)
- [x] R1 (terestria) Cek akses project dijalankan di auto-sync / sync manual dan tarik data (dibatasi waktu)
- [x] R2 (terestria) Notifikasi yang membuka app dari keadaan mati: buka titik sesudah navigator siap
- [x] R3 (terestria) Tap notifikasi tidak menunggu sync yang sedang berjalan
- [x] R4 (gis-backend) `count_only` tanpa tanda hapus
- [x] R5 (gis-backend) Cek anggota sekali per project per request di `bulk_sync`
- [x] R6 (gis-backend) Migrasi `form_version` tanpa CHECK (tidak memindai `geoform_geodata`)

## Perbaikan crash Crashlytics (2026-12-15)
- [x] C1 Layer OSM: tile gagal saat offline tidak dilaporkan (NetworkTileProvider silenceExceptions)
- [x] C2 Crashlytics: error memuat gambar karena jaringan/pembatalan tidak dilaporkan; error gambar lain non-fatal
- [x] C3 Tambah titik manual saat peta belum siap: pakai pusat peta terakhir atau beri pesan
- [x] C4 Tile provider: tile cache rusak diunduh ulang / pakai cadangan; hanya tile valid yang disimpan
- [x] C5 Tombol "ikuti saya" & dialog download offline saat peta belum siap: tidak error
- [ ] C6 Pesan error di UI tidak menampilkan alamat backend
