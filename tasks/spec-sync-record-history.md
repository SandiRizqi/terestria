# Spec: record-history (fitur 6)

Bagian dari [spec-sync.md](spec-sync.md). Bergantung pada `needs-fixing` dan `server-deleted` (aksi reject, delete, dan restore yang dicatat).

## Tujuan
Di detail sebuah titik, surveyor dan supervisor bisa melihat siapa melakukan apa dan kapan: dibuat, diedit (field apa yang berubah), dihapus, dikirim ulang, diverifikasi, atau ditolak beserta alasannya. Penolakan lama tidak hilang saat ada keputusan baru.

## Desain

### gis-backend
- Tabel baru `geoform_geodata_history`:
  - `geodata` (FK, index), `at` (jam server), `actor` (FK user, null);
  - `source`: `app` | `web` | `system`;
  - `action`: `created`, `updated`, `deleted`, `restored`, `verified`, `rejected`, `resubmitted`;
  - `status_before`, `status_after`, `note`;
  - `changes` (JSON): field form `{label: [lama, baru]}`, `points_moved` (bool), `photos` `{added: n, removed: n}`, `style_changed` (bool).
- Ditulis di **transaksi yang sama** dengan perubahan record, lewat satu helper `record_history(...)`, di semua jalur tulis: push (create, update, `bulk_sync`), `update` dari web, `verify`, `reject`, `soft_delete_geodata`, restore. `resubmitted` = update oleh collector pada record yang sedang `rejected`, `invalid`, atau `outdated_form`.
- Sumber ditentukan dari endpoint: push lewat `/mobile/geodata/` (create, `bulk_sync`) = `app`, dengan atau tanpa header; `update` (PUT/PATCH), `verify`, `reject`, dan hapus dari dashboard = `web`; proses otomatis = `system`.
- Nilai panjang dipotong ke 500 karakter. Foto hanya dihitung; key dan URL tidak disimpan.
- Push yang tidak mengubah apa pun (kirim ulang data sama) tidak menulis baris.
- `GET /mobile/geodata/{mobile_id}/history/` → `{"success": true, "history": [...]}`, terbaru dulu, maks. 200 baris. Hak lihat = hak lihat record (anggota project atau pembuat). Actor dikirim sebagai `{username, name}`.
- Tidak ada backfill: riwayat mulai sejak fitur dirilis.

### gis-dashboard
Tidak di modul ini (lihat pertanyaan terbuka).

### terestria
- Bagian **History** di detail record. Diunduh saat dibuka; tidak disimpan di HP.
- Offline → "Connect to the internet to see the history." Server lama (404) → bagian disembunyikan.
- Satu baris per kejadian: kalimat (mis. "Rejected by Budi on the web"), waktu, catatan, perubahan field (lama → baru).
- Record yang belum pernah terkirim: bagian tidak tampil.

## Kompatibilitas
Hanya tabel dan endpoint baru. Kiriman dari app lama ikut tercatat, karena penulisan riwayat ada di jalur push yang juga dipakai app lama. Respons push tidak berubah.

## Kriteria selesai
- [ ] Setiap jalur tulis menulis tepat satu baris dengan `action`, `changes`, dan status yang benar; gagal tulis riwayat menggagalkan transaksi (tidak ada perubahan tanpa riwayat).
- [ ] Push yang tidak mengubah apa pun tidak menulis baris.
- [ ] Endpoint: urutan, batas, hak akses.
- [ ] HP: tampil online, pesan offline, tersembunyi untuk server lama dan record lokal.

## Test
- gis-backend: `tests_history.py` (hitung `changes`, pemotongan, pemetaan action, murni), `tests_history_db.py` (semua jalur tulis, endpoint, hak).
- terestria: parser, service (online, offline, 404), widget bagian History.

## Keputusan (user 2026-12-14)
1. Riwayat disimpan selamanya.
2. Tab History di dashboard: nanti (di luar lingkup).
