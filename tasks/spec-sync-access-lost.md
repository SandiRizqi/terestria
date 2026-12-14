# Spec: access-lost (fitur 5)

Bagian dari [spec-sync.md](spec-sync.md). Bergantung pada `sync-compat`.

## Masalah
Bila surveyor dikeluarkan dari project, atau project dihapus, HP tidak tahu. Project tetap bisa diisi, dan push tetap diterima (server sekarang tidak memeriksa keanggotaan saat push). Akibatnya data masuk ke project yang bukan haknya, atau masuk ke project terhapus dan tidak terlihat siapa pun.

## Definisi
**Anggota project** = pembuat project (`created_by`), collector project (`collectors`), anggota grup aktif yang memuat project (`ProjectGroup.access_by`), atau superuser.

## Desain

### gis-backend
- `POST /mobile/projects/access/` body `{"ids": [...]}` (maks. 500) → `{"success": true, "data": {"<id>": "member" | "not_member" | "deleted" | "unknown"}}`. `unknown` = id tidak ada di server (project lokal yang belum pernah terkirim).
- Push geodata **dengan header**:
  - project terhapus → `410` `{"error_code": "project_deleted"}`;
  - bukan anggota → `403` `{"error_code": "not_a_member"}`.
  - **Tanpa header**: seperti sekarang (tanpa pemeriksaan).
- Push project (`POST /projects/`) tidak berubah; aturan pemilik sudah ada (`not_project_owner`).

### terestria
- Sesudah pull project (manual dan auto-sync), app memanggil `projects/access` untuk project lokal yang pernah datang dari atau terkirim ke server. Juga dipanggil saat push mendapat `not_a_member` atau `project_deleted`.
- Project `not_member` atau `deleted` → kolom `accessLost` (`not_member` / `deleted`) dan dialog sekali per kejadian:
  - Ada data yang belum terkirim (record, draft, sesi tracking): **Export unsent data** memakai `LocalBackupService` yang sudah ada (ZIP: data + foto, hanya project ini), lalu dibagikan lewat share sheet.
  - Pilihan sesudahnya: **Remove from this phone** (konfirmasi: "This removes the project, its points and photos from this phone. It cannot be undone.") atau **Keep view-only**.
  - Tanpa data yang belum terkirim: langsung dua pilihan itu.
- **View-only**: banner "You no longer have access to this project" (atau "This project was deleted on the server"). Tidak bisa menambah atau mengedit titik, tracking, atau sync. Peta, daftar, detail, dan ekspor tetap jalan.
- Akses kembali (`member` lagi) → `accessLost` dihapus otomatis, banner hilang.
- Tracking yang sedang berjalan di project itu tidak dihentikan paksa. Sesinya tetap tersimpan di HP dan ikut ekspor.

## Kompatibilitas
- App lama tidak memanggil endpoint baru dan tidak mengirim header → push tetap diterima seperti sekarang.
- App baru ke server lama: endpoint `projects/access` 404 → fitur diam (tidak ada project yang ditandai).

## Kriteria selesai
- [ ] Endpoint mengembalikan keempat status dengan benar.
- [ ] Dengan header: 403 dan 410 pada push; tanpa header: test kontrak app lama hijau.
- [ ] HP: ekspor hanya data project itu, hapus dengan konfirmasi, view-only memblokir isi atau edit, akses kembali membuka blokir.
- [ ] Server lama atau offline tidak pernah menandai project.

## Test
- gis-backend: `tests_access.py` (aturan anggota), `tests_access_db.py` (endpoint, push dengan dan tanpa header).
- terestria: penandaan dari respons, dialog dan ekspor (backup di-mock), blokir view-only di layar koleksi, edit, dan tracking, server lama 404.

## Keputusan (user 2026-12-14)
1. Anggota grup project (`ProjectGroup.access_by`, grup aktif) **termasuk anggota**: boleh mengirim data. Definisi anggota = pembuat, collector, anggota grup yang memuat project, atau superuser.
2. Project nonaktif belum ikut view-only di modul ini.
