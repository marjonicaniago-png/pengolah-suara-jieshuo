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

## Tahap sekarang

Uji kecil: plugin/main_uji.lua memastikan Jieshuo bisa memuat pustaka ini.
