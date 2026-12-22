-- =====================================================
-- Perekam Suara Jieshuo versi 3.0
-- Buatan Bang Joni
-- Kritik dan saran: marjoni.rizki@gmail.com
--
-- Pengolah suara (pengolah.dex) diunduh otomatis dari:
-- github.com/marjonicaniago-png/pengolah-suara-jieshuo
--
-- Cara pakai:
-- 1. Jalankan plugin: langsung merekam dengan pengaturan tersimpan.
-- 2. Jalankan lagi saat merekam: muncul menu kontrol.
-- 3. Jalankan dua kali cepat (dalam 2 detik): rekaman yang baru
--    mulai dibatalkan, lalu pengaturan terbuka.
-- Rekaman disimpan di folder jieshuo/Rekaman
-- Pengaturan dan log di folder jieshuo/PerekamBangJoni
-- =====================================================

-- Jika fokus di kolom ketik, buka menu tool audio seperti sebelumnya
local okKolom, kolom = pcall(function() return node ~= nil and node.isEditable() end)
if okKolom and kolom then
  service.click({{"%Plugin/tool audio/menu"}})
  return true
end

require "import"
import "android.content.Context"
import "android.media.*"
import "android.media.audiofx.*"
import "android.os.*"
import "android.widget.*"
import "java.io.*"
import "java.nio.*"
import "java.util.*"
import "java.text.SimpleDateFormat"
import "java.net.URL"
import "dalvik.system.DexClassLoader"

local VERSI = "3.0"
local AKAR = "/storage/emulated/0/jieshuo"
local FOLDER_REKAMAN = AKAR .. "/Rekaman"
local FOLDER_DATA = AKAR .. "/PerekamBangJoni"
local FILE_SETELAN = FOLDER_DATA .. "/pengaturan.txt"
local FILE_STATUS = FOLDER_DATA .. "/sedang_merekam.txt"
local FILE_LOG = FOLDER_DATA .. "/log.txt"
local FILE_CADANGAN = FOLDER_DATA .. "/cadangan.aac"
local FILE_TES = FOLDER_DATA .. "/tes_sebelum.wav"
local FILE_TES_OLAH = FOLDER_DATA .. "/tes_sesudah.wav"
local FILE_MANUAL_DEX = FOLDER_DATA .. "/pengolah.dex"
local FILE_CEK = FOLDER_DATA .. "/pustaka_cek.txt"
local URL_RILIS = "https://github.com/marjonicaniago-png/pengolah-suara-jieshuo/releases/download/terbaru/"
local URL_DEX = URL_RILIS .. "pengolah.dex"
local URL_VERSI = URL_RILIS .. "versi.txt"
local SAMPLE_RATE = 48000
local CHUNK = 2048
local MB = 1048576
local CTX = this or service

-- Status disimpan global supaya tetap ada saat plugin dijalankan lagi
REK = REK or { aktif = false }

local berhentiSimpan, bukaPengaturan, mulaiRekam

-- =====================================================
-- ALAT BANTU
-- =====================================================
local function bicara(teks)
  pcall(function() service.asyncSpeak(teks) end)
end

local function getar()
  pcall(function()
    local v = service.getSystemService(Context.VIBRATOR_SERVICE)
    if v.hasVibrator() then v.vibrate(100) end
  end)
end

local function hapus(path)
  if path then pcall(function() File(path).delete() end) end
end

local function tulisTeks(path, isi, tambah)
  File(path).getParentFile().mkdirs()
  local w = OutputStreamWriter(FileOutputStream(path, tambah == true), "UTF-8")
  w.write(isi)
  w.close()
end

local function bacaTeks(path)
  local f = File(path)
  if not f.exists() then return nil end
  local br = BufferedReader(InputStreamReader(FileInputStream(f), "UTF-8"))
  local t = {}
  local baris = br.readLine()
  while baris do
    t[#t + 1] = tostring(baris)
    baris = br.readLine()
  end
  br.close()
  return table.concat(t, "\n")
end

local function bacaKunci(isi)
  local t = {}
  for baris in (isi or ""):gmatch("[^\n]+") do
    local k, v = baris:match("^([%w_]+)=(.*)$")
    if k then t[k] = v end
  end
  return t
end

local function waktuSekarang(pola)
  return tostring(SimpleDateFormat(pola, Locale.getDefault()).format(Date()))
end

local function catatLog(pesan)
  pcall(function()
    local f = File(FILE_LOG)
    if f.exists() and f.length() > 300000 then f.delete() end
    tulisTeks(FILE_LOG, waktuSekarang("dd-MM-yyyy HH:mm:ss") .. "  " .. tostring(pesan) .. "\n", true)
  end)
end

local function pesanSingkat(err)
  local s = tostring(err or "")
  s = s:gsub("^.-:%d+: ", "")
  s = s:match("^[^\n]*") or s
  if #s > 160 then s = s:sub(1, 160) end
  return s
end

local function gagal(judul, err)
  catatLog(judul .. ": " .. tostring(err))
  bicara(judul .. ". " .. pesanSingkat(err))
end

local function nanti(ms, fungsi)
  if not REK.handler then REK.handler = Handler(Looper.getMainLooper()) end
  REK.handler.postDelayed(Runnable{ run = function()
    local ok, err = pcall(fungsi)
    if not ok then gagal("Terjadi kesalahan", err) end
  end }, ms)
end

local function bulat(x)
  return math.tointeger(math.floor(x or 0)) or 0
end

local function formatDurasi(detik)
  detik = bulat(detik)
  local j = detik // 3600
  local m = (detik % 3600) // 60
  local d = detik % 60
  local t = {}
  if j > 0 then t[#t + 1] = j .. " jam" end
  if m > 0 then t[#t + 1] = m .. " menit" end
  if d > 0 or #t == 0 then t[#t + 1] = d .. " detik" end
  return table.concat(t, " ")
end

local function formatJam(detik)
  detik = bulat(detik)
  return string.format("%02d:%02d:%02d", detik // 3600, (detik % 3600) // 60, detik % 60)
end

local function formatUkuran(b)
  local s
  if b >= MB then
    s = string.format("%.1f", b / MB) .. " MB"
  else
    s = string.format("%.0f", b / 1024) .. " KB"
  end
  return (s:gsub("%.", ","))
end

local function salin(t)
  local h = {}
  for k, v in pairs(t) do h[k] = v end
  return h
end

-- =====================================================
-- PENGATURAN
-- =====================================================
local AWAL = {
  format = "m4a", kualitas = "tinggi", mik = "otomatis", saluran = "mono", batas = "0",
  ns = "1", agc = "1", aec = "0", peringatan = "1", telepon = "1",
  bagikan = "0", suara = "1", bacakan = "1", pengingat = "0", nama = "0",
  -- Pengolah suara (awal = gaya Kajian di masjid)
  olah = "1", gaya = "kajian", bising = "sedang", dengung = "ringan", bass = "-2",
  treble = "0", desis = "ringan", imbang = "0", ratakan = "1", penguat = "0", fade = "1",
}
local URUTAN = { "format", "kualitas", "mik", "saluran", "batas", "ns", "agc", "aec",
  "peringatan", "telepon", "bagikan", "suara", "bacakan", "pengingat", "nama",
  "olah", "gaya", "bising", "dengung", "bass", "treble", "desis", "imbang", "ratakan", "penguat", "fade" }

-- Gaya suara siap pakai
local GAYA = {
  kajian = { bising = "sedang", dengung = "ringan", bass = "-2", treble = "0", desis = "ringan", ratakan = "1", penguat = "0" },
  ruangan = { bising = "ringan", dengung = "ringan", bass = "0", treble = "0", desis = "ringan", ratakan = "1", penguat = "0" },
  wawancara = { bising = "ringan", dengung = "ringan", bass = "0", treble = "2", desis = "ringan", ratakan = "1", penguat = "0" },
  nasyid = { bising = "mati", dengung = "ringan", bass = "2", treble = "0", desis = "mati", ratakan = "0", penguat = "0" },
}
local KUNCI_GAYA = { bising = true, dengung = true, bass = true, treble = true, desis = true, ratakan = true, penguat = true }

local TINGKAT = { mati = 0, ringan = 1, sedang = 2, kuat = 3 }
local TINGKAT2 = { mati = 0, ringan = 1, kuat = 2 }

local PILIHAN = {
  { kunci = "format", judul = "Format", nilai = { "m4a", "opus", "wav" },
    label = { "M4A, paling umum", "Opus, kecil dan jernih", "WAV, tanpa kompres, paling jernih" } },
  { kunci = "kualitas", judul = "Kualitas", nilai = { "hemat", "normal", "tinggi" },
    label = { "Hemat", "Normal", "Tinggi" } },
  { kunci = "mik", judul = "Mikrofon", nilai = { "otomatis", "bawah", "atas" },
    label = { "Otomatis, pakai mikrofon kabel atau USB jika tersambung", "Mikrofon bawah", "Mikrofon atas" } },
  { kunci = "saluran", judul = "Saluran", nilai = { "mono", "stereo" },
    label = { "Mono", "Stereo" } },
  { kunci = "batas", judul = "Berhenti otomatis", nilai = { "0", "30", "60", "120", "180" },
    label = { "Mati", "30 menit", "1 jam", "2 jam", "3 jam" } },
  { kunci = "gaya", judul = "Gaya suara", nilai = { "kajian", "ruangan", "wawancara", "nasyid", "sendiri" },
    label = { "Kajian di masjid", "Ceramah di ruangan kecil", "Wawancara atau rekaman dekat",
      "Nasyid atau musik, sebaiknya stereo", "Atur sendiri" } },
  { kunci = "bising", judul = "Penghilang bising cerdas", nilai = { "mati", "ringan", "sedang", "kuat" },
    label = { "Mati", "Ringan", "Sedang", "Kuat" } },
  { kunci = "dengung", judul = "Penyaring dengung dan angin", nilai = { "mati", "ringan", "kuat" },
    label = { "Mati", "Ringan", "Kuat" } },
  { kunci = "bass", judul = "Bass", nilai = { "-6", "-4", "-2", "0", "2", "4", "6" },
    label = { "Minus 6, jauh lebih ringan", "Minus 4", "Minus 2, sedikit lebih ringan", "0, normal",
      "Plus 2, sedikit lebih tebal", "Plus 4", "Plus 6, jauh lebih tebal" } },
  { kunci = "treble", judul = "Treble", nilai = { "-6", "-4", "-2", "0", "2", "4", "6" },
    label = { "Minus 6, jauh lebih lembut", "Minus 4", "Minus 2, sedikit lebih lembut", "0, normal",
      "Plus 2, sedikit lebih tajam", "Plus 4", "Plus 6, jauh lebih tajam" } },
  { kunci = "desis", judul = "Pengurang desis huruf s", nilai = { "mati", "ringan", "kuat" },
    label = { "Mati", "Ringan", "Kuat" } },
  { kunci = "imbang", judul = "Keseimbangan kiri-kanan, khusus stereo", nilai = { "-6", "-3", "0", "3", "6" },
    label = { "Kiri lebih keras 6", "Kiri lebih keras 3", "Tengah", "Kanan lebih keras 3", "Kanan lebih keras 6" } },
  { kunci = "penguat", judul = "Penguat suara digital", nilai = { "0", "3", "6", "9", "12" },
    label = { "0, mati", "Plus 3", "Plus 6", "Plus 9", "Plus 12" } },
}
local PILIH = {}
for _, p in ipairs(PILIHAN) do PILIH[p.kunci] = p end

-- Susunan layar pengaturan
local TAMPILAN = {
  { "judul", "Bagian perekaman" },
  { "pilih", "format" }, { "pilih", "kualitas" }, { "pilih", "mik" }, { "pilih", "saluran" }, { "pilih", "batas" },
  { "centang", "ns", "Penghilang bising bawaan HP" },
  { "centang", "agc", "Penguat suara otomatis bawaan HP" },
  { "centang", "aec", "Peredam gema bawaan HP" },
  { "judul", "Bagian pengolah suara" },
  { "centang", "olah", "Aktifkan pengolah suara" },
  { "pilih", "gaya" }, { "pilih", "bising" }, { "pilih", "dengung" }, { "pilih", "bass" }, { "pilih", "treble" },
  { "pilih", "desis" }, { "pilih", "imbang" }, { "pilih", "penguat" },
  { "centang", "ratakan", "Penyamaan volume, supaya suara tidak pecah" },
  { "centang", "fade", "Fade masuk dan keluar" },
  { "tombol", "bPerbarui", "Perbarui pengolah suara sekarang" },
  { "judul", "Bagian kemudahan" },
  { "centang", "peringatan", "Peringatan suara terlalu pelan atau keras" },
  { "centang", "telepon", "Jeda otomatis saat ada telepon" },
  { "centang", "bagikan", "Bagikan setelah selesai" },
  { "centang", "suara", "Suara dan getar saat mulai dan berhenti" },
  { "centang", "bacakan", "Bacakan durasi dan ukuran file saat selesai" },
  { "centang", "pengingat", "Pengingat tiap 15 menit" },
  { "centang", "nama", "Beri nama saat selesai" },
}

local BITRATE = {
  m4a = { hemat = 64000, normal = 128000, tinggi = 192000 },
  opus = { hemat = 24000, normal = 48000, tinggi = 96000 },
}

local function labelDari(p, v)
  for i, x in ipairs(p.nilai) do
    if x == v then return p.label[i] end
  end
  return v
end

local function muatSetelan()
  local s = salin(AWAL)
  local isi = nil
  pcall(function() isi = bacaTeks(FILE_SETELAN) end)
  if not isi then return s, false end
  local t = bacaKunci(isi)
  for k, v in pairs(t) do
    if AWAL[k] ~= nil then s[k] = v end
  end
  return s, true
end

local function simpanSetelan(s)
  local t = {}
  for _, k in ipairs(URUTAN) do t[#t + 1] = k .. "=" .. tostring(s[k]) end
  tulisTeks(FILE_SETELAN, table.concat(t, "\n") .. "\n", false)
end

-- =====================================================
-- PUSTAKA PENGOLAH SUARA (pengolah.dex dari GitHub)
-- =====================================================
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

local function unduhKe(url, tujuan, batasMs)
  local lama = nil
  pcall(function()
    local Builder = luajava.bindClass("android.os.StrictMode$ThreadPolicy$Builder")
    lama = StrictMode.getThreadPolicy()
    StrictMode.setThreadPolicy(Builder().permitAll().build())
  end)
  local ok, hasil = pcall(function()
    local conn = URL(url).openConnection()
    conn.setConnectTimeout(batasMs)
    conn.setReadTimeout(batasMs)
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

local function folderPustaka()
  local d = File(service.getFilesDir(), "pengolah")
  d.mkdirs()
  return d
end

-- Mengembalikan: siap (true/false), diperbarui (true/false), nomor versi
local function perbaruiPustaka(paksa)
  local dir = folderPustaka()
  local fDex = File(dir, "pengolah.dex")
  local fVer = File(dir, "versi.txt")
  local adaLokal = fDex.exists() and fDex.length() > 0
  local lokal = tonumber(((bacaTeks(fVer.getAbsolutePath()) or ""):match("%d+")) or "") or 0
  local sekarang = System.currentTimeMillis()
  local terakhir = tonumber(((bacaTeks(FILE_CEK) or ""):match("%d+")) or "") or 0

  if adaLokal and not paksa and sekarang - terakhir < 86400000 then
    return true, false, lokal
  end

  local tmpVer = File(dir, "versi.tmp")
  tmpVer.delete()
  local ok, err = pcall(unduhKe, URL_VERSI, tmpVer.getAbsolutePath(), 6000)
  if ok then
    pcall(tulisTeks, FILE_CEK, tostring(sekarang), false)
    local jauh = tonumber(((bacaTeks(tmpVer.getAbsolutePath()) or ""):match("%d+")) or "") or 0
    tmpVer.delete()
    if adaLokal and jauh <= lokal then return true, false, lokal end
    local tmpDex = File(dir, "unduhan.tmp")
    tmpDex.delete()
    local ok2, err2 = pcall(unduhKe, URL_DEX, tmpDex.getAbsolutePath(), 15000)
    if ok2 and tmpDex.length() > 0 then
      fDex.delete()
      if tmpDex.renameTo(fDex) then
        pcall(tulisTeks, fVer.getAbsolutePath(), tostring(jauh), false)
        REK.pustaka = nil
        catatLog("Pengolah suara diperbarui ke nomor " .. jauh)
        return true, true, jauh
      end
    else
      catatLog("Unduh pengolah suara gagal: " .. tostring(err2))
    end
  else
    catatLog("Cek versi pengolah suara gagal: " .. tostring(err))
  end

  if fDex.exists() and fDex.length() > 0 then return true, false, lokal end

  -- Cadangan: salinan manual di folder PerekamBangJoni
  local m = File(FILE_MANUAL_DEX)
  if m.exists() then
    fDex.delete()
    salinFile(m, fDex)
    REK.pustaka = nil
    catatLog("Memakai pengolah suara dari salinan manual")
    return true, false, 0
  end
  return false, false, 0
end

-- Membuat pengolah suara untuk satu rekaman. Mengembalikan objek, atau nil dan alasannya.
local function buatPengolah(s, ch)
  local siap, baru = perbaruiPustaka(false)
  if not siap then return nil, "Pengolah suara belum terunduh, periksa internet" end
  if not REK.pustaka then
    local fDex = File(folderPustaka(), "pengolah.dex")
    fDex.setReadOnly()
    local loader = DexClassLoader(fDex.getAbsolutePath(),
      service.getCodeCacheDir().getAbsolutePath(), nil, service.getClassLoader())
    REK.pustaka = loader.loadClass("bangjoni.suara.Pengolah")
  end
  local p = REK.pustaka.newInstance()
  local function atur(k, v) p.atur(k, (tonumber(v) or 0) + 0.0) end
  atur("sr", SAMPLE_RATE)
  atur("ch", ch)
  atur("bising", TINGKAT[s.bising] or 0)
  atur("dengung", TINGKAT2[s.dengung] or 0)
  atur("bass", s.bass)
  atur("treble", s.treble)
  atur("desis", TINGKAT2[s.desis] or 0)
  atur("imbang", s.imbang)
  atur("ratakan", s.ratakan == "1" and 1 or 0)
  atur("penguat", s.penguat)
  atur("fade", s.fade == "1" and 1 or 0)
  p.siapkan()
  return p, baru and "Pengolah suara diperbarui" or nil
end

-- =====================================================
-- FORMAT FILE
-- =====================================================
local function int32(v)
  v = bulat(v)
  if v >= 2147483648 then v = v - 4294967296 end
  return v
end

local function headerWav(dataLen, sr, ch)
  local b = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
  b.put(String("RIFF").getBytes())
  b.putInt(int32(36 + dataLen))
  b.put(String("WAVEfmt ").getBytes())
  b.putInt(16)
  b.putShort(1)
  b.putShort(ch)
  b.putInt(sr)
  b.putInt(sr * ch * 2)
  b.putShort(ch * 2)
  b.putShort(16)
  b.put(String("data").getBytes())
  b.putInt(int32(dataLen))
  return b.array()
end

-- Header ADTS 7 byte, supaya file cadangan AAC tetap bisa diputar
-- walaupun HP mati mendadak
local function tulisAdts(R, panjang)
  local p = panjang + 7
  local freqIdx = 3 -- 48000 Hz
  local ch = R.ch
  local o = R.cadangan
  o.write(0xFF)
  o.write(0xF1)
  o.write((1 << 6) | (freqIdx << 2) | (ch >> 2))
  o.write(((ch & 3) << 6) | (p >> 11))
  o.write((p & 0x7FF) >> 3)
  o.write(((p & 7) << 5) | 0x1F)
  o.write(0xFC)
end

local function namaUnik(dasar, ext)
  local p = FOLDER_REKAMAN .. "/" .. dasar .. ext
  local n = 2
  while File(p).exists() do
    p = FOLDER_REKAMAN .. "/" .. dasar .. " (" .. n .. ")" .. ext
    n = n + 1
  end
  return p
end

local function ekstensi(path)
  return path:match("(%.[^%./]+)$") or ""
end

local function tanpaEkstensi(path)
  return (path:gsub("%.[^%./]+$", ""))
end

-- =====================================================
-- MESIN PEREKAM
-- =====================================================
local function tulisData(R, n)
  if R.raf then
    R.raf.write(R.buf, 0, n)
    R.ditulis = R.ditulis + n
    return true
  end
  local idx = R.codec.dequeueInputBuffer(0)
  if idx < 0 then return false end
  local ib = R.codec.getInputBuffer(idx)
  ib.clear()
  local len = math.min(n, ib.remaining())
  ib.put(R.buf, 0, len)
  local pts = (R.ditulis * 1000000) // R.bpd
  R.codec.queueInputBuffer(idx, 0, len, pts, 0)
  R.ditulis = R.ditulis + len
  return true
end

local function kuras(R, akhir)
  local info = R.info
  local batas = akhir and 300 or 50
  for _ = 1, batas do
    local idx = R.codec.dequeueOutputBuffer(info, akhir and 10000 or 0)
    if idx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED then
      R.track = R.muxer.addTrack(R.codec.getOutputFormat())
      R.muxer.start()
      R.muxMulai = true
    elseif idx >= 0 then
      local ob = R.codec.getOutputBuffer(idx)
      local flags = bulat(info.flags)
      local size = bulat(info.size)
      if size > 0 and (flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 and R.muxMulai then
        R.muxer.writeSampleData(R.track, ob, info)
        if R.cadangan then
          local data = byte[size]
          ob.position(info.offset)
          ob.get(data)
          tulisAdts(R, size)
          R.cadangan.write(data)
        end
      end
      R.codec.releaseOutputBuffer(idx, false)
      if (flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) ~= 0 then return true end
    elseif idx == MediaCodec.INFO_TRY_AGAIN_LATER then
      if not akhir then return false end
    end
  end
  return false
end

local function nilaiDetik(R)
  local now = System.currentTimeMillis()
  local terjeda = R.jeda or R.jedaTelepon
  -- Deteksi mikrofon bisu (akses mikrofon dimatikan atau dipakai aplikasi lain)
  if R.puncak == 0 then R.detikNol = R.detikNol + 1 else R.detikNol = 0 end
  if R.detikNol >= 3 and now - R.bisuTerakhir > 30000 then
    R.bisuTerakhir = now
    bicara("Peringatan, mikrofon tidak menangkap suara. Periksa akses mikrofon, atau tutup aplikasi lain yang memakai mikrofon.")
  end
  if R.s.peringatan == "1" and not R.tes and not terjeda then
    if R.puncak > 0 and R.puncak < 700 then
      R.detikPelan = R.detikPelan + 1
    else
      R.detikPelan = 0
    end
    if R.detikPelan >= 30 and now - R.peringatTerakhir > 120000 then
      R.peringatTerakhir = now
      R.detikPelan = 0
      bicara("Suara terlalu pelan. Dekatkan HP ke sumber suara.")
    end
    if R.klip >= 3 and now - R.peringatTerakhir > 60000 then
      R.peringatTerakhir = now
      bicara("Suara terlalu keras. Jauhkan HP sedikit.")
    end
  end
end

local function analisa(R, n)
  local bb = R.bb
  local puncak = R.puncak
  local klip = R.klip
  for i = 0, n - 2, 96 do
    local v = bb.getShort(i)
    if v < 0 then v = -v end
    if v > puncak then puncak = v end
    if v >= 32000 then klip = klip + 1 end
  end
  R.puncak = puncak
  R.klip = klip
  R.jendela = R.jendela + n
  if R.jendela >= R.bpd then
    nilaiDetik(R)
    R.jendela = 0
    R.puncak = 0
    R.klip = 0
  end
end

local function periksaBerkala(R)
  local now = System.currentTimeMillis()
  if now < R.cekMs then return end
  R.cekMs = now + 1000
  local detik = R.ditulis / R.bpd

  -- Jeda otomatis saat telepon
  if R.s.telepon == "1" and not R.tes and R.am then
    local mode = R.am.getMode()
    local sibuk = (mode == AudioManager.MODE_IN_CALL or mode == AudioManager.MODE_RINGTONE
      or mode == AudioManager.MODE_IN_COMMUNICATION)
    if sibuk and not R.jedaTelepon then
      R.jedaTelepon = true
      catatLog("Dijeda otomatis karena telepon")
      bicara("Ada telepon. Rekaman dijeda.")
    elseif not sibuk and R.jedaTelepon then
      R.jedaTelepon = false
      bicara("Telepon selesai. Rekaman dilanjutkan.")
    end
  end

  -- Tes bandingkan 7 detik
  if R.tes and detik >= 7 then berhentiSimpan() return end

  -- Berhenti otomatis
  local batas = tonumber(R.s.batas) or 0
  if not R.tes and batas > 0 and detik >= batas * 60 then
    bicara("Batas waktu tercapai.")
    berhentiSimpan()
    return
  end

  -- Memori hampir penuh
  if now >= R.memMs then
    R.memMs = now + 30000
    if File(AKAR).getUsableSpace() < 150 * MB then
      bicara("Memori hampir penuh. Rekaman dihentikan dan disimpan.")
      berhentiSimpan()
      return
    end
  end

  -- Batas ukuran WAV
  if R.raf and R.ditulis > 3900000000 then
    bicara("Batas ukuran file WAV tercapai. Rekaman dihentikan dan disimpan.")
    berhentiSimpan()
    return
  end

  -- Pengingat berkala
  if R.s.pengingat == "1" and not R.tes and not R.jeda and detik >= R.pengingatBerikut then
    R.pengingatBerikut = R.pengingatBerikut + 900
    bicara("Masih merekam, " .. formatDurasi(detik))
  end

  -- Pengingat kalau lupa melanjutkan jeda
  if R.jeda and now >= R.jedaIngat then
    R.jedaIngat = now + 600000
    bicara("Rekaman masih dijeda.")
  end

  -- Simpan cadangan secara berkala
  if R.cadangan and now >= R.flushMs then
    R.flushMs = now + 5000
    R.cadangan.flush()
  end
end

local function detak(R)
  for _ = 1, 16 do
    if not R.tunda then
      local n = R.rec.read(R.buf, 0, CHUNK, AudioRecord.READ_NON_BLOCKING)
      n = bulat(n)
      if n < 0 then error("Gagal membaca mikrofon, kode " .. n) end
      if n == 0 then break end
      analisa(R, n)
      if R.tes then
        -- Tes Bandingkan: simpan sebelum dan sesudah diolah
        R.raf.write(R.buf, 0, n)
        R.ditulis = R.ditulis + n
        if R.olah then
          System.arraycopy(R.buf, 0, R.buf2, 0, n)
          R.olah.proses(R.buf2, n)
          R.rafOlah.write(R.buf2, 0, n)
          R.ditulisOlah = R.ditulisOlah + n
        end
      elseif not (R.jeda or R.jedaTelepon) then
        if R.olah then
          local okOlah, errOlah = pcall(function() R.olah.proses(R.buf, n) end)
          if not okOlah then
            R.olah = nil
            catatLog("Pengolah suara bermasalah: " .. tostring(errOlah))
            bicara("Pengolah suara bermasalah. Rekaman dilanjutkan tanpa pengolah.")
          end
        end
        R.tunda = n
      end
    end
    if R.tunda then
      if tulisData(R, R.tunda) then
        R.tunda = nil
      else
        break
      end
    end
  end
  if R.codec then kuras(R, false) end
  periksaBerkala(R)
end

local function jalankanDetak(R)
  R.runnable = Runnable{ run = function()
    if REK.R ~= R or not R.hidup then return end
    local ok, err = pcall(detak, R)
    if not ok then
      gagal("Rekaman berhenti karena kesalahan", err)
      pcall(berhentiSimpan)
      return
    end
    if R.hidup then REK.handler.postDelayed(R.runnable, 40) end
  end }
  REK.handler.postDelayed(R.runnable, 40)
end

local function hentikanMesin(R)
  R.hidup = false
  pcall(function() R.rec.stop() end)
  pcall(function() R.rec.release() end)
  for _, e in ipairs(R.efek or {}) do
    pcall(function() e.release() end)
  end
  -- Tulis data yang tertunda, lalu ekor pengolah suara (fade keluar)
  if not R.batal and not R.tes then
    pcall(function()
      local function tulisPenuh(n)
        R.tunda = n
        for _ = 1, 50 do
          if tulisData(R, R.tunda) then R.tunda = nil return end
          if R.codec then kuras(R, false) end
        end
        R.tunda = nil
      end
      if R.tunda then tulisPenuh(R.tunda) end
      if R.olah then
        R.olah.mulaiSelesai()
        for _ = 1, 2000 do
          local m = bulat(R.olah.ambilSisa(R.buf, CHUNK))
          if m <= 0 then break end
          tulisPenuh(m)
        end
      end
    end)
  end
  if R.tes and R.rafOlah then
    pcall(function()
      if R.olah then
        R.olah.mulaiSelesai()
        for _ = 1, 2000 do
          local m = bulat(R.olah.ambilSisa(R.buf2, CHUNK))
          if m <= 0 then break end
          R.rafOlah.write(R.buf2, 0, m)
          R.ditulisOlah = R.ditulisOlah + m
        end
      end
      R.rafOlah.seek(0)
      R.rafOlah.write(headerWav(R.ditulisOlah, R.sr, R.ch))
      R.rafOlah.close()
    end)
  end
  if R.codec then
    if not R.batal then
      pcall(function()
        local idx = -1
        for _ = 1, 50 do
          idx = R.codec.dequeueInputBuffer(10000)
          if idx >= 0 then break end
          kuras(R, false)
        end
        if idx >= 0 then
          R.codec.queueInputBuffer(idx, 0, 0, (R.ditulis * 1000000) // R.bpd,
            MediaCodec.BUFFER_FLAG_END_OF_STREAM)
        end
        kuras(R, true)
      end)
    end
    pcall(function() R.codec.stop() end)
    pcall(function() R.codec.release() end)
  end
  if R.muxer then
    local ok = pcall(function()
      if R.muxMulai then R.muxer.stop() end
    end)
    R.muxOk = ok and R.muxMulai == true
    pcall(function() R.muxer.release() end)
  end
  if R.cadangan then pcall(function() R.cadangan.close() end) end
  if R.raf then
    pcall(function()
      R.raf.seek(0)
      R.raf.write(headerWav(R.ditulis, R.sr, R.ch))
      R.raf.close()
    end)
  end
  pcall(function()
    if R.wl and R.wl.isHeld() then R.wl.release() end
  end)
  REK.aktif = false
end

local function siapkanEncoder(R, format)
  local mime = (format == "opus") and "audio/opus" or "audio/mp4a-latm"
  local br = BITRATE[format][R.s.kualitas] or BITRATE[format].tinggi
  if R.ch == 2 then br = math.min(br * 2, 320000) end
  local fmt = MediaFormat.createAudioFormat(mime, R.sr, R.ch)
  fmt.setInteger(MediaFormat.KEY_BIT_RATE, br)
  fmt.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
  if format == "m4a" then
    fmt.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
  end
  R.codec = MediaCodec.createEncoderByType(mime)
  R.codec.configure(fmt, nil, nil, MediaCodec.CONFIGURE_FLAG_ENCODE)
  R.codec.start()
  local keluaran
  if format == "opus" then
    keluaran = MediaMuxer.OutputFormat.MUXER_OUTPUT_OGG
  else
    keluaran = MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4
  end
  R.muxer = MediaMuxer(R.path, keluaran)
  R.track = -1
  R.info = MediaCodec.BufferInfo()
  if format == "m4a" then
    R.cadangan = BufferedOutputStream(FileOutputStream(FILE_CADANGAN), 65536)
  end
end

local function bersihkanGagal(R)
  R.batal = true
  pcall(hentikanMesin, R)
  hapus(R.path)
  hapus(FILE_CADANGAN)
  hapus(FILE_STATUS)
  REK.aktif = false
  REK.R = nil
end

local function siapkan(R, s, modeTes)
  File(FOLDER_REKAMAN).mkdirs()
  File(FOLDER_DATA).mkdirs()
  if File(AKAR).getUsableSpace() < 300 * MB then
    error("Memori hampir penuh. Kosongkan memori dulu")
  end

  -- Pengolah suara (disiapkan sebelum mikrofon dibuka)
  if s.olah == "1" then
    local ok, p, info = pcall(buatPengolah, s, R.ch)
    if ok and p then
      R.olah = p
      R.infoOlah = info
    else
      R.infoOlah = "Merekam tanpa pengolah suara. " .. pesanSingkat(ok and info or p)
      catatLog("Pengolah suara tidak dipakai: " .. tostring(ok and info or p))
    end
  end

  -- Mikrofon
  local sumber = MediaRecorder.AudioSource.MIC
  if s.mik == "atas" then sumber = MediaRecorder.AudioSource.CAMCORDER end
  local chCfg = (R.ch == 2) and AudioFormat.CHANNEL_IN_STEREO or AudioFormat.CHANNEL_IN_MONO
  local minBuf = AudioRecord.getMinBufferSize(R.sr, chCfg, AudioFormat.ENCODING_PCM_16BIT)
  if minBuf <= 0 then error("Pengaturan mikrofon ini tidak didukung HP") end
  local besar = math.max(minBuf * 4, R.bpd * 2)
  R.rec = AudioRecord(sumber, R.sr, chCfg, AudioFormat.ENCODING_PCM_16BIT, besar)
  if R.rec.getState() ~= AudioRecord.STATE_INITIALIZED then
    error("Mikrofon tidak bisa dibuka. Mungkin sedang dipakai aplikasi lain, atau izin mikrofon belum diberikan")
  end

  -- Pilih perangkat mikrofon
  pcall(function()
    local am = service.getSystemService(Context.AUDIO_SERVICE)
    local daftar = luajava.astable(am.getDevices(AudioManager.GET_DEVICES_INPUTS))
    local luar, dalam
    for _, d in ipairs(daftar) do
      local t = d.getType()
      if t == AudioDeviceInfo.TYPE_WIRED_HEADSET or t == AudioDeviceInfo.TYPE_USB_DEVICE
        or t == AudioDeviceInfo.TYPE_USB_HEADSET then
        luar = luar or d
      elseif t == AudioDeviceInfo.TYPE_BUILTIN_MIC then
        dalam = dalam or d
      end
    end
    if s.mik == "otomatis" and luar then
      R.rec.setPreferredDevice(luar)
      R.mikLuar = true
    elseif s.mik ~= "otomatis" and dalam then
      R.rec.setPreferredDevice(dalam)
    end
  end)

  -- Efek suara bawaan HP
  local sid = R.rec.getAudioSessionId()
  R.efek = {}
  local tidakAda = {}
  local function pasang(kelas, aktif, nama)
    if not aktif then return end
    local ok = pcall(function()
      if kelas.isAvailable() then
        local x = kelas.create(sid)
        if x then
          x.setEnabled(true)
          table.insert(R.efek, x)
          return
        end
      end
      error("tidak ada")
    end)
    if not ok then table.insert(tidakAda, nama) end
  end
  pasang(NoiseSuppressor, s.ns == "1", "penghilang bising")
  pasang(AutomaticGainControl, s.agc == "1", "penguat suara")
  pasang(AcousticEchoCanceler, s.aec == "1", "peredam gema")
  if #tidakAda > 0 then
    R.infoEfek = table.concat(tidakAda, " dan ") .. " tidak tersedia di HP ini"
    catatLog(R.infoEfek)
  end

  -- File keluaran
  local dasar = "Rekaman " .. waktuSekarang("dd-MM-yyyy 'jam' HH.mm")
  if R.format == "wav" then
    R.path = modeTes and FILE_TES or namaUnik(dasar, ".wav")
    hapus(R.path)
    R.raf = RandomAccessFile(R.path, "rw")
    R.raf.setLength(0)
    R.raf.write(headerWav(0, R.sr, R.ch))
    if modeTes and R.olah then
      hapus(FILE_TES_OLAH)
      R.rafOlah = RandomAccessFile(FILE_TES_OLAH, "rw")
      R.rafOlah.setLength(0)
      R.rafOlah.write(headerWav(0, R.sr, R.ch))
    end
  else
    if R.format == "opus" then
      R.path = namaUnik(dasar, ".opus")
      local ok, err = pcall(siapkanEncoder, R, "opus")
      if not ok then
        catatLog("Opus gagal: " .. tostring(err))
        pcall(function() R.codec.release() end)
        pcall(function() R.muxer.release() end)
        hapus(R.path)
        R.codec, R.muxer = nil, nil
        R.format = "m4a"
        R.infoOpus = "Opus tidak didukung, memakai M4A"
      end
    end
    if R.format == "m4a" then
      R.path = namaUnik(dasar, ".m4a")
      siapkanEncoder(R, "m4a")
    end
  end

  if not modeTes then
    tulisTeks(FILE_STATUS, "format=" .. R.format .. "\npath=" .. R.path .. "\nsr=" .. R.sr
      .. "\nch=" .. R.ch .. "\n", false)
  end

  R.buf = byte[CHUNK]
  R.buf2 = byte[CHUNK]
  R.bb = ByteBuffer.wrap(R.buf).order(ByteOrder.LITTLE_ENDIAN)
  R.am = service.getSystemService(Context.AUDIO_SERVICE)

  R.rec.startRecording()
  if R.rec.getRecordingState() ~= AudioRecord.RECORDSTATE_RECORDING then
    error("Mikrofon menolak merekam. Mungkin sedang dipakai aplikasi lain")
  end

  -- Tetap merekam saat layar mati
  pcall(function()
    local pm = service.getSystemService(Context.POWER_SERVICE)
    R.wl = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "PerekamBangJoni:rekam")
    R.wl.acquire(6 * 3600 * 1000)
  end)
end

mulaiRekam = function(s, modeTes)
  if REK.aktif then return end
  if not REK.handler then REK.handler = Handler(Looper.getMainLooper()) end
  local ch = (s.saluran == "stereo") and 2 or 1
  local R = {
    s = s, tes = modeTes, sr = SAMPLE_RATE, ch = ch, bpd = SAMPLE_RATE * ch * 2,
    format = modeTes and "wav" or s.format, ditulis = 0, ditulisOlah = 0, tanda = {},
    jeda = false, jedaTelepon = false, hidup = true,
    jendela = 0, puncak = 0, klip = 0, detikNol = 0, detikPelan = 0,
    bisuTerakhir = 0, peringatTerakhir = 0, pengingatBerikut = 900,
    cekMs = 0, memMs = 0, flushMs = 0, jedaIngat = 0,
  }
  local ok, err = pcall(siapkan, R, s, modeTes)
  if not ok then
    bersihkanGagal(R)
    gagal("Rekaman gagal dimulai", err)
    return
  end
  R.mulaiMs = System.currentTimeMillis()
  REK.R = R
  REK.aktif = true
  jalankanDetak(R)

  if s.suara == "1" then
    pcall(function() service.playSoundGestureBegin() end)
    getar()
  end
  if modeTes then
    -- Saat tes, tidak ada suara TTS supaya pengolah bisa belajar dari bising ruangan
    if s.suara ~= "1" then getar() end
    catatLog("Mulai tes bandingkan")
    return
  end
  local teks = "Mulai merekam"
  if R.mikLuar then teks = teks .. ", memakai mikrofon eksternal" end
  if R.infoOpus then teks = teks .. ". " .. R.infoOpus end
  if R.infoOlah then teks = teks .. ". " .. R.infoOlah end
  if R.infoEfek and (modeTes or not REK.sudahInfoEfek) then
    teks = teks .. ". " .. R.infoEfek
    REK.sudahInfoEfek = true
  end
  bicara(teks)
  catatLog("Mulai: " .. R.path .. " format " .. R.format)
end

-- =====================================================
-- SETELAH MEREKAM
-- =====================================================
local function tulisTanda(R, path)
  if #R.tanda == 0 then return end
  R.tandaPath = tanpaEkstensi(path) .. " - tanda.txt"
  local t = { "Tanda bagian penting dalam " .. File(path).getName(), "" }
  for i, d in ipairs(R.tanda) do
    t[#t + 1] = "Tanda " .. i .. ": " .. formatJam(d) .. ", " .. formatDurasi(d)
  end
  pcall(tulisTeks, R.tandaPath, table.concat(t, "\n") .. "\n", false)
end

local function selesaiAkhir(R)
  pcall(function() MediaScannerConnection.scanFile(service, String{ R.akhirPath }, nil, nil) end)
  local f = File(R.akhirPath)
  if R.s.suara == "1" then
    pcall(function() service.playSoundGestureEnd() end)
    getar()
  end
  local teks = "Rekaman selesai"
  if R.s.bacakan == "1" then
    teks = teks .. ", " .. formatDurasi(R.ditulis / R.bpd) .. ", " .. formatUkuran(f.length())
  end
  if #R.tanda > 0 then teks = teks .. ", " .. #R.tanda .. " tanda" end
  bicara(teks .. ".")
  catatLog("Selesai: " .. R.akhirPath)
  if R.s.bagikan == "1" then
    pcall(function() service.shareFile(R.akhirPath) end)
  end
end

local function tanyaNama(R)
  local ids = {}
  local d = LuaDialog(CTX)
  d.View = loadlayout({ LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp",
    { EditText, id = "et", hint = "Nama rekaman, misalnya Kajian Siak", layout_width = "fill", singleLine = true },
    { Button, id = "bOk", text = "Simpan nama", layout_width = "fill" },
    { Button, id = "bLewati", text = "Pakai nama tanggal", layout_width = "fill" },
  }, ids)
  d.setTitle("Beri nama rekaman")
  pcall(function() d.setCancelable(false) end)
  ids.bOk.onClick = function()
    d.hide()
    local nama = tostring(ids.et.getText())
    nama = nama:gsub('[\\/:%*%?"<>|]', ""):gsub("^%s+", ""):gsub("%s+$", "")
    if nama ~= "" then
      local ext = ekstensi(R.akhirPath)
      local baru = namaUnik(nama, ext)
      if File(R.akhirPath).renameTo(File(baru)) then
        if R.tandaPath then
          local tandaBaru = tanpaEkstensi(baru) .. " - tanda.txt"
          pcall(function() File(R.tandaPath).renameTo(File(tandaBaru)) end)
        end
        R.akhirPath = baru
      else
        bicara("Nama gagal diganti, memakai nama tanggal.")
      end
    end
    selesaiAkhir(R)
  end
  ids.bLewati.onClick = function()
    d.hide()
    selesaiAkhir(R)
  end
  d.show()
end

local function putarFile(path, pengantar, lalu)
  bicara(pengantar)
  nanti(2200, function()
    local mp = MediaPlayer()
    mp.setDataSource(path)
    mp.prepare()
    mp.setOnCompletionListener(MediaPlayer.OnCompletionListener{ onCompletion = function(m)
      pcall(function() m.release() end)
      REK.mpTes = nil
      nanti(600, lalu)
    end })
    REK.mpTes = mp
    mp.start()
  end)
end

local function putarTes(R)
  local function selesaiTes()
    hapus(FILE_TES)
    hapus(FILE_TES_OLAH)
    bicara("Tes selesai. Membuka pengaturan.")
    nanti(2000, function() bukaPengaturan() end)
  end
  if R.rafOlah then
    putarFile(FILE_TES, "Sebelum diolah.", function()
      putarFile(FILE_TES_OLAH, "Sesudah diolah.", selesaiTes)
    end)
  else
    putarFile(FILE_TES, "Hasil tes, tanpa pengolah suara.", selesaiTes)
  end
end

berhentiSimpan = function()
  local R = REK.R
  if not R or not R.hidup then return end
  hentikanMesin(R)
  REK.R = nil
  if R.tes then putarTes(R) return end

  hapus(FILE_STATUS)
  if R.ditulis < R.bpd then
    hapus(R.path)
    hapus(FILE_CADANGAN)
    bicara("Rekaman terlalu pendek, tidak disimpan.")
    return
  end

  local path = R.path
  if R.format == "m4a" then
    if R.muxOk then
      hapus(FILE_CADANGAN)
    else
      -- Penyimpanan M4A gagal, selamatkan dari cadangan AAC
      local alt = tanpaEkstensi(path) .. ".aac"
      hapus(path)
      File(FILE_CADANGAN).renameTo(File(alt))
      path = alt
      catatLog("M4A gagal ditutup, disimpan sebagai AAC")
    end
  end
  R.akhirPath = path
  tulisTanda(R, path)
  if R.s.nama == "1" then tanyaNama(R) else selesaiAkhir(R) end
end

local function batalkan()
  local R = REK.R
  if not R then return end
  R.batal = true
  hentikanMesin(R)
  hapus(R.path)
  hapus(FILE_CADANGAN)
  hapus(FILE_STATUS)
  REK.R = nil
  catatLog("Dibatalkan: " .. tostring(R.path))
end

-- Memperbaiki rekaman yang terputus karena HP mati atau Jieshuo tertutup
local function pulihkan()
  local isi = bacaTeks(FILE_STATUS)
  if not isi then return end
  hapus(FILE_STATUS)
  local t = bacaKunci(isi)
  local hasil
  if t.format == "wav" and t.path and File(t.path).exists() then
    local raf = RandomAccessFile(t.path, "rw")
    local panjang = raf.length() - 44
    if panjang > 0 then
      raf.seek(0)
      raf.write(headerWav(panjang, tonumber(t.sr) or SAMPLE_RATE, tonumber(t.ch) or 1))
      hasil = t.path
    end
    raf.close()
  elseif t.format == "m4a" and t.path then
    local c = File(FILE_CADANGAN)
    if c.exists() and c.length() > 0 then
      local alt = tanpaEkstensi(t.path) .. ".aac"
      hapus(t.path)
      if c.renameTo(File(alt)) then hasil = alt end
    end
  elseif t.format == "opus" and t.path and File(t.path).exists() and File(t.path).length() > 1000 then
    hasil = t.path
  end
  if hasil then
    pcall(function() MediaScannerConnection.scanFile(service, String{ hasil }, nil, nil) end)
    bicara("Rekaman yang terputus sebelumnya sudah diselamatkan, " .. File(hasil).getName())
    catatLog("Dipulihkan: " .. hasil)
  else
    catatLog("Pemulihan: tidak ada yang bisa diselamatkan")
  end
end

-- =====================================================
-- TAMPILAN
-- =====================================================
local function pilih(judul, daftar, saatDipilih)
  local ids = {}
  local d = LuaDialog(CTX)
  d.View = loadlayout({ GridView, id = "daftar", numColumns = 1, layout_width = "fill", layout_height = "fill" }, ids)
  ids.daftar.adapter = SingleLineAdapter(service, String(daftar))
  d.setTitle(judul)
  d.setButton3("Batal")
  ids.daftar.onItemClick = function(l, v, i)
    d.hide()
    local ok, err = pcall(saatDipilih, bulat(i) + 1)
    if not ok then gagal("Terjadi kesalahan", err) end
  end
  d.show()
end

local function tentang()
  local ids = {}
  local d = LuaDialog(CTX)
  local nomor = (bacaTeks(File(folderPustaka(), "versi.txt").getAbsolutePath()) or ""):match("%d+")
  local infoPustaka = nomor and ("Pengolah suara terpasang, nomor " .. nomor .. ".") or "Pengolah suara belum terunduh."
  d.View = loadlayout({ LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp",
    { TextView, layout_width = "fill", text =
      "Perekam Suara Jieshuo versi " .. VERSI .. "\n" ..
      "Buatan Bang Joni\n\n" ..
      infoPustaka .. "\n\n" ..
      "Kritik dan saran:\n" ..
      "marjoni.rizki@gmail.com\n\n" ..
      "Rekaman disimpan di folder jieshuo, Rekaman.\n" ..
      "Pengaturan dan file log ada di folder jieshuo, PerekamBangJoni." },
    { Button, id = "bTutup", text = "Tutup", layout_width = "fill" },
  }, ids)
  d.setTitle("Tentang plugin")
  ids.bTutup.onClick = function() d.hide() end
  d.show()
end

bukaPengaturan = function()
  local s, ada = muatSetelan()
  local ids = {}
  local isi = { LinearLayout, orientation = "vertical", layout_width = "fill", padding = "12dp" }
  local pengantar = "Ketuk pilihan untuk mengganti. Setelah selesai, ketuk Simpan dan tutup di bagian bawah."
  if not ada then pengantar = "Selamat datang. " .. pengantar end
  table.insert(isi, { TextView, text = pengantar, layout_width = "fill", padding = "4dp" })
  local daftarCentang = {}
  for _, t in ipairs(TAMPILAN) do
    if t[1] == "judul" then
      table.insert(isi, { TextView, text = t[2], layout_width = "fill", padding = "8dp", textSize = "18sp" })
    elseif t[1] == "pilih" then
      table.insert(isi, { Button, id = "p_" .. t[2], layout_width = "fill", allCaps = false })
    elseif t[1] == "centang" then
      table.insert(isi, { CheckBox, id = "c_" .. t[2], text = t[3], layout_width = "fill", padding = "6dp" })
      table.insert(daftarCentang, t[2])
    elseif t[1] == "tombol" then
      table.insert(isi, { Button, id = t[2], text = t[3], layout_width = "fill", allCaps = false })
    end
  end
  table.insert(isi, { TextView, text = "Tindakan", layout_width = "fill", padding = "8dp", textSize = "18sp" })
  table.insert(isi, { Button, id = "bTes", text = "Tes bandingkan 7 detik, sebelum dan sesudah diolah", layout_width = "fill", allCaps = false })
  table.insert(isi, { Button, id = "bSimpan", text = "Simpan dan tutup", layout_width = "fill", allCaps = false })
  table.insert(isi, { Button, id = "bAwal", text = "Kembalikan ke pengaturan awal", layout_width = "fill", allCaps = false })
  table.insert(isi, { Button, id = "bTentang", text = "Tentang plugin", layout_width = "fill", allCaps = false })
  table.insert(isi, { Button, id = "bTutup", text = "Tutup tanpa menyimpan", layout_width = "fill", allCaps = false })

  local d = LuaDialog(CTX)
  d.View = loadlayout({ ScrollView, layout_width = "fill", layout_height = "fill", isi }, ids)
  d.setTitle("Pengaturan Perekam Suara")

  local function segarkan()
    for _, p in ipairs(PILIHAN) do
      ids["p_" .. p.kunci].setText(p.judul .. ": " .. labelDari(p, s[p.kunci]) .. ". Ketuk untuk mengganti")
    end
    for _, k in ipairs(daftarCentang) do
      ids["c_" .. k].setChecked(s[k] == "1")
    end
  end
  local function ambilCentang()
    for _, k in ipairs(daftarCentang) do
      s[k] = ids["c_" .. k].isChecked() and "1" or "0"
    end
  end
  segarkan()

  for _, p in ipairs(PILIHAN) do
    ids["p_" .. p.kunci].onClick = function()
      ambilCentang()
      pilih(p.judul, p.label, function(i)
        s[p.kunci] = p.nilai[i]
        local ucap = p.judul .. ", " .. p.label[i]
        if p.kunci == "gaya" and GAYA[p.nilai[i]] then
          for k, v in pairs(GAYA[p.nilai[i]]) do s[k] = v end
          s.olah = "1"
          ucap = ucap .. ". Pengaturan pengolah suara disesuaikan."
        elseif KUNCI_GAYA[p.kunci] and s.gaya ~= "sendiri" then
          s.gaya = "sendiri"
          ucap = ucap .. ". Gaya suara menjadi Atur sendiri."
        end
        segarkan()
        bicara(ucap)
      end)
    end
  end

  -- Mengubah penyamaan volume juga membuat gaya menjadi Atur sendiri
  ids.c_ratakan.onClick = function()
    ambilCentang()
    if s.gaya ~= "sendiri" then
      s.gaya = "sendiri"
      segarkan()
      bicara("Gaya suara menjadi Atur sendiri.")
    end
  end

  ids.bPerbarui.onClick = function()
    bicara("Memeriksa pengolah suara.")
    nanti(800, function()
      local ok, siap, baru, nomor = pcall(perbaruiPustaka, true)
      if not ok then
        gagal("Pemeriksaan gagal", siap)
      elseif baru then
        bicara("Pengolah suara diperbarui ke nomor " .. tostring(nomor) .. ".")
      elseif siap then
        bicara("Pengolah suara sudah yang terbaru, nomor " .. tostring(nomor) .. ".")
      else
        bicara("Pengolah suara belum bisa diunduh. Periksa internet.")
      end
    end)
  end

  ids.bSimpan.onClick = function()
    ambilCentang()
    local ok, err = pcall(simpanSetelan, s)
    d.hide()
    if not ok then gagal("Pengaturan gagal disimpan", err) return end
    if REK.aktif then
      bicara("Pengaturan disimpan. Berlaku untuk rekaman berikutnya.")
    else
      bicara("Pengaturan disimpan. Jalankan plugin lagi untuk mulai merekam.")
    end
  end

  ids.bAwal.onClick = function()
    for k, v in pairs(AWAL) do s[k] = v end
    segarkan()
    bicara("Dikembalikan ke pengaturan awal. Ketuk Simpan dan tutup untuk menyimpan.")
  end

  ids.bTes.onClick = function()
    if REK.aktif then
      bicara("Tes tidak bisa dilakukan saat sedang merekam.")
      return
    end
    ambilCentang()
    pcall(simpanSetelan, s)
    d.hide()
    bicara("Pengaturan disimpan. Tes segera dimulai. Diam 2 detik dulu, lalu bicaralah.")
    local salinan = salin(s)
    nanti(4500, function() mulaiRekam(salinan, true) end)
  end

  ids.bTentang.onClick = function() tentang() end

  ids.bTutup.onClick = function()
    d.hide()
    bicara("Ditutup tanpa menyimpan.")
  end

  d.show()
end

local function menuKontrol()
  local R = REK.R
  local detik = R.ditulis / R.bpd
  local judul
  if R.jeda or R.jedaTelepon then
    judul = "Rekaman dijeda, " .. formatDurasi(detik)
  else
    judul = "Sedang merekam, " .. formatDurasi(detik)
  end
  local daftar = {
    "Berhenti dan simpan",
    R.jeda and "Lanjutkan rekaman" or "Jeda rekaman",
    "Tandai bagian penting",
    "Berapa lama sudah merekam",
    "Batalkan dan hapus rekaman",
    "Pengaturan, berlaku untuk rekaman berikutnya",
  }
  pilih(judul, daftar, function(i)
    if REK.R ~= R then return end
    if i == 1 then
      berhentiSimpan()
    elseif i == 2 then
      if R.jeda then
        R.jeda = false
        bicara("Rekaman dilanjutkan.")
      else
        R.jeda = true
        R.jedaIngat = System.currentTimeMillis() + 600000
        bicara("Rekaman dijeda.")
      end
    elseif i == 3 then
      local d = R.ditulis / R.bpd
      table.insert(R.tanda, d)
      bicara("Tanda " .. #R.tanda .. " pada " .. formatDurasi(d))
    elseif i == 4 then
      local t = "Sudah merekam " .. formatDurasi(R.ditulis / R.bpd)
      if R.jeda or R.jedaTelepon then t = t .. ", sedang dijeda" end
      if #R.tanda > 0 then t = t .. ", " .. #R.tanda .. " tanda" end
      bicara(t)
    elseif i == 5 then
      pilih("Yakin hapus rekaman ini?", { "Tidak, lanjutkan merekam", "Ya, hapus rekaman" }, function(j)
        if j == 2 and REK.R == R then
          batalkan()
          bicara("Rekaman dibatalkan dan dihapus.")
        end
      end)
    elseif i == 6 then
      bukaPengaturan()
    end
  end)
end

-- =====================================================
-- JALUR UTAMA
-- =====================================================
local function utama()
  if not REK.handler then REK.handler = Handler(Looper.getMainLooper()) end

  if REK.aktif and REK.R then
    local R = REK.R
    if R.tes then
      bicara("Tes mikrofon sedang berjalan.")
      return
    end
    -- Dijalankan dua kali cepat: batalkan dan buka pengaturan
    if System.currentTimeMillis() - R.mulaiMs < 2000 then
      batalkan()
      bicara("Rekaman dibatalkan. Membuka pengaturan.")
      bukaPengaturan()
      return
    end
    menuKontrol()
    return
  end

  pcall(pulihkan)

  local s, ada = muatSetelan()
  if not ada then
    bicara("Selamat datang. Silakan atur perekam dulu.")
    bukaPengaturan()
    return
  end
  mulaiRekam(s, false)
end

local ok, err = xpcall(utama, function(e)
  if debug and debug.traceback then return debug.traceback(tostring(e)) end
  return tostring(e)
end)
if not ok then gagal("Terjadi kesalahan", err) end
return true
