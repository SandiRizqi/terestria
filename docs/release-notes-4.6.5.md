# Terestria 4.6.5 (65) — Release notes

## Play Store (maks. 500 karakter per bahasa)

### en-US
```
<en-US>
• Maps now follow your location from the start; drag the map to stop
• Add point uses your GPS position while following. Drag the map first to place a point by hand
• Clearer look: one style on every page, raised buttons and easier-to-read status labels
• Better dark mode, landscape, tablet and large text layouts
• Map layers are now simply called Layers
• Your phone GPS choice is kept while Phone RTK has no position
</en-US>
```

### id
```
<id>
• Peta langsung mengikuti lokasi Anda sejak dibuka; geser peta untuk berhenti
• Add point memakai posisi GPS saat peta mengikuti lokasi. Geser peta dulu untuk menaruh titik manual
• Tampilan lebih jelas: gaya seragam, tombol timbul, dan status lebih mudah dibaca
• Mode gelap, lanskap, tablet, dan huruf besar lebih rapi
• Layer di peta kini cukup bernama Layers
• Pilihan GPS HP tetap dipakai saat Phone RTK belum mendapat posisi
</id>
```

## Catatan internal (tim)

### Perubahan perilaku yang perlu disampaikan ke surveyor
- Mode ikuti lokasi aktif sejak peta koleksi data dan Navigation dibuka. Menggeser atau mencubit peta mematikannya; tombol lokasi (hijau = aktif) menyalakannya lagi.
- Peta notifikasi yang membawa titik atau area menampilkan area itu dulu, baru mengikuti saat tombol lokasi atau Start ditekan.
- Selama mode ikuti aktif, Add point menyimpan titik GPS beserta akurasinya. Dulu bawaannya titik manual berakurasi 0.
- Project point dengan batas akurasi menolak titik selama GPS belum memenuhi batas itu.
- Bila lokasi berada di luar basemap PDF, peta menampilkan PDF dan mode ikuti mati.

### Tampilan
- Satu header, font, dan warna status di semua halaman; teks status terbaca di mode terang dan gelap.
- Tombol utama timbul dan turun saat ditekan.
- Di layar pendek, Add Data pada detail project pindah ke bar atas.
- Font Inter disertakan di aplikasi, tidak lagi diunduh saat pertama dibuka.
- "GeoJSON Layers" menjadi "Layers"; halaman Layers menyebut KMZ.

### Perbaikan
- Pilihan GPS HP tidak berubah saat Phone RTK belum mendapat posisi.

### Sebelum / sesudah rilis
- Coba di HP: Add point saat mengikuti lokasi dan setelah peta digeser, peta notifikasi, dan layar lanskap.
- Setelah rilis, pantau angka crash-free users di Crashlytics untuk versi 4.6.5.
