# Spec: auto-sync-default (fitur 8)

Bagian dari [spec-sync.md](spec-sync.md). Perintah, struktur, gaya, dan batasan mengikuti file itu.

## Tujuan
Data lapangan terkirim sendiri begitu HP online, tanpa user harus menyalakan Auto-sync.

Bawaan `autoSyncWhenOnline` sudah `true` sejak 16 Nov 2026 (`796b3b2`). Tetapi `AppSettings.fromJson` membaca `json['autoSyncWhenOnline'] == true`, sehingga user yang menyimpan setelan sebelum tanggal itu tetap `false`.

## Perilaku
- Sekali per instalasi (penanda prefs `auto_sync_default_on_v1`): bila setelan tersimpan `autoSyncWhenOnline == false`, ubah ke `true` dan simpan.
- Penanda dipasang pada pemuatan setelan pertama, apa pun hasilnya. Setelah itu pilihan user dihormati: bila dimatikan lagi, tidak dinyalakan ulang.
- Instalasi baru: bawaan sudah `true`; penanda tetap dipasang.
- Tidak ada dialog. Setelan Auto-sync tetap bisa dimatikan di Settings.
- Hanya di app; tidak menyentuh server.

## Kriteria selesai
- [ ] Setelan lama `false` tanpa penanda → `true`, penanda terpasang.
- [ ] Setelan `false` dengan penanda → tetap `false`.
- [ ] Instalasi baru → `true`, penanda terpasang.
- [ ] Auto-sync langsung aktif sesudah migrasi (tanpa restart app).

## Test
`test/services/settings_auto_sync_default_test.dart` (SharedPreferences mock), mengikuti pola `migrateRtkQuality` di `test/services/location_source_test.dart`.

## Keputusan (user 2026-12-14)
- User yang sengaja mematikan Auto-sync sebelum 16 Nov ikut dinyalakan sekali. Disetujui.
