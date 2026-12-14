# Peta Modul: Sync HP ↔ server, lanjutan dari LociMap

Status: **peta disetujui user 2026-12-14**. Spec tiap modul ada di `tasks/spec-sync-<id>.md`; **semua disetujui user 2026-12-14**, termasuk perbaikan temuan hak hapus.
Persetujuan Sandi & Popo untuk perubahan tabel `geoform_geodata` dan `geoform_projects`: **sudah ada** (disampaikan user 2026-12-14).

Sumber ide: aplikasi mobile LociMap (`D:\Developments\locimap\mobile`, hanya dibaca), terutama M9.4–M9.8 dan `docs/ideas/form-change-qc-and-history.md`. Sync tim (M9.1–M9.3) **tidak** termasuk.

## Modul

| Id | Isi | Bergantung pada | Repo |
|---|---|---|---|
| `auto-sync-default` | (8) Auto-sync dinyalakan sekali untuk semua user | — | terestria |
| `sync-compat` | Tanda versi sync dari app baru, plus test kontrak "app lama" | — | gis-backend, terestria |
| `form-version` | (2) Versi form di project; record mencatat versi form saat diisi; status `outdated_form` | sync-compat | gis-backend, terestria, gis-dashboard |
| `needs-fixing` | (1) Status `rejected` + tombol Reject; daftar, banner, dan notifikasi di HP | form-version | gis-backend, gis-dashboard, terestria |
| `server-deleted` | (3) Record yang dihapus di server sampai ke HP; buang atau kirim ulang | sync-compat | gis-backend, terestria |
| `access-lost` | (5) Akses project dicabut atau project dihapus: ekspor data yang belum terkirim, lalu lihat saja atau hapus dari HP | sync-compat | gis-backend, terestria |
| `record-history` | (6) Riwayat record di server, tampil di HP | needs-fixing, server-deleted | gis-backend, terestria |
| `notify-refresh` | (7) Notifikasi tentang suatu record memicu unduh record itu | needs-fixing, server-deleted | gis-backend, terestria |

Urutan kerja: `auto-sync-default`, `sync-compat` → `form-version` → `needs-fixing`, `server-deleted`, `access-lost` → `record-history`, `notify-refresh`.

## Aturan bersama: app lama tidak terganggu

"App lama" = Terestria yang sudah terpasang di HP user (≤ 4.6.3), yang tidak mengirim header baru.

1. **Server dirilis lebih dulu** dari app. Server baru harus tetap benar untuk app lama, dan app baru harus tetap jalan bila server belum diperbarui (fitur baru diam saja).
2. **Tanda app baru:** setiap request ke `/mobile/` dari app baru membawa header `X-Terestria-Sync: 2`. Server membacanya lewat satu helper (`mobile/sync_level.py`, `sync_level(request) -> int`; tanpa header = 1).
3. **Tanpa header, perilaku server sama seperti sekarang:** status HTTP, `error_code`, isi daftar (record terhapus tidak pernah ikut), dan aturan terima/tolak push. Yang boleh berubah untuk app lama hanya **key baru** di JSON (parser app lama mengabaikan key yang tidak dikenal; dibuktikan dengan test parser terestria 4.6.3).
4. **Perilaku baru hanya dengan header:** tombstone record terhapus, `409 deleted_on_server`, `403 not_a_member`, `410 project_deleted`, dan sejenisnya.
5. **Skema database hanya bertambah:** kolom baru nullable atau bernilai default, dan tabel baru. Tidak ada kolom yang dihapus, diganti nama, atau diubah tipenya. Setiap migrasi punya langkah mundur.
6. **Nilai status baru** (`rejected`, `outdated_form`) ditambahkan ke `VerificationStatus`. Semua tempat yang membaca status (dashboard, ekspor, filter `status=`, tile) dicek dan diperbarui di modul yang menambahkannya.
7. **Test kontrak app lama** (`mobile/tests_old_app_contract.py`, dibuat di `sync-compat`) dijalankan di setiap modul server dan tidak boleh berubah hasilnya.

## Tech stack
- **terestria:** Flutter (Dart), sqflite, Firebase Messaging. UI berbahasa Inggris; komentar dan nama test berbahasa Indonesia.
- **gis-backend:** Django + DRF, PostgreSQL/PostGIS (production), token auth. Komentar berbahasa Indonesia.
- **gis-dashboard:** Next.js/React (TypeScript), komponen `components/mobilesurveyproject/`.
- Tanpa dependency baru di ketiga repo (tanya dulu bila ternyata perlu).

## Perintah
```
# terestria (D:\Developments\terestria)
flutter test
flutter analyze lib test
flutter build apk --debug --target-platform android-arm64

# gis-backend (D:\Developments\gis-backend): conda env django-env, GDAL di PATH, tanpa DB test lokal
PY=/c/Users/User/.conda/envs/django-env/python.exe
export PATH="/c/Users/User/.conda/envs/django-env/Library/bin:$PATH"
"$PY" manage.py check
"$PY" manage.py makemigrations mobile --check --dry-run
"$PY" -m unittest mobile.tests_<modul>          # test murni, ORM di-mock
# tests_*_db.py hanya jalan di CI/server (PC ini tidak boleh membuat DB test)

# gis-dashboard (D:\Developments\gis-dashboard)
npm run lint
npx tsc --noEmit
npm run build
```
Test gis-backend yang butuh database (`tests_*_db.py`) tidak bisa dijalankan di PC ini; logikanya dipisah ke fungsi murni yang bisa dites tanpa DB, seperti pola `tests_push_rules.py` dan `tests_push_db.py`.

## Struktur
- terestria: `lib/services/` (sync, db), `lib/models/`, `lib/screens/`, `lib/widgets/`; test di `test/` dengan path yang sama; kontrak API di `docs/sync-*-contract.md`; rencana `tasks/plan-sync.md`, daftar tugas `tasks/todo-sync.md`.
- gis-backend: `mobile/views.py`, `mobile/serializers.py`, `mobile/models.py`, `mobile/migrations/`, logika murni di modul kecil (`mobile/validation.py`, `mobile/rules.py`, file baru per modul bila perlu); test `mobile/tests_<modul>.py` dan `mobile/tests_<modul>_db.py`.
- gis-dashboard: `components/mobilesurveyproject/`.

## Gaya kode
Ikuti pola yang sudah ada di tiap repo. Contoh (gis-backend, perilaku baru hanya untuk app baru):
```python
if is_update and geodata.is_deleted:
    if sync_level(request) >= 2:
        return Response(deleted_on_server_error(geodata), status=status.HTTP_409_CONFLICT)
    # App lama: perilaku lama, push diterima tetapi record tetap terhapus.
```

## Strategi test
- Setiap perilaku baru: test yang gagal dulu, baru kode (TDD).
- gis-backend: test murni (tanpa DB) untuk aturan; test `_db` untuk alur penuh (dijalankan di CI/server); `tests_old_app_contract.py` untuk aturan bersama no. 3.
- terestria: unit test service dan parser, widget test untuk layar baru; test "server lama" (tanpa key baru, tanpa header balasan) untuk setiap fitur.
- Sebelum rilis: uji di satu HP dengan server staging/fake, termasuk app 4.6.3 berdampingan.

## Batasan
- **Selalu:** server dulu baru app; satu commit per tugas dengan file yang di-stage satu per satu; teks UI bahasa Inggris; test kontrak app lama hijau.
- **Tanya dulu:** dependency baru; perubahan yang mengubah data production yang sudah ada (backfill, mengubah status record lama); deploy server; rilis app atau naik versi; push ke remote.
- **Jangan:** commit `gisbackend/settings.py` atau `*.pyc`; menulis ke master Snowflake; mengubah field Photo; menghapus data user di server (hanya soft delete yang sudah ada); menyentuh `lib/config/api_config.dart` atau `pubspec.lock` lokal Terestria; `git stash`.

## Keputusan
Lihat bagian "Keputusan" di tiap `tasks/spec-sync-<id>.md`.
