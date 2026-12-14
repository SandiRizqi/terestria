# Spec: notify-refresh (fitur 7)

Bagian dari [spec-sync.md](spec-sync.md). Bergantung pada `needs-fixing` (notifikasi `record_rejected`) dan `server-deleted` (penanganan record terhapus).

## Tujuan
Notifikasi tentang sebuah titik langsung membuat data di HP mutakhir. Saat dibuka, ia menampilkan titik itu, tanpa menunggu sync berikutnya.

## Desain

### gis-backend
- Notifikasi tentang record memakai `data` yang seragam: `{"type": "<jenis>", "project_id": "<mobile_id>", "geodata_id": "<mobile_id>"}`. Jenis awal: `record_rejected` (dari `needs-fixing`).
- Semua nilai `data` berupa string (syarat FCM data message).
- Tidak ada endpoint baru: app mengambil record lewat `GET /mobile/geodata/{mobile_id}/` yang sudah ada. **Dengan header**, record terhapus dijawab `410` `{"error_code": "deleted_on_server"}`, bukan 404, supaya app bisa membedakannya dari id yang salah. Tanpa header: tetap seperti sekarang.

### terestria
- `lib/services/push_dispatcher.dart`: membaca `data` notifikasi (foreground, dibuka dari background, dan pesan awal saat app dibuka dari notifikasi). Untuk jenis yang dikenal dengan `geodata_id`:
  - unduh record itu dan terapkan dengan aturan pull yang sama (record dengan edit lokal tidak ditimpa; status penolakan masuk `rejectedWhileEditing`);
  - `410 deleted_on_server` → aturan tombstone `server-deleted`;
  - offline → ditunda ke auto-sync berikutnya (tidak ada error yang ditampilkan);
  - perbarui hitungan Needs fixing dan banner Home.
- Tap notifikasi (atau entri inbox dengan `geodata_id`) → buka detail record itu sesudah diunduh. Record tidak ada di HP dan tidak bisa diunduh → buka layar Needs fixing dengan pesan singkat.
- Jenis yang tidak dikenal → perilaku notifikasi sekarang (tidak ada unduhan).
- Di background tanpa app dibuka, tidak ada unduhan (handler background Flutter tidak menyentuh database). Unduhan terjadi saat app dibuka atau di foreground.

## Kompatibilitas
- App lama menampilkan notifikasi dan entri inbox seperti biasa; `data` diabaikan.
- App baru ke server lama: tidak ada notifikasi dengan `geodata_id` → fitur diam.

## Kriteria selesai
- [ ] Notifikasi `record_rejected` di foreground → record di HP mutakhir dan banner bertambah dalam beberapa detik (online).
- [ ] Tap notifikasi → detail record terbuka, juga saat app ditutup sebelumnya.
- [ ] Record terhapus, offline, edit lokal yang belum terkirim, dan jenis tidak dikenal ditangani sesuai aturan di atas.
- [ ] Entri inbox dengan `geodata_id` membuka record.

## Test
- gis-backend: `tests_notify_payload.py` (bentuk `data`, semua string), test `retrieve` 410 dengan dan tanpa header.
- terestria: `test/services/push_dispatcher_test.dart` (API dan database di-mock: online, offline, 410, edit lokal, jenis tidak dikenal), test navigasi tap.

## Keputusan (user 2026-12-14)
- Hanya `record_rejected` dulu; jenis lain nanti.
