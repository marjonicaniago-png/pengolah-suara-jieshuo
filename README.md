# Pengolah Suara Jieshuo

Pustaka Java (pengolah.dex) untuk plugin Perekam Suara Jieshuo buatan Bang Joni.

Kritik dan saran: marjoni.rizki@gmail.com

## Cara kerja

1. Kode Java ada di folder src.
2. Setiap ada perubahan, GitHub Actions mengubahnya menjadi pengolah.dex.
3. pengolah.dex diterbitkan di halaman Releases dengan tag terbaru.
4. Plugin Jieshuo mengunduhnya sendiri dari tautan tetap:

https://github.com/marjonicaniago-png/pengolah-suara-jieshuo/releases/download/terbaru/pengolah.dex

## Isi folder

- src: kode Java pengolah suara
- plugin: skrip main.lua untuk Jieshuo
- .github/workflows: perintah kerja GitHub Actions

## Versi 3.2

- plugin/main.lua: Perekam Suara Jieshuo versi 3.2
- plugin/versi_plugin.txt: nomor versi plugin, dipakai untuk pembaruan otomatis
- plugin/main_uji.lua: uji kecil, memastikan Jieshuo bisa memuat pustaka ini

Fitur pengolah suara: penghilang bising cerdas, penyaring dengung dan angin,
bass, treble, pengurang desis, keseimbangan kiri-kanan, penyamaan volume,
penguat digital, pembatas anti pecah, fade masuk dan keluar,
pengunci suara dekat dengan kalibrasi, mode dua mikrofon (disimpan mono),
dengar langsung lewat earphone kabel atau Bluetooth, dan pilihan mikrofon mentah.

Plugin mencatat semua kejadian ke log.txt dan bisa mengirim laporan ke email pembuat.
