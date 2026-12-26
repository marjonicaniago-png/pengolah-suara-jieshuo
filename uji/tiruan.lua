-- HP tiruan untuk menguji main.lua Perekam Suara Jieshuo di luar HP.
-- Meniru bagian Android, Jieshuo, dan luajava yang dipakai plugin.
local M = {}
M.jam = 1000000          -- milidetik virtual
M.antrian = {}           -- tugas Handler.postDelayed
M.ucapanJieshuo = {}     -- service.asyncSpeak
M.ucapanTTS = {}         -- TextToSpeech.speak
M.bunyi = {}
M.dialog = {}            -- dialog yang sedang tampil
M.fs = {}                -- sistem file tiruan: path -> isi
M.jumlahLoader = 0
M.kelasTermuat = {}
M.peristiwa = {}
M.pengolahDibuat = 0
local function catat(x) M.peristiwa[#M.peristiwa + 1] = string.format("[%7.2f] %s", (M.jam - 1000000) / 1000, x) end
M.catat = catat

local function obj(t) return t end

-- ---------------- penjadwal ----------------
function M.jadwal(ms, f)
  M.antrian[#M.antrian + 1] = { waktu = M.jam + ms, f = f, urut = #M.antrian }
end
function M.majukan(ms)
  local akhir = M.jam + ms
  while true do
    table.sort(M.antrian, function(a, b) if a.waktu == b.waktu then return a.urut < b.urut end return a.waktu < b.waktu end)
    local t = M.antrian[1]
    if not t or t.waktu > akhir then break end
    table.remove(M.antrian, 1)
    M.jam = t.waktu
    local ok, err = pcall(t.f)
    if not ok then catat("GALAT TUGAS: " .. tostring(err)); M.galat = (M.galat or 0) + 1 end
  end
  M.jam = akhir
end

-- ---------------- sistem file ----------------
local function normal(p) return (tostring(p):gsub("//+", "/")) end
local function File(a, b)
  local path
  if b ~= nil then
    path = (type(a) == "table" and a._path or tostring(a)) .. "/" .. tostring(b)
  else
    path = type(a) == "table" and a._path or tostring(a)
  end
  path = normal(path)
  local f = { _path = path }
  f.exists = function() return M.fs[path] ~= nil or M.fs[path .. "/"] ~= nil end
  f.length = function() return M.fs[path] and #M.fs[path] or 0 end
  f.delete = function() local ada = M.fs[path] ~= nil; M.fs[path] = nil; return ada end
  f.mkdirs = function() M.fs[path .. "/"] = true; return true end
  f.getParentFile = function() return File(path:match("^(.*)/[^/]*$") or "/") end
  f.getAbsolutePath = function() return path end
  f.getName = function() return path:match("([^/]*)$") end
  f.setReadOnly = function() return true end
  f.getUsableSpace = function() return 137706 * 1048576 end
  f.renameTo = function(o) if M.fs[path] == nil then return false end M.fs[o._path] = M.fs[path]; M.fs[path] = nil; return true end
  return f
end
M.File = File

local function aliranTulis(path, tambah)
  path = type(path) == "table" and path._path or tostring(path)
  if not tambah or M.fs[path] == nil then M.fs[path] = "" end
  local s = {}
  s.write = function(a, off, n)
    if type(a) == "number" then M.fs[path] = M.fs[path] .. "x"
    elseif type(a) == "string" then M.fs[path] = M.fs[path] .. a
    elseif type(a) == "table" then M.fs[path] = M.fs[path] .. string.rep("x", n or a.n or 0) end
  end
  s.close = function() end
  s.flush = function() end
  s._path = path
  return s
end

local function lingkungan()
  local E = {}
  E.File = File
  E.FileOutputStream = function(p, tambah) return aliranTulis(p, tambah) end
  E.BufferedOutputStream = function(o) return o end
  E.OutputStreamWriter = function(o) return { write = function(t) o.write(tostring(t)) end, close = function() end } end
  E.FileInputStream = function(p)
    local path = type(p) == "table" and p._path or tostring(p)
    local isi = M.fs[path] or ""
    local habis = false
    return { _isi = isi, read = function(buf) if habis or #isi == 0 then return -1 end habis = true; return #isi end, close = function() end }
  end
  E.InputStreamReader = function(fis) return fis end
  E.BufferedReader = function(fis)
    local baris = {}
    for b in (fis._isi .. "\n"):gmatch("([^\n]*)\n") do baris[#baris + 1] = b end
    if baris[#baris] == "" then baris[#baris] = nil end
    local i = 0
    return { readLine = function() i = i + 1; return baris[i] end, close = function() end }
  end
  E.FileWriter = function(p, tambah) return aliranTulis(p, tambah) end
  E.RandomAccessFile = function(p, mode)
    local path = tostring(p)
    if mode == "rw" and M.fs[path] == nil then M.fs[path] = "" end
    local pos = 0
    return {
      setLength = function(n) M.fs[path] = string.rep("x", n) end,
      write = function(a, off, n) local d = type(a) == "table" and (n or a.n or 0) or #tostring(a); M.fs[path] = (M.fs[path] or "") .. string.rep("x", d) end,
      seek = function(n) pos = n end,
      read = function(buf, off, n) local sisa = #(M.fs[path] or "") - pos; if sisa <= 0 then return -1 end local k = math.min(n, sisa); pos = pos + k; return k end,
      length = function() return #(M.fs[path] or "") end,
      close = function() end,
    }
  end

  -- ---------------- array byte & ByteBuffer ----------------
  E.byte = setmetatable({}, { __index = function(_, n) return { n = n, _byte = true } end })
  local function buatBB(arr)
    local bb = {}
    bb.order = function() return bb end
    bb.getShort = function(i) return ((i * 7919) % 2000) - 1000 end
    bb.putShort = function() return bb end
    bb.putInt = function() return bb end
    bb.put = function() return bb end
    bb.array = function() return arr or { n = 44 } end
    return bb
  end
  E.ByteBuffer = { wrap = function(a) return buatBB(a) end, allocate = function(n) return buatBB({ n = n }) end }
  E.ByteOrder = { LITTLE_ENDIAN = "LE" }
  E.String = function(x)
    if type(x) == "table" then return x end
    return { getBytes = function() return { n = #tostring(x) } end, _s = tostring(x) }
  end

  -- ---------------- System ----------------
  M.propsBersama = M.propsBersama or {}
  local props = M.propsBersama
  E.System = {
    currentTimeMillis = function() return M.jam end,
    nanoTime = function() return M.jam * 1000000 end,
    arraycopy = function() end,
    getProperties = function()
      return { get = function(k) return props[k] end, put = function(k, v) props[k] = v end }
    end,
  }
  M.props = props

  -- ---------------- Handler & Runnable ----------------
  E.Looper = { getMainLooper = function() return "main" end }
  E.Handler = function() return { postDelayed = function(r, ms) M.jadwal(ms, r.run) end, post = function(r) M.jadwal(0, r.run) end } end
  E.Runnable = function(t) return t end

  -- ---------------- tampilan ----------------
  local function buatView(def)
    local v = { _def = def, _teks = def.text, _centang = false }
    v.setText = function(t) v._teks = tostring(t) end
    v.getText = function() return v._isian or "" end
    v.setChecked = function(b) v._centang = b end
    v.isChecked = function() return v._centang end
    return v
  end
  E.loadlayout = function(def, ids)
    local function jalan(d)
      if type(d) ~= "table" then return end
      if d.id then ids[d.id] = buatView(d) end
      for i = 2, #d do jalan(d[i]) end
    end
    jalan(def)
    return { _layout = def }
  end
  E.LuaDialog = function()
    local d = { _judul = "", tampil = false }
    d.setTitle = function(t) d._judul = tostring(t); return d end
    d.setButton3 = function() return d end
    d.setCancelable = function() end
    d.show = function() d.tampil = true; M.dialog[#M.dialog + 1] = d; catat("Dialog tampil: " .. d._judul) end
    d.hide = function() d.tampil = false end
    return setmetatable(d, { __newindex = function(t, k, v) rawset(t, k, v) end })
  end
  E.SingleLineAdapter = function(_, daftar) return { _daftar = daftar } end
  for _, n in ipairs({ "LinearLayout", "ScrollView", "TextView", "Button", "CheckBox", "EditText", "GridView" }) do E[n] = n end

  -- ---------------- tanggal ----------------
  E.Locale = setmetatable({ getDefault = function() return "id" end }, { __call = function() return "id-ID" end })
  E.Date = function() return {} end
  E.SimpleDateFormat = function() return { format = function() return "23-12-2026 jam 09.00" end } end

  -- ---------------- Android audio ----------------
  E.MediaRecorder = { AudioSource = { MIC = 1, CAMCORDER = 5, UNPROCESSED = 9 } }
  E.AudioFormat = { CHANNEL_IN_STEREO = 12, CHANNEL_IN_MONO = 16, CHANNEL_OUT_STEREO = 12, CHANNEL_OUT_MONO = 4, ENCODING_PCM_16BIT = 2 }
  E.AudioRecord = setmetatable({ STATE_INITIALIZED = 1, RECORDSTATE_RECORDING = 3, READ_NON_BLOCKING = 1,
    getMinBufferSize = function() return 3840 end }, { __call = function(_, src, sr, cfg, enc, besar)
      local ch = cfg == 12 and 2 or 1
      local mulai = M.jam
      local dibaca = 0
      catat("AudioRecord dibuka, sumber " .. src .. ", saluran " .. ch)
      return {
        getState = function() return 1 end, startRecording = function() mulai = M.jam end,
        getRecordingState = function() return 3 end, getAudioSessionId = function() return 77 end,
        setPreferredDevice = function() end, stop = function() end, release = function() end,
        read = function(buf, off, n)
          local ada = math.floor((M.jam - mulai) * 48 * ch * 2) - dibaca
          local k = math.min(n, ada)
          k = k - (k % (2 * ch))
          if k <= 0 then return 0 end
          dibaca = dibaca + k
          return k
        end,
      }
    end })
  E.AudioTrack = setmetatable({ WRITE_NON_BLOCKING = 1, MODE_STREAM = 1, getMinBufferSize = function() return 4000 end },
    { __call = function() return { setVolume = function() end, flush = function() end, play = function() catat("Dengar langsung diputar") end,
      pause = function() end, stop = function() end, release = function() end, write = function() return 0 end } end })
  local efek = function(nama, ada) return { isAvailable = function() return ada end,
    create = function() return { setEnabled = function() end, release = function() end,
      getClass = function() return { getSimpleName = function() return nama end } end } end } end
  E.NoiseSuppressor = efek("NoiseSuppressor", true)
  E.AutomaticGainControl = efek("AutomaticGainControl", false)
  E.AcousticEchoCanceler = efek("AcousticEchoCanceler", true)
  local function daftarJava(t) return { size = function() return #t end, get = function(i) return t[i + 1] end, _t = t } end
  M.earphone = nil
  E.AudioManager = { GET_DEVICES_INPUTS = 1, GET_DEVICES_OUTPUTS = 2, MODE_IN_CALL = 2, MODE_RINGTONE = 1,
    MODE_IN_COMMUNICATION = 3, PROPERTY_OUTPUT_SAMPLE_RATE = "rate", PROPERTY_OUTPUT_FRAMES_PER_BUFFER = "fpb" }
  E.AudioEffect = { queryEffects = function() return { _arr = { { name = "NoiseSuppressor" }, { name = "AcousticEchoCanceler" } } } end }
  E.AudioDeviceInfo = { TYPE_WIRED_HEADSET = 3, TYPE_USB_DEVICE = 11, TYPE_USB_HEADSET = 22, TYPE_BUILTIN_MIC = 15 }
  local function perangkat(tipe, alamat) return { getType = function() return tipe end, getAddress = function() return alamat end } end
  local audioManager = {
    getDevices = function(jenis)
      if jenis == 1 then return { _arr = { perangkat(15, "bottom"), perangkat(15, "back") } } end
      local d = { perangkat(2, "") }
      if M.earphone == "kabel" then d[#d + 1] = perangkat(3, "") end
      if M.earphone == "Bluetooth" then d[#d + 1] = perangkat(8, "") end
      return { _arr = d }
    end,
    getMode = function() return 0 end,
    getRingerMode = function() return M.modeDering or 2 end,
    getProperty = function(k) if k == "rate" then return "48000" end return "true" end,
    getActiveRecordingConfigurations = function() return daftarJava({}) end,
    isBluetoothScoAvailableOffCall = function() return true end,
  }
  local powerManager = {
    newWakeLock = function() return { acquire = function() end, isHeld = function() return true end, release = function() end } end,
    isInteractive = function() return true end, isPowerSaveMode = function() return false end,
    isIgnoringBatteryOptimizations = function() return true end, getCurrentThermalStatus = function() return 0 end,
  }
  E.PowerManager = { PARTIAL_WAKE_LOCK = 1 }
  E.Context = { AUDIO_SERVICE = "audio", POWER_SERVICE = "power", BATTERY_SERVICE = "battery", VIBRATOR_SERVICE = "vibrator",
    LOCATION_SERVICE = "location" }
  E.Build = { MANUFACTURER = "samsung", MODEL = "SM-A566B", VERSION = { RELEASE = "17", SDK_INT = 37 } }
  E.MediaCodec = {
    INFO_OUTPUT_FORMAT_CHANGED = -2, INFO_TRY_AGAIN_LATER = -1, BUFFER_FLAG_CODEC_CONFIG = 2,
    BUFFER_FLAG_END_OF_STREAM = 4, CONFIGURE_FLAG_ENCODE = 1,
    BufferInfo = function() return { flags = 0, size = 0, offset = 0, presentationTimeUs = 0 } end,
    createEncoderByType = function(mime)
      local formatBerubah = false
      local eos = false
      local c = {}
      c.configure = function() end
      c.start = function() end
      c.stop = function() end
      c.release = function() end
      c.dequeueInputBuffer = function() return 0 end
      c.getInputBuffer = function() return { clear = function() end, remaining = function() return 16384 end, put = function() end } end
      c.queueInputBuffer = function(i, off, n, pts, flags) if flags == 4 then eos = true end end
      c.dequeueOutputBuffer = function(info)
        if not formatBerubah then formatBerubah = true; return -2 end
        if eos then info.flags = 4; info.size = 0; eos = false; return 0 end
        return -1
      end
      c.getOutputFormat = function() return "format" end
      c.getOutputBuffer = function() return { position = function() end, get = function() end } end
      c.releaseOutputBuffer = function() end
      return c
    end,
  }
  E.MediaFormat = { createAudioFormat = function() return { setInteger = function() end } end,
    KEY_BIT_RATE = "b", KEY_MAX_INPUT_SIZE = "m", KEY_AAC_PROFILE = "p",
    KEY_MIME = "mime", KEY_CHANNEL_COUNT = "ch", KEY_SAMPLE_RATE = "sr" }
  -- MediaExtractor + decoder tiruan untuk uji pembersih dalam
  E.MediaExtractor = setmetatable({}, { __call = function()
    local i = 0
    local paket = 20
    return {
      setDataSource = function() end,
      getTrackCount = function() return 1 end,
      getTrackFormat = function()
        return {
          getString = function() return "audio/mp4a-latm" end,
          containsKey = function() return true end,
          getInteger = function(k) if k == "ch" then return 1 elseif k == "sr" then return 48000 end return 0 end,
          getLong = function() return 2000000 end,
        }
      end,
      selectTrack = function() end,
      readSampleData = function() i = i + 1; if i > paket then return -1 end return 4096 end,
      getSampleTime = function() return i * 1000 end,
      advance = function() end,
      release = function() end,
    }
  end })
  E.MediaCodec.createDecoderByType = function()
    local inEnd, eosOut, siapProduksi = false, false, 0
    local c = {}
    c.configure = function() end; c.start = function() end; c.stop = function() end; c.release = function() end
    c.dequeueInputBuffer = function() return 0 end
    c.getInputBuffer = function() return {} end
    c.queueInputBuffer = function(idx, off, n, pts, flags)
      if flags == 4 then inEnd = true else siapProduksi = siapProduksi + 1 end
    end
    c.dequeueOutputBuffer = function(info)
      if siapProduksi > 0 then siapProduksi = siapProduksi - 1; info.size = 4096; info.offset = 0; info.flags = 0; return 0 end
      if inEnd and not eosOut then eosOut = true; info.size = 0; info.flags = 4; return 0 end
      return -1
    end
    c.getOutputBuffer = function() return { position = function() end, get = function() end } end
    c.releaseOutputBuffer = function() end
    return c
  end
  E.MediaMuxer = setmetatable({ OutputFormat = { MUXER_OUTPUT_OGG = 4, MUXER_OUTPUT_MPEG_4 = 0 } },
    { __call = function(_, path)
      M.fs[path] = ""
      return { addTrack = function() return 0 end, start = function() end, stop = function() end,
        release = function() end, writeSampleData = function() end }
    end })
  E.MediaCodecInfo = { CodecProfileLevel = { AACObjectLC = 2 } }
  E.MediaScannerConnection = { scanFile = function() end }
  E.MediaPlayer = setmetatable({ OnCompletionListener = function(t) return t end }, { __call = function()
    local mp = {}
    mp.setDataSource = function() end
    mp.prepare = function() end
    mp.setOnCompletionListener = function(l) mp._l = l end
    mp.start = function() catat("Memutar hasil tes"); M.jadwal(7000, function() mp._l.onCompletion(mp) end) end
    mp.release = function() end
    return mp
  end })
  E.StrictMode = { getThreadPolicy = function() return "lama" end, setThreadPolicy = function() end }
  E.URL = function(u)
    return { openConnection = function()
      local isi = "x"
      if u:find("panduan.txt") then
        local f = io.open("plugin/panduan.txt"); isi = f:read("a"); f:close()
      elseif u:find("versi_plugin") then isi = M.versiPluginJauh or "3.2.3"
      elseif u:find("versi.txt") then isi = M.nomorPengolahJauh or "15"
      elseif u:find("pengolah.dex") then isi = string.rep("D", 15000) end
      local habis = false
      return {
        setConnectTimeout = function() end, setReadTimeout = function() end, setInstanceFollowRedirects = function() end,
        getResponseCode = function() return 200 end, disconnect = function() end,
        getInputStream = function() return { read = function(buf) if habis then return -1 end habis = true; M._unduh = isi; return #isi end, close = function() end } end,
      }
    end }
  end
  -- FileOutputStream untuk unduhan: tulis isi unduhan sebenarnya
  local fosAsli = E.FileOutputStream
  E.FileOutputStream = function(p, tambah)
    local s = fosAsli(p, tambah)
    local w = s.write
    s.write = function(a, off, n)
      if type(a) == "table" and a._byte and M._unduh and n == #M._unduh then M.fs[s._path] = M.fs[s._path] .. M._unduh; M._unduh = nil
      else w(a, off, n) end
    end
    return s
  end

  -- ---------------- DexClassLoader & pengolah tiruan ----------------
  E.DexClassLoader = function(path)
    M.jumlahLoader = M.jumlahLoader + 1
    catat("DexClassLoader baru ke-" .. M.jumlahLoader)
    return { loadClass = function(nama)
      if not nama:find("%.b%d+%.") then error("ClassNotFoundException " .. nama) end
      local id = M.jumlahLoader
      M.kelasTermuat[#M.kelasTermuat + 1] = nama
      return { newInstance = function()
        M.pengolahDibuat = M.pengolahDibuat + 1
        local p = {}
        p._loader = id
        p.atur = function(k, v) M.aturTerakhir = M.aturTerakhir or {}; M.aturTerakhir[k] = v end
        p.siapkan = function() end
        p.versi = function() return "3.15" end
        p.proses = function() end
        p.jadikanMono = function(b, n) return n // 2 end
        p.ambilMonitor = function() return 0 end
        p.kosongkanMonitor = function() end
        p.mulaiSelesai = function() end
        p.ambilSisa = function() return 0 end
        p.stat = function(k)
          if k == "detik" then return 10 end
          if k == "profil_n" then return 300 end
          if k == "profil_lantai_db" then return -58 end
          if k == "profil_rendah_db" then return -40 end
          if k == "profil_tengah_db" then return -44 end
          if k == "profil_tinggi_db" then return -60 end
          if k == "profil_suara_db" then return -24 end
          if k == "profil_ubah_db" then return 6 end
          return 1
        end
        p.rmsDb = function() return -50 end
        p.bandDb = function(buf, n, sr, ch, lo, hi)
          return ({ [20] = -45, [80] = -30, [1500] = -50, [160] = -20, [2000] = -40 })[lo] or -50
        end
        local function bufPend()
          local pend = 0
          return {
            masuk = function(d, n) pend = pend + n end,
            ambil = function(out, max) local g = math.min(pend, max); pend = pend - g; return g end,
            tersedia = function() return pend end,
            tutup = function() end,
          }
        end
        p.buatPembersih = function(sr, bising, deru, jelas, ratakan)
          M.pembersihDibuat = (M.pembersihDibuat or 0) + 1
          M.pembersihDeru = deru
          return bufPend()
        end
        p.buatLewat = function(sr)
          M.lewatDibuat = (M.lewatDibuat or 0) + 1
          return bufPend()
        end
        return p
      end }
    end }
  end

  -- ---------------- luajava ----------------
  local ttsTerakhir
  local TTS = setmetatable({ OnInitListener = function(t) return t end }, { __call = function(_, ctx, pendengar, mesin)
    local t = { _mesin = mesin or "bawaan", _sampai = 0 }
    M.ttsDibuat = (M.ttsDibuat or 0) + 1
    catat("TextToSpeech dibuat untuk " .. t._mesin)
    M.jadwal(M.lamaInitTTS or 800, function() pendengar.onInit(0) end)
    t.setSpeechRate = function(x) t._cepat = x end
    t.setPitch = function(x) t._nada = x end
    t.setLanguage = function() return 0 end
    t.setVoice = function(v) t._suara = v.getName() end
    t.setAudioAttributes = function() end
    t.speak = function(teks, mode, b, id)
      t._sampai = M.jam + #teks * 60
      M.ucapanTTS[#M.ucapanTTS + 1] = { teks = teks, mulai = M.jam, selesai = t._sampai, cepat = t._cepat, suara = t._suara }
      catat("TTS mengucapkan: " .. teks)
      return 0
    end
    t.isSpeaking = function() return M.jam < t._sampai end
    t.getEngines = function()
      return daftarJava({ { name = "com.google.android.tts", label = "Speech Services by Google" },
        { name = "com.samsung.SMT", label = "Samsung text-to-speech engine" } })
    end
    local suara = {}
    for i, n in ipairs({ "id-id-x-ide-local", "id-id-x-idc-network", "en-us-x-sfg-local" }) do
      suara[i] = { getName = function() return n end,
        getLocale = function() return { getLanguage = function() return n:sub(1, 2) == "id" and "id" or "en" end } end,
        isNetworkConnectionRequired = function() return n:find("network") ~= nil end }
    end
    t.getVoices = function()
      local i = 0
      return { iterator = function() return { hasNext = function() return i < #suara end, next = function() i = i + 1; return suara[i] end } end }
    end
    ttsTerakhir = t
    return t
  end })
  E.luajava = {
    bindClass = function(n)
      if n == "android.speech.tts.TextToSpeech" then return TTS end
      if n == "android.os.Bundle" then return function() return { putFloat = function() end } end end
      if n == "android.media.AudioAttributes$Builder" then
        return function() local b = {}; b.setUsage = function() return b end; b.setContentType = function() return b end; b.build = function() return "attr" end; return b end
      end
      if n == "android.os.StrictMode$ThreadPolicy$Builder" then
        return function() local b = {}; b.permitAll = function() return b end; b.build = function() return "izin" end; return b end
      end
      if n == "android.content.Intent" then
        return setmetatable({ ACTION_SENDTO = "sendto", EXTRA_SUBJECT = "s", EXTRA_TEXT = "t", FLAG_ACTIVITY_NEW_TASK = 1 },
          { __call = function() return { setData = function() end, putExtra = function() end, addFlags = function() end } end })
      end
      if n == "android.net.Uri" then return { parse = function(x) return x end } end
      if n == "android.media.audiofx.AudioEffect" then return E.AudioEffect end
      if n == "android.bluetooth.BluetoothStatusCodes" then return { FEATURE_SUPPORTED = 10 } end
      error("bindClass tidak dikenal: " .. n)
    end,
    astable = function(x) return x._arr or x end,
  }

  -- ---------------- service (Jieshuo) ----------------
  E.service = {
    asyncSpeak = function(t) M.ucapanJieshuo[#M.ucapanJieshuo + 1] = t; catat("Jieshuo mengucapkan: " .. t) end,
    getSystemService = function(n)
      if n == "audio" then return audioManager end
      if n == "power" then return powerManager end
      if n == "bluetooth" then return { getAdapter = function() return {
        isLe2MPhySupported = function() return true end,
        isLeCodedPhySupported = function() return true end,
        isLeExtendedAdvertisingSupported = function() return true end,
        isLePeriodicAdvertisingSupported = function() return true end,
        isLeAudioSupported = function() return 10 end,
        isLeAudioBroadcastSourceSupported = function() return 11 end,
        getBondedDevices = function() return { toArray = function() return { _arr = {} } end } end,
      } end } end
      if n == "battery" then return { getIntProperty = function() return 70 end } end
      if n == "location" then
        return { getLastKnownLocation = function(sumber)
          if not M.lokasi or sumber ~= "fused" then return nil end
          local l = M.lokasi
          return { getTime = function() return M.jam end, getLatitude = function() return l[1] end, getLongitude = function() return l[2] end }
        end }
      end
      return { hasVibrator = function() return true end, vibrate = function() catat("Getar") end }
    end,
    getFilesDir = function() return File("/data/jieshuo/files") end,
    getCodeCacheDir = function() return File("/data/jieshuo/code_cache") end,
    getClassLoader = function() return "induk" end,
    getPackageName = function() return "com.nirenr.talkman" end,
    getPackageManager = function() return { getPackageInfo = function() return { versionName = "20261008" } end,
      hasSystemFeature = function(f) return f == "android.hardware.audio.low_latency" end } end,
    checkSelfPermission = function(izin)
      if izin:find("LOCATION") and M.tanpaIzinLokasi then return -1 end
      return 0
    end,
    playSoundGestureBegin = function() M.bunyi[#M.bunyi + 1] = { "mulai", M.jam }; catat("Bunyi tanda mulai") end,
    playSoundGestureEnd = function() catat("Bunyi tanda selesai") end,
    shareFile = function(p) M.dibagikan = p end, click = function() end, startActivity = function() catat("Aplikasi email dibuka") end,
  }
  E.import = function() end
  E.require = function() end
  E.this = nil
  E.node = nil
  return E
end
M.lingkungan = lingkungan
return M
