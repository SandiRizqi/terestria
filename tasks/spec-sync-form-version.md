# Spec: form-version (fitur 2)

Bagian dari [spec-sync.md](spec-sync.md). Bergantung pada `sync-compat`.

## Masalah
Server memvalidasi record terhadap form project **saat record tiba** (`schema_snapshot` = form saat itu). Bila form diubah (mis. field wajib baru) sementara HP surveyor masih memakai form lama, record yang benar menurut form lamanya ditandai `invalid` dan masuk hitungan data salah.

## Tujuan
Record dinilai dengan form yang dipakai saat mengisinya. Bila tidak memenuhi form terbaru, ditandai **Old form** (`outdated_form`), bukan Invalid, dan masuk daftar "Needs fixing" sebagai "lengkapi untuk form baru".

## Desain

### gis-backend
- `Project.form_version` (int, default 1) di `geoform_projects`. Naik 1 setiap kali `form_fields` berubah isinya, lewat jalur apa pun (push project dari app, dashboard, admin). Perbandingan memakai JSON yang dinormalisasi (urutan key tidak dihitung).
- Tabel baru `geoform_project_form_versions`: `project`, `version`, `form_fields` (JSON), `created_by` (null), `created_at`; unik (`project`, `version`). Ditulis di transaksi yang sama dengan simpan project.
- Migrasi: kolom baru, tabel baru, lalu baris versi 1 untuk setiap project dari `form_fields` sekarang (data migration; mundurnya menghapus tabel dan kolom).
- `GeoData.form_version` (int, null) di `geoform_geodata`.
- JSON project menambah `formVersion`; JSON record menambah `formVersion`.
- Push record (create, update, `bulk_sync`):
  - `form_version` tidak dikirim (app lama) → **perilaku sekarang**: validasi dengan form terbaru, `form_version` record = versi terbaru.
  - Dikirim dan sama dengan versi terbaru → seperti sekarang, `form_version` tersimpan.
  - Dikirim dan lebih lama, versinya ada di tabel → validasi dengan form versi itu (`schema_snapshot` = form itu).
    - Gagal → `invalid` (seperti sekarang).
    - Lolos, tetapi gagal terhadap form terbaru → `outdated_form`, `validation_errors` = alasan terhadap form terbaru.
    - Lolos keduanya → `unverified`.
  - Dikirim tetapi versinya tidak dikenal (lebih baru dari server, atau tidak ada di tabel) → diperlakukan seperti tidak dikirim.
- `VerificationStatus.OUTDATED_FORM = 'outdated_form'` ("Old form"). Verify oleh creator tetap memakai `schema_snapshot` record (menerima record apa adanya).
- Filter `by-project?status=outdated_form` ikut berlaku (filter sudah memakai `VerificationStatus.values`).
- Pembaca status lain dicek: ekspor, vector tile (`tile_style`), statistik project, dan `backfill_geodata_verification`.

### gis-dashboard
- Label dan warna status `outdated_form` = "Old form" di tabel data, detail record, dan filter.

### terestria
- Kolom sqflite `projects.form_version` dan `geo_data.form_version` (nullable, migrasi DB naik satu versi).
- Project dari server menyimpan `formVersion`; project yang formnya diubah di HP memakai `formVersion` dari respons server setelah push.
- Record baru, draft, dan hasil tracking mencatat `formVersion` project saat mulai diisi. Mengedit record dengan form terbaru mengganti `formVersion`-nya ke versi terbaru.
- Push mengirim `form_version` bila ada (server lama mengabaikannya).
- Status `outdated_form` disimpan seperti status lain; tampilannya di modul `needs-fixing`.

## Kompatibilitas
- App lama tidak mengirim `form_version` → hasil validasinya sama persis seperti sekarang.
- App baru ke server lama: `form_version` diabaikan; `formVersion` tidak ada di respons → kolom tetap null, fitur diam.

## Kriteria selesai
- [ ] Ubah form → `form_version` naik dan versi tersimpan; ubah nama project saja → tidak naik.
- [ ] Record form lama yang memenuhi form lamanya tetapi tidak form baru → `outdated_form` dengan alasannya.
- [ ] Tanpa `form_version` → status sama seperti sebelum modul ini (test kontrak app lama).
- [ ] HP mencatat dan mengirim `form_version`; record yang diedit memakai versi terbaru.
- [ ] Dashboard menampilkan "Old form".

## Test
- gis-backend: `tests_form_version.py` (aturan pilih form dan status, murni), `tests_form_version_db.py` (migrasi, naik versi, push).
- terestria: model dan migrasi DB, payload push, alur edit record.

## Keputusan (user 2026-12-14)
1. Record lama **tidak** dinilai ulang saat form berubah; hanya record yang dikirim sesudahnya.
2. Perubahan aturan kombinasi unik **tidak** menaikkan versi; hanya `form_fields`.
