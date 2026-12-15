# Terestria 4.6.4 (64) — Release notes

## Play Store (maks. 500 karakter per bahasa)

### en-US
```
<en-US>
• Points that need fixing now show the reviewer's note, and a notification opens the point directly
• See the change history of each point
• Points deleted on the server are removed, or you can keep your edits
• Projects you no longer have access to stay viewable and exportable
• Phone RTK: more honest accuracy and steadier tracking
• Fewer map errors when offline; manual points work before the map loads
• Error messages no longer show server details
</en-US>
```

### id
```
<id>
• Titik yang perlu diperbaiki menampilkan catatan reviewer, dan notifikasi langsung membuka titiknya
• Riwayat perubahan setiap titik
• Titik yang dihapus di server ikut terhapus, atau suntingan Anda bisa disimpan
• Project yang aksesnya dicabut tetap bisa dilihat dan diekspor
• Phone RTK: akurasi lebih jujur dan tracking lebih stabil
• Peta lebih stabil saat offline; titik manual bisa ditambah sebelum peta tampil
• Pesan error tidak lagi menampilkan detail server
</id>
```

## Catatan internal (tim)

### Fitur sync (dari LociMap)
- Status verifikasi, catatan reviewer, dan kode penolakan upload disimpan per titik; daftar titik yang perlu diperbaiki.
- Notifikasi titik ditolak: titik diunduh saat notifikasi datang dan dibuka saat diketuk (juga saat app dibuka dari notifikasi).
- Riwayat perubahan titik dari server di detail titik.
- Titik yang dihapus di server dihapus di HP, atau surveyor bisa menyimpan suntingannya.
- Project yang aksesnya dicabut: ditandai, upload dihentikan, tampil view-only dengan ekspor dan hapus.
- Versi form dicatat per titik dan dikirim saat push.
- Header `X-Terestria-Sync: 2`: app lama tetap dilayani seperti sebelumnya.
- Auto-sync dinyalakan sekali untuk instalasi yang dulu menyimpannya mati.

### Phone RTK
- Default merekam dengan akurasi yang jujur, tidak lagi meminta 2 m yang tak tercapai.
- Pakai GPS HP selama lebih akurat dari Phone RTK; drift kecil terdeteksi.
- Tracking tetap jalan dengan titik GPS HP saat RTK tidak dipakai.
- Satu sinyal L1 per satelit GPS/QZSS; akurasi Float/DGPS memasukkan error HP sendiri.

### Perbaikan crash (Crashlytics, 7 hari terakhir di 4.6.3)
- Tile OpenStreetMap gagal saat offline tidak lagi dilaporkan sebagai crash (IOClient.send, 1,6k kejadian / 27 user).
- Tile basemap PDF yang dibatalkan tidak dilaporkan; error gambar lain dilaporkan non-fatal (482 / 13).
- Tambah titik manual, "ikuti saya", dan download offline tidak error sebelum peta tampil (134 / 26).
- Tile cache rusak diunduh ulang atau diganti tile cadangan.

### Keamanan
- Pesan error di layar tidak lagi memuat alamat backend atau body respons server; detail hanya ke log diagnostik dan Crashlytics.

### Sebelum / sesudah rilis
- Backend produksi sudah menjalankan kode sync baru. Commit gis-backend `b2d9180` (perbaikan hitungan pratinjau download) belum terdeploy.
- Setelah rilis, pantau angka crash-free users di Crashlytics untuk versi 4.6.4.
