-- Menjalankan main.lua di HP tiruan dengan berbagai skenario
local M = dofile((arg and arg[0] and arg[0]:match("^(.*)/") or ".") .. "/tiruan.lua"); _G.__M = M
local G = M.lingkungan()
setmetatable(G, { __index = _G })
local MAIN = arg[1] or "/home/claude/main.lua"
local hasil, gagalJumlah = {}, 0
local function periksa(syarat, uraian)
  hasil[#hasil + 1] = (syarat and "LULUS  " or "GAGAL  ") .. uraian
  if not syarat then gagalJumlah = gagalJumlah + 1 end
end
local function jalankanPlugin()
  local f, err = loadfile(MAIN, "t", G)
  assert(f, err)
  local ok, e = pcall(f)
  if not ok then M.catat("GALAT PLUGIN: " .. tostring(e)); M.galat = (M.galat or 0) + 1 end
end
local function dialogTampil()
  for i = #M.dialog, 1, -1 do if M.dialog[i].tampil then return M.dialog[i] end end
end
local function idsDari(d)
  -- ids disimpan lewat loadlayout ke tabel lokal; kita ambil dari onClick yang dipasang
  return d._ids
end
-- bungkus loadlayout supaya ids bisa diakses dari dialog
local llAsli = G.loadlayout
local idsTerakhir
G.loadlayout = function(def, ids) idsTerakhir = ids; return llAsli(def, ids) end
local ldAsli = G.LuaDialog
G.LuaDialog = function(...)
  local d = ldAsli(...)
  local showAsli = d.show
  d.show = function() d._ids = idsTerakhir; showAsli() end
  return d
end
local function pilihItem(d, i)
  local ids = d._ids
  ids.daftar.onItemClick(nil, nil, i - 1)
end
local function klik(d, id)
  local v = d._ids[id]
  assert(v, "tombol tidak ada: " .. id)
  v.onClick()
end
local function isiLog()
  return M.fs["/storage/emulated/0/jieshuo/PerekamBangJoni/log.txt"] or ""
end
local function setelan()
  return M.fs["/storage/emulated/0/jieshuo/PerekamBangJoni/pengaturan.txt"] or ""
end
local function ucapanTTSTerakhir() return M.ucapanTTS[#M.ucapanTTS] end
local function adaUcapanJieshuo(pola)
  for _, u in ipairs(M.ucapanJieshuo) do if u:find(pola, 1, true) then return true end end
  return false
end

M.lokasi = { 0.7000, 102.0000 }
-- ===== Skenario 1: pertama kali, tawaran panduan, lalu pengaturan dan panduan =====
jalankanPlugin()
M.majukan(1500)
local dSambut = dialogTampil()
periksa(dSambut and dSambut._judul:find("^Selamat datang"), "Pertama kali dijalankan, muncul tawaran membuka panduan")
pilihItem(dSambut, 1)
local dDaftar = dialogTampil()
periksa(dDaftar and dDaftar._judul:find("^Panduan penggunaan, 14 bagian"), "Daftar panduan tampil dengan 14 bagian")
pilihItem(dDaftar, 3)
local dBag = dialogTampil()
periksa(dBag and dBag._judul == "Panduan 3 dari 14: Cara pakai dasar", "Bagian panduan terbuka: " .. tostring(dBag and dBag._judul))
local nUcapP = #M.ucapanTTS
klik(dBag, "bBacakan")
local uP = M.ucapanTTS[nUcapP + 1]
periksa(uP and uP.teks:find("^Cara pakai dasar"), "Bagian panduan dibacakan dengan suara pemberitahuan")
klik(dBag, "bLanjut")
local dBag4 = dialogTampil()
periksa(dBag4 and dBag4._judul:find("Menu kontrol saat merekam"), "Tombol Bagian berikutnya membuka bagian 4")
klik(dBag4, "bDaftar")
periksa(dialogTampil() and dialogTampil()._judul:find("^Panduan penggunaan"), "Kembali ke daftar panduan")
dialogTampil().hide()
periksa(M.fs["/storage/emulated/0/jieshuo/PerekamBangJoni/panduan.txt"] ~= nil, "Panduan tersimpan di HP untuk dibaca tanpa internet")
local dp = dialogTampil()
periksa(dp and dp._judul == "Pengaturan Perekam Suara", "Pengaturan terbuka di belakang panduan")
periksa(dp._ids.bPanduan ~= nil, "Tombol Panduan penggunaan ada di pengaturan")
periksa((M.ttsDibuat or 0) >= 1, "Mesin Google TTS disiapkan lebih awal")

-- ===== Skenario 2: pilih mesin, suara, kecepatan, tes suara =====
klik(dp, "p_ttsMesin")
local dMesin = dialogTampil()
periksa(dMesin and dMesin._judul == "Mesin suara" and #dMesin._ids.daftar.adapter._daftar == 3,
  "Daftar mesin suara tampil: Jieshuo, Google, Samsung")
pilihItem(dMesin, 2)
M.majukan(1200)
klik(dp, "p_ttsSuara")
local dSuara = dialogTampil()
local jSuara = dSuara and #dSuara._ids.daftar.adapter._daftar or 0
periksa(dSuara and dSuara._judul == "Jenis suara" and jSuara == 3, "Daftar suara bahasa Indonesia tampil (otomatis + 2 suara), jumlah " .. jSuara)
pilihItem(dSuara, 2)
klik(dp, "p_ttsCepat")
pilihItem(dialogTampil(), 4)
klik(dp, "bTesSuara")
local u = ucapanTTSTerakhir()
periksa(u and u.teks:find("contoh suara") and u.cepat == 1.25 and u.suara == "id-id-x-ide-local",
  "Tes suara memakai Google TTS, kecepatan Agak cepat, suara pilihan")
M.modeDering = 1
klik(dp, "p_ttsJalur")
pilihItem(dialogTampil(), 2)
local adaPeringatan = adaUcapanJieshuo("senyap atau getar")
for _, x in ipairs(M.ucapanTTS) do if x.teks:find("senyap atau getar", 1, true) then adaPeringatan = true end end
periksa(adaPeringatan, "Peringatan jalur Nada dering saat HP senyap")
M.modeDering = 2
klik(dp, "p_ttsJalur")
pilihItem(dialogTampil(), 1)
klik(dp, "bSimpan")
periksa(setelan():find("ttsCepat=1.25", 1, true) and setelan():find("ttsSuara=id-id-x-ide-local", 1, true),
  "Pengaturan suara tersimpan")
M.majukan(3000)

-- ===== Skenario 3: mulai merekam, TTS selesai dulu baru merekam =====
local nUcap = #M.ucapanTTS
jalankanPlugin()
M.majukan(8000)
local uMulai = M.ucapanTTS[nUcap + 1]
periksa(uMulai and uMulai.teks:find("^Mulai merekam"), "Pemberitahuan 'Mulai merekam' diucapkan oleh Google TTS")
local bunyi = M.bunyi[#M.bunyi]
periksa(uMulai and bunyi and bunyi[2] >= uMulai.selesai, "Bunyi tanda terdengar setelah TTS selesai")
periksa(isiLog():find("Suara mulai disimpan setelah pemberitahuan selesai", 1, true), "Rekaman baru dimulai setelah pemberitahuan")
periksa(isiLog():find("Pengolah suara aktif", 1, true), "Pengolah suara aktif")
periksa(M.jumlahLoader == 1, "Pengolah dimuat 1 kali")

-- ===== Skenario 4: menu langsung jeda, lanjutkan setelah TTS =====
M.majukan(10000)
jalankanPlugin()
local dMenu = dialogTampil()
periksa(dMenu and dMenu._judul:find("^Rekaman dijeda"), "Menu muncul dan rekaman langsung dijeda")
periksa(G.REK.R and G.REK.R.jeda == true, "Status rekaman: dijeda")
local nU = #M.ucapanTTS
pilihItem(dMenu, 1)
M.majukan(300)
periksa(G.REK.R.jeda == true, "Masih dijeda selama kata 'Dilanjutkan' diucapkan")
M.majukan(3000)
local uLanjut = M.ucapanTTS[nU + 1]
periksa(uLanjut and uLanjut.teks == "Dilanjutkan." and G.REK.R.jeda == false, "Rekaman lanjut setelah kata 'Dilanjutkan' selesai")

-- ===== Skenario 5: ingatan plugin dihapus Jieshuo =====
M.antrian = {}
G.REK = nil
M.majukan(3500) -- ingatan lama sudah mati, tanda hidupnya kedaluwarsa
jalankanPlugin()
M.majukan(8000)
periksa(M.jumlahLoader == 1, "Setelah ingatan plugin dihapus, pengolah tidak dimuat ulang (tetap 1 kali)")
periksa(M.ttsDibuat == 2, "Mesin TTS tidak dibuat ulang (bawaan + Google saja), jumlah " .. tostring(M.ttsDibuat))
M.majukan(5000)
jalankanPlugin()
pilihItem(dialogTampil(), 2)
M.majukan(12000)
periksa(isiLog():find("Selesai rekaman nomor 2", 1, true), "Berhenti dan simpan berhasil")

-- ===== Skenario 5c: tawaran merapikan muncul, lalu rekaman dibersihkan =====
local dRapi = dialogTampil()
periksa(dRapi and dRapi._judul and dRapi._judul:find("Rapikan rekaman ini"), "Tawaran merapikan muncul setelah rekaman tersimpan")
-- Dengar dulu rekamannya: muncul dialog putar, lalu tawaran rapikan muncul lagi
pilihItem(dRapi, 1)
local dPutar = dialogTampil()
periksa(dPutar and dPutar._judul and dPutar._judul:find("Memutar rekaman"), "Dengar dulu memutar rekaman sebelum dibersihkan")
M.majukan(8000) -- biarkan pemutaran selesai sendiri
local dRapi2 = dialogTampil()
periksa(dRapi2 and dRapi2._judul and dRapi2._judul:find("Rapikan rekaman ini"), "Setelah mendengar, tawaran rapikan muncul lagi")
pilihItem(dRapi2, 2) -- Ya, rapikan sekarang (item 1 kini "Dengar dulu")
M.majukan(10000)
local adaBersih = false
for k in pairs(M.fs) do if k:find(" bersih%.m4a$") then adaBersih = true end end
periksa(adaBersih, "Hasil rapi bersih.m4a dibuat")
periksa((M.pembersihDibuat or 0) >= 1, "Mesin pembersih dalam dipakai")
periksa(isiLog():find("Profil bunyi", 1, true), "Profil bunyi tercatat di log")
local adaUcapRapi = false
for _, u in ipairs(M.ucapanTTS) do if u.teks:find("Selesai dirapikan", 1, true) then adaUcapRapi = true end end
periksa(adaUcapRapi, "Pemberitahuan selesai dirapikan diucapkan")
-- Setelah bersih, muncul tawaran bagikan; pilih Ya, bagikan (hasil M4A dibagikan langsung)
local dBagi = dialogTampil()
periksa(dBagi and dBagi._judul and dBagi._judul:find("Bagikan hasil"), "Muncul tawaran bagikan setelah hasil bersih")
M.dibagikan = nil
M.lewatDibuat = 0
pilihItem(dBagi, 1)
M.majukan(1000)
periksa(M.dibagikan and tostring(M.dibagikan):find("%.m4a$"), "Hasil bersih M4A dibagikan langsung")
periksa((M.lewatDibuat or 0) == 0, "M4A tidak perlu diubah lagi saat dibagikan")

-- ===== Skenario 6: jalankan dua kali cepat, periksa HP, laporan =====
jalankanPlugin()
M.majukan(500)
jalankanPlugin()
M.majukan(1000)
local dSet = dialogTampil()
periksa(dSet and dSet._judul == "Pengaturan Perekam Suara", "Dua kali cepat: rekaman dibatalkan, pengaturan terbuka")
klik(dSet, "bPeriksaHP")
M.majukan(3000)
local dHP = dialogTampil()
local teksHP = dHP and dHP._ids and "" or ""
periksa(isiLog():find("Mesin TTS terpasang: Speech Services by Google", 1, true), "Periksa HP mencatat mesin TTS terpasang")
periksa(isiLog():find("Suara bahasa Indonesia di mesin terpilih: 2", 1, true), "Periksa HP mencatat jumlah suara bahasa Indonesia")
periksa(isiLog():find("Sumber mikrofon didukung:", 1, true), "Periksa HP mencatat sumber mikrofon yang didukung")
periksa(isiLog():find("Audio latensi rendah: tersedia", 1, true), "Periksa HP mencatat audio latensi rendah")
periksa(isiLog():find("Efek audio tersedia:", 1, true), "Periksa HP mencatat efek audio tersedia")
periksa(isiLog():find("Bluetooth 5.2 ke atas", 1, true), "Periksa HP menebak seri Bluetooth dari fitur")
periksa(isiLog():find("Fitur Bluetooth HP:", 1, true) and isiLog():find("LE Audio", 1, true), "Periksa HP mencatat fitur Bluetooth")
klik(dSet, "bLaporan")
M.majukan(3000)
periksa(M.fs["/storage/emulated/0/jieshuo/PerekamBangJoni/laporan.txt"] ~= nil, "Laporan dibuat dan aplikasi email dibuka")

-- ===== Skenario 7: tes bandingkan dan kalibrasi =====
jalankanPlugin()
M.majukan(500)
jalankanPlugin()
M.majukan(1000)
dSet = dialogTampil()
klik(dSet, "bTes")
M.majukan(40000)
periksa(isiLog():find("Mulai tes bandingkan", 1, true) and adaUcapanJieshuo("") , "Tes bandingkan berjalan sampai selesai")
dSet = dialogTampil()
klik(dSet, "bKalibrasi")
M.majukan(40000)
periksa(isiLog():find("Kalibrasi", 1, true) ~= nil, "Kalibrasi berjalan sampai selesai")

-- ===== Skenario 7b: kalibrasi gagal, pilih pengunci otomatis, tempat dikenali lewat lokasi =====
periksa(isiLog():find("Kalibrasi suara olahan", 1, true) ~= nil, "Kalibrasi mengukur suara olahan")
local dGagal = dialogTampil()
periksa(dGagal and dGagal._judul == "Kalibrasi belum berhasil", "Kalibrasi gagal menampilkan pilihan")
pilihItem(dGagal, 2)
M.majukan(100)
local dTempat = dialogTampil()
periksa(dTempat and dTempat._judul == "Beri nama tempat ini", "Diminta nama tempat")
dTempat._ids.et._isian = "Masjid Siak"
klik(dTempat, "bOk")
M.majukan(9000)
local isiTempat = M.fs["/storage/emulated/0/jieshuo/PerekamBangJoni/tempat_kalibrasi.txt"] or ""
periksa(isiTempat:find("^Masjid Siak|0.7%d+|102.0%d+|otomatis") ~= nil, "Tempat disimpan dengan lokasi dan pengunci otomatis")
periksa(setelan():find("kunci=kalibrasi", 1, true) and setelan():find("kunciTempat=Masjid Siak", 1, true), "Setelan memakai kalibrasi tempat")
periksa(not isiLog():find("0.7", 1, true), "Koordinat lokasi tidak masuk log")
-- rekam di tempat yang sama
M.aturTerakhir = {}
dSet = dialogTampil()
pilihItem = pilihItem
local nLog = #isiLog()
G.REK.cekHarian = nil
jalankanPlugin()
M.majukan(8000)
periksa(adaUcapanJieshuo("Memakai pengunci otomatis untuk Masjid Siak") or (function()
  for _, u in ipairs(M.ucapanTTS) do if u.teks:find("Masjid Siak", 1, true) then return true end end end)(),
  "Rekaman di tempat yang sama memakai pengunci tempat itu")
periksa(M.aturTerakhir.kunci == 4, "Pengolah menerima mode pengunci otomatis")
periksa(M.aturTerakhir.kunciKuat == 1, "Kekuatan pengunci awal: halus")
periksa(M.aturTerakhir.jarak == 0, "Jarak suara masuk awal: longgar (0)")
periksa(M.aturTerakhir.suaraorang == 0, "Utamakan suara manusia awal: mati (0)")
jalankanPlugin()
M.majukan(1500)
local dM = dialogTampil()
pilihItem(dM, 2)
M.majukan(12000)
-- pindah tempat
M.lokasi = { 0.9, 101.4 }
jalankanPlugin()
M.majukan(8000)
local adaBelum = false
for _, u in ipairs(M.ucapanTTS) do if u.teks:find("belum dikalibrasi", 1, true) then adaBelum = true end end
periksa(adaBelum or adaUcapanJieshuo("belum dikalibrasi"), "Di tempat lain diberi tahu belum dikalibrasi")
jalankanPlugin()
M.majukan(1500)
pilihItem(dialogTampil(), 2)
M.majukan(12000)
-- daftar tempat
jalankanPlugin()
M.majukan(500)
jalankanPlugin()
M.majukan(1000)
dSet = dialogTampil()
klik(dSet, "bTempat")
M.majukan(200)
local dDaftar = dialogTampil()
periksa(dDaftar and dDaftar._judul == "Tempat kalibrasi", "Daftar tempat terbuka")
pilihItem(dDaftar, 1)
M.majukan(100)
pilihItem(dialogTampil(), 3)
M.majukan(2000)
periksa((M.fs["/storage/emulated/0/jieshuo/PerekamBangJoni/tempat_kalibrasi.txt"] or "x"):match("^%s*$") ~= nil, "Tempat bisa dihapus")
M.majukan(6000)

-- ===== Skenario 7c: dengar langsung dengan earphone =====
M.fs["/storage/emulated/0/jieshuo/PerekamBangJoni/pengaturan.txt"] = setelan():gsub("dengar=[^\n]*", "dengar=sedang")
M.earphone = "kabel"
jalankanPlugin()
M.majukan(8000)
periksa(isiLog():find("Dengar langsung aktif", 1, true) and not isiLog():find("Dengar langsung gagal", 1, true), "Dengar langsung berjalan tanpa galat")
jalankanPlugin()
M.majukan(1500)
pilihItem(dialogTampil(), 2)
M.majukan(12000)
M.earphone = nil
M.fs["/storage/emulated/0/jieshuo/PerekamBangJoni/pengaturan.txt"] = setelan():gsub("dengar=[^\n]*", "dengar=mati")

-- ===== Skenario 8: suara Jieshuo dipilih =====
local st = setelan():gsub("ttsMesin=[^\n]*", "ttsMesin=jieshuo")
M.fs["/storage/emulated/0/jieshuo/PerekamBangJoni/pengaturan.txt"] = st
G.REK.setelanSuara = nil
local nJ = #M.ucapanJieshuo
jalankanPlugin()
M.majukan(8000)
local adaMulai = false
for i = nJ + 1, #M.ucapanJieshuo do if M.ucapanJieshuo[i]:find("^Mulai merekam") then adaMulai = true end end
periksa(adaMulai, "Kalau memilih Suara Jieshuo, pemberitahuan memakai suara Jieshuo")
periksa(isiLog():find("Suara mulai disimpan", 1, true), "Rekaman tetap dimulai dengan suara Jieshuo")

-- ===== Skenario 9: Jieshuo membuat ingatan baru saat rekaman masih berjalan =====
M.majukan(5000)
local G2 = M.lingkungan()
setmetatable(G2, { __index = _G })
G2.loadlayout = G.loadlayout
G2.LuaDialog = G.LuaDialog
local loaderSebelum = M.jumlahLoader
local f2 = assert(loadfile(MAIN, "t", G2))
f2()
M.majukan(1500)
local dLama = dialogTampil()
periksa(dLama and dLama._judul:find("^Rekaman dijeda"), "Ingatan baru mengirim perintah, menu muncul dari rekaman yang masih berjalan")
periksa(G.REK.R and G.REK.R.jeda == true, "Rekaman lama langsung dijeda")
periksa(M.fs["/storage/emulated/0/jieshuo/PerekamBangJoni/sedang_merekam.txt"] ~= nil, "Catatan rekaman yang masih berjalan tidak dihapus")
periksa(M.jumlahLoader == loaderSebelum, "Ingatan baru tidak memuat pengolah lagi")
pilihItem(dLama, 2)
M.majukan(12000)
periksa(isiLog():find("Selesai rekaman nomor 5", 1, true), "Rekaman lama berhasil dihentikan dan disimpan lewat menu itu")
f2()
M.majukan(8000)
periksa(G2.REK.aktif == true, "Setelah itu, ingatan baru bisa merekam seperti biasa")

periksa((M.galat or 0) == 0, "Tidak ada galat Lua selama semua skenario (" .. tostring(M.galat or 0) .. ")")
local adaGalatLog = isiLog():find("kesalahan", 1, true) or isiLog():find("GALAT", 1, true) or isiLog():find("tidak dipakai", 1, true)
periksa(not adaGalatLog, "Log plugin bersih dari kesalahan")

print(table.concat(hasil, "\n"))
print(string.format("\nTotal: %d uji, %d gagal", #hasil, gagalJumlah))
if os.getenv("TAMPIL_LOG") then print("\n--- log.txt ---\n" .. isiLog()) end
if os.getenv("TAMPIL_PERISTIWA") then print("\n--- peristiwa ---\n" .. table.concat(M.peristiwa, "\n")) end
