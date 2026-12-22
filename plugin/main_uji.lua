-- =====================================================
-- Uji Pustaka Pengolah Suara, untuk Jieshuo
-- Buatan Bang Joni
-- Kritik dan saran: marjoni.rizki@gmail.com
--
-- Plugin ini hanya untuk uji coba: memastikan Jieshuo bisa
-- memuat pustaka pengolah.dex dari GitHub.
-- Hasil lengkap ditulis ke:
-- jieshuo/PerekamBangJoni/uji_pustaka.txt
-- =====================================================

require "import"
import "android.os.*"
import "java.io.*"
import "java.net.URL"
import "java.nio.*"
import "dalvik.system.DexClassLoader"

local URL_DEX = "https://github.com/marjonicaniago-png/pengolah-suara-jieshuo/releases/download/terbaru/pengolah.dex"
local FOLDER_DATA = "/storage/emulated/0/jieshuo/PerekamBangJoni"
local FILE_MANUAL = FOLDER_DATA .. "/pengolah.dex"
local FILE_LAPORAN = FOLDER_DATA .. "/uji_pustaka.txt"

local laporan = {}
local function catat(t) laporan[#laporan + 1] = tostring(t) end
local function bicara(t) pcall(function() service.asyncSpeak(t) end) end

local function simpanLaporan()
  pcall(function()
    File(FOLDER_DATA).mkdirs()
    local w = OutputStreamWriter(FileOutputStream(FILE_LAPORAN, false), "UTF-8")
    w.write(table.concat(laporan, "\n") .. "\n")
    w.close()
  end)
end

local function salinFile(dari, ke)
  local masuk = FileInputStream(dari)
  local keluar = FileOutputStream(ke)
  local buf = byte[8192]
  while true do
    local n = masuk.read(buf)
    if n <= 0 then break end
    keluar.write(buf, 0, n)
  end
  keluar.close()
  masuk.close()
end

local function unduh(url, tujuan)
  -- Izinkan internet sebentar di jalur utama Jieshuo
  local lama = nil
  local okIzin, errIzin = pcall(function()
    local Builder = luajava.bindClass("android.os.StrictMode$ThreadPolicy$Builder")
    lama = StrictMode.getThreadPolicy()
    StrictMode.setThreadPolicy(Builder().permitAll().build())
  end)
  if not okIzin then catat("Izin internet jalur utama gagal diatur: " .. tostring(errIzin)) end
  local ok, hasil = pcall(function()
    local conn = URL(url).openConnection()
    conn.setConnectTimeout(15000)
    conn.setReadTimeout(15000)
    conn.setInstanceFollowRedirects(true)
    local kode = conn.getResponseCode()
    if kode ~= 200 then
      conn.disconnect()
      error("kode HTTP " .. tostring(kode))
    end
    local masuk = conn.getInputStream()
    local keluar = FileOutputStream(tujuan)
    local buf = byte[8192]
    local total = 0
    while true do
      local n = masuk.read(buf)
      if n <= 0 then break end
      keluar.write(buf, 0, n)
      total = total + n
    end
    keluar.close()
    masuk.close()
    conn.disconnect()
    return total
  end)
  if lama then pcall(function() StrictMode.setThreadPolicy(lama) end) end
  if not ok then error(hasil) end
  return hasil
end

local function utama()
  catat("Uji Pustaka Pengolah Suara")
  catat("Waktu: " .. os.date("%d-%m-%Y %H:%M:%S"))
  catat("Android SDK: " .. tostring(Build.VERSION.SDK_INT))

  -- 1. Ambil pengolah.dex
  local folderDalam = File(service.getFilesDir(), "pengolah")
  folderDalam.mkdirs()
  local fileDex = File(folderDalam, "pengolah.dex")
  local unduhan = File(folderDalam, "unduhan.tmp")
  unduhan.delete()

  bicara("Mengunduh pustaka.")
  local ok, hasil = pcall(unduh, URL_DEX, unduhan.getAbsolutePath())
  if ok then
    catat("Unduh berhasil: " .. tostring(hasil) .. " byte")
    fileDex.delete()
    if not unduhan.renameTo(fileDex) then error("File unduhan gagal dipindahkan") end
  else
    catat("Unduh gagal: " .. tostring(hasil))
    local manual = File(FILE_MANUAL)
    if manual.exists() then
      fileDex.delete()
      salinFile(manual, fileDex)
      catat("Memakai salinan manual dari folder PerekamBangJoni")
    elseif fileDex.exists() then
      catat("Memakai pustaka yang sudah ada sebelumnya")
    else
      error("Pustaka tidak bisa diunduh. Periksa internet, atau taruh pengolah.dex di folder jieshuo, PerekamBangJoni")
    end
  end

  -- 2. Muat pustaka (Android 14 ke atas mewajibkan file hanya-baca)
  fileDex.setReadOnly()
  catat("Ukuran pustaka: " .. tostring(fileDex.length()) .. " byte")
  local loader = DexClassLoader(fileDex.getAbsolutePath(),
    service.getCodeCacheDir().getAbsolutePath(), nil, service.getClassLoader())
  local kelas = loader.loadClass("bangjoni.suara.Uji")
  local obj = kelas.newInstance()
  local pesan = tostring(obj.halo())
  catat(pesan)
  catat("Versi pustaka: " .. tostring(obj.versi()))

  -- 3. Uji kirim dan terima data suara
  local buf = byte[2048]
  local bb = ByteBuffer.wrap(buf).order(ByteOrder.LITTLE_ENDIAN)
  bb.putShort(10, 12345)
  local p = obj.puncak(buf, 2048)
  catat("Uji baca data: " .. tostring(p) .. ", seharusnya 12345")
  obj.kuatkan(buf, 2048, 2.0)
  local v = bb.getShort(10)
  catat("Uji ubah data: " .. tostring(v) .. ", seharusnya 24690")

  -- 4. Uji kecepatan
  local ms = obj.ukurKecepatan(60)
  catat("Waktu mengolah 60 detik suara: " .. tostring(ms) .. " milidetik")

  local lulus = (tonumber(p) == 12345 and tonumber(v) == 24690)
  catat(lulus and "HASIL: SEMUA UJI LULUS" or "HASIL: ADA UJI YANG GAGAL")
  simpanLaporan()

  if lulus then
    bicara(pesan .. ". Semua uji lulus. Mengolah 60 detik suara butuh " .. tostring(ms) .. " milidetik.")
  else
    bicara(pesan .. ", tapi uji data gagal. Lihat file uji pustaka di folder PerekamBangJoni.")
  end
end

local ok, err = pcall(utama)
if not ok then
  local s = tostring(err):gsub("^.-:%d+: ", "")
  catat("ERROR: " .. tostring(err))
  simpanLaporan()
  bicara("Uji gagal. " .. s:sub(1, 200))
end
return true
