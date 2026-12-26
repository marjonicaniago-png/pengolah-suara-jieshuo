package bangjoni.suara;

/**
 * Pengolah suara untuk Perekam Suara Jieshuo versi 3.0.
 * Buatan Bang Joni. Kritik dan saran: marjoni.rizki@gmail.com
 * Nama paketnya diubah otomatis per nomor rilis (bangjoni.suara.bNOMOR).
 *
 * Urutan pengolahan tiap sampel:
 * penyaring dengung -> bass -> treble -> penghilang bising cerdas
 * -> pengurang desis -> keseimbangan kiri-kanan -> penyamaan volume
 * -> penguat digital -> pembatas (anti pecah) -> fade masuk -> tunda (untuk fade keluar)
 *
 * Cara pakai dari Lua:
 *   p = kelas.newInstance()
 *   p.atur("sr", 48000) ... p.siapkan()
 *   p.proses(buf, n)          -- mengolah data PCM 16 bit di tempat
 *   p.mulaiSelesai()          -- saat berhenti
 *   n = p.ambilSisa(buf, max) -- ambil ekor rekaman (dengan fade keluar) sampai 0
 */
public class Pengolah {

    public static final String VERSI = "3.15";

    // ---------------- Pengaturan ----------------
    private int sr = 48000;
    private int ch = 1;
    private int bising = 0;     // 0 mati, 1 ringan, 2 sedang, 3 kuat
    private int dengung = 0;    // 0 mati, 1 ringan, 2 kuat
    private double bassDb = 0;
    private double trebleDb = 0;
    private int desis = 0;      // 0 mati, 1 ringan, 2 kuat
    private double imbangDb = 0; // positif = kanan lebih keras
    private boolean ratakan = false;
    private double penguatDb = 0;
    private boolean fade = true;
    private int kunci = 0;       // pengunci suara dekat: 0 mati, 1 jauh, 2 sedang, 3 dekat, 4 otomatis
    private int kunciKuat = 1;   // kekuatan pengunci: 1 halus, 2 sedang, 3 kuat
    private boolean duaMik = false; // mode dua mikrofon (percobaan, butuh stereo)
    private boolean monitor = false; // dengar langsung lewat earphone
    private double kunciDbManual = Double.NaN; // batas pengunci hasil kalibrasi
    private int jarak = 0;          // jarak suara masuk: 0 longgar, 1 sedang, 2 dekat, 3 sangat dekat
    private boolean suaraOrang = false; // utamakan suara manusia

    // ---------------- Keadaan ----------------
    private Biquad[] fDengung, fDengung2, fBass, fTreble, fDesis, fJelasCut, fJelasBoost;
    private int jelas = 0;    // kejernihan suara: 0 mati, 1 sedang, 2 kuat
    private PenghilangBising[] nr;
    private double[] dsEnvS, dsEnvF, dsGain;
    private double dsAtt, dsRel, dsMin;
    private double gainKiri = 1, gainKanan = 1;
    private double lvEnv = 1e-9, lvGainDb = 0, lvGain = 1, lvA, lvAtt16, lvRel16;
    private double penguat = 1;
    private double limGain = 1, limRel;
    private long keluarFrame = 0;
    private int fadeMasukFrame = 1;
    private double[] tunda;
    private int tundaLen = 0, tundaPos = 0, sisaIdx = -1;
    private double[] y;
    private DuaMik dm;
    private double gEnv = 0, gGain = 1, gThr, gLantai, gAtt, gRel, gBuka, gTutup;
    private int gHold = 0, gHoldFrame;
    private double gLantaiAuto = -1, gBelajar = 0, gNaik, gMargin;
    private long gBelajarFrame;
    private boolean gAktif = false, gAuto = false; // gerbang aktif, dan mode belajar sendiri
    private double gJarak = 1;      // pengali ambang gerbang dari setelan jarak
    // Utamakan suara manusia: bandingkan tenaga pita suara dengan pita penuh
    private Biquad[] voHp, voLp;
    private double[] voVb, voFb;
    private double voG = 1;
    // Profil bunyi untuk catatan: ukur bising (bingkai sunyi) dan suara (bingkai keras)
    private Biquad profLo, profHi, profMidHp, profMidLp;
    private double profFloor = 1e-6;
    private double profLoQ = 0, profMidQ = 0, profHiQ = 0, profNQ = 0;
    private double profSumL = 0, profNL = 0;
    private double profQe = 0, profQe2 = 0; // untuk ukur "berubah" vs "tetap"
    // Statistik untuk laporan
    private long bebanNs = 0, frameTotal = 0, frameTutup = 0;
    private short[] monRing;
    private int monLen = 0;
    private long monTulis = 0, monBaca = 0;

    public String versi() {
        return VERSI;
    }

    public void atur(String kunci, double nilai) {
        if ("sr".equals(kunci)) sr = (int) nilai;
        else if ("ch".equals(kunci)) ch = (int) nilai;
        else if ("bising".equals(kunci)) bising = (int) nilai;
        else if ("dengung".equals(kunci)) dengung = (int) nilai;
        else if ("jelas".equals(kunci)) jelas = (int) nilai;
        else if ("bass".equals(kunci)) bassDb = nilai;
        else if ("treble".equals(kunci)) trebleDb = nilai;
        else if ("desis".equals(kunci)) desis = (int) nilai;
        else if ("imbang".equals(kunci)) imbangDb = nilai;
        else if ("ratakan".equals(kunci)) ratakan = nilai != 0;
        else if ("penguat".equals(kunci)) penguatDb = nilai;
        else if ("fade".equals(kunci)) fade = nilai != 0;
        else if ("kunci".equals(kunci)) this.kunci = (int) nilai;
        else if ("duamik".equals(kunci)) duaMik = nilai != 0;
        else if ("monitor".equals(kunci)) monitor = nilai != 0;
        else if ("kunciDb".equals(kunci)) kunciDbManual = nilai;
        else if ("kunciKuat".equals(kunci)) kunciKuat = (int) nilai;
        else if ("jarak".equals(kunci)) jarak = (int) nilai;
        else if ("suaraorang".equals(kunci)) suaraOrang = nilai != 0;
    }

    public void siapkan() {
        if (ch < 1) ch = 1;
        if (ch > 2) ch = 2;
        fDengung = null;
        fDengung2 = null;
        fJelasCut = null;
        fJelasBoost = null;
        fBass = null;
        fTreble = null;
        fDesis = null;
        nr = null;
        if (dengung > 0) {
            fDengung = new Biquad[ch];
            double f = dengung == 1 ? 80 : 110;
            for (int c = 0; c < ch; c++) fDengung[c] = Biquad.highPass(sr, f, 0.707);
            if (dengung == 2) {
                // Pemotong gemuruh jalan lebih dalam dan curam (24 dB per oktaf)
                fDengung2 = new Biquad[ch];
                for (int c = 0; c < ch; c++) fDengung2[c] = Biquad.highPass(sr, 110, 0.707);
            }
        }
        if (jelas > 0) {
            // Penjernih: kurangi ngebas di 300 Hz, naikkan bagian jelas di 3 kHz
            double cutDb = jelas == 1 ? -3 : -5;
            double boostDb = jelas == 1 ? 4 : 6;
            fJelasCut = new Biquad[ch];
            fJelasBoost = new Biquad[ch];
            for (int c = 0; c < ch; c++) {
                fJelasCut[c] = Biquad.peaking(sr, 300, 1.0, cutDb);
                fJelasBoost[c] = Biquad.peaking(sr, 3000, 0.9, boostDb);
            }
        }
        if (Math.abs(bassDb) > 0.01) {
            fBass = new Biquad[ch];
            for (int c = 0; c < ch; c++) fBass[c] = Biquad.lowShelf(sr, 150, bassDb);
        }
        if (Math.abs(trebleDb) > 0.01) {
            fTreble = new Biquad[ch];
            for (int c = 0; c < ch; c++) fTreble[c] = Biquad.highShelf(sr, 4500, trebleDb);
        }
        if (bising > 0) {
            nr = new PenghilangBising[ch];
            for (int c = 0; c < ch; c++) nr[c] = new PenghilangBising(sr, bising);
        }
        if (desis > 0) {
            fDesis = new Biquad[ch];
            dsEnvS = new double[ch];
            dsEnvF = new double[ch];
            dsGain = new double[ch];
            for (int c = 0; c < ch; c++) {
                fDesis[c] = Biquad.highPass(sr, 5500, 0.707);
                dsGain[c] = 1;
            }
            dsAtt = 1 - Math.exp(-1.0 / (0.001 * sr));
            dsRel = 1 - Math.exp(-1.0 / (0.060 * sr));
            dsMin = desis == 1 ? 0.5 : 0.25;
        }
        dm = (duaMik && ch == 2) ? new DuaMik() : null;
        // Gerbang aktif kalau pengunci dipilih, atau kalau jarak suara masuk diketatkan.
        gAktif = kunci > 0 || jarak > 0;
        // Belajar bising sendiri kalau pengunci otomatis, atau jarak dipakai tanpa pengunci.
        gAuto = kunci == 4 || (kunci == 0 && jarak > 0);
        if (gAktif) {
            double db = kunci == 1 ? -50 : (kunci == 3 ? -34 : -42);
            if (!Double.isNaN(kunciDbManual) && kunci != 4 && kunci != 0) db = kunciDbManual;
            // Mode dua mikrofon sudah meredam suara jauh: pengunci dilonggarkan 6 dB
            if (duaMik && ch == 2) db -= 6;
            gThr = Math.pow(10, db / 10.0);
            double redam;
            if (kunci > 0) redam = kunciKuat <= 1 ? -10 : (kunciKuat == 2 ? -18 : -25);
            else redam = jarak >= 3 ? -25 : (jarak == 2 ? -20 : -15);
            gLantai = Math.pow(10, redam / 20.0);
            // Setelan jarak: makin ketat, ambang gerbang makin tinggi (suara harus makin dekat/keras)
            double jarakDb = jarak == 1 ? 5 : (jarak == 2 ? 10 : (jarak == 3 ? 15 : 0));
            gJarak = Math.pow(10, jarakDb / 10.0);
            // Pengunci otomatis: belajar bising 2 detik pertama, lalu terus menyesuaikan
            gLantaiAuto = -1;
            gBelajar = 0;
            gBelajarFrame = (long) (2.0 * sr);
            gMargin = Math.pow(10, ((duaMik && ch == 2) ? 6 : 10) / 10.0);
            gNaik = Math.pow(10, 0.3 / 10.0 / (sr / 16.0)); // naik 0,3 dB per detik
            gAtt = 1 - Math.exp(-1.0 / (0.020 * sr));
            gRel = gAtt;
            gBuka = 1 - Math.exp(-1.0 / (0.002 * sr));
            gTutup = 1 - Math.exp(-1.0 / (0.080 * sr));
            gHoldFrame = (int) (0.4 * sr);
            gEnv = 0;
            gGain = 1;
            gHold = 0;
        }
        // Utamakan suara manusia: siapkan pita suara 150..3400 Hz untuk tiap saluran
        if (suaraOrang) {
            voHp = new Biquad[ch];
            voLp = new Biquad[ch];
            voVb = new double[ch];
            voFb = new double[ch];
            for (int c = 0; c < ch; c++) {
                voHp[c] = Biquad.highPass(sr, 150, 0.707);
                voLp[c] = Biquad.lowPass(sr, 3400, 0.707);
                voVb[c] = 0;
                voFb[c] = 0;
            }
            voG = 1;
        } else {
            voHp = null;
            voLp = null;
        }
        bebanNs = 0;
        frameTotal = 0;
        frameTutup = 0;
        monLen = monitor ? sr : 0;
        monRing = monitor ? new short[monLen * ch] : null;
        monTulis = 0;
        monBaca = 0;
        gainKiri = 1;
        gainKanan = 1;
        if (ch == 2) {
            if (imbangDb > 0) gainKiri = Math.pow(10, -imbangDb / 20.0);
            if (imbangDb < 0) gainKanan = Math.pow(10, imbangDb / 20.0);
        }
        // Profil bunyi: pemilah pita rendah/tengah/tinggi untuk mengenali jenis bunyi
        profLo = Biquad.lowPass(sr, 250, 0.707);
        profHi = Biquad.highPass(sr, 3400, 0.707);
        profMidHp = Biquad.highPass(sr, 250, 0.707);
        profMidLp = Biquad.lowPass(sr, 3400, 0.707);
        profFloor = 1e-6;
        profLoQ = 0; profMidQ = 0; profHiQ = 0; profNQ = 0;
        profSumL = 0; profNL = 0; profQe = 0; profQe2 = 0;
        lvA = 1 - Math.exp(-1.0 / (0.050 * sr));
        lvAtt16 = 1 - Math.exp(-16.0 / (0.010 * sr));
        lvRel16 = 1 - Math.exp(-16.0 / (1.000 * sr));
        lvEnv = 1e-9;
        lvGainDb = 0;
        lvGain = 1;
        penguat = Math.pow(10, penguatDb / 20.0);
        limGain = 1;
        limRel = 1 - Math.exp(-1.0 / (0.100 * sr));
        keluarFrame = 0;
        fadeMasukFrame = fade ? (int) (0.3 * sr) : 1;
        tundaLen = fade ? (int) (0.3 * sr) : 0;
        tunda = tundaLen > 0 ? new double[tundaLen * ch] : null;
        tundaPos = 0;
        sisaIdx = -1;
        y = new double[ch];
    }

    /** Mengolah data PCM 16 bit little endian di tempat. n = jumlah byte. */
    public void proses(byte[] data, int n) {
        if (y == null) siapkan();
        long mulaiNs = System.nanoTime();
        int frames = n / (2 * ch);
        int idx = 0;
        for (int f = 0; f < frames; f++) {
            double puncak = 0;
            double energi = 0;
            double xRaw0 = 0;
            for (int c = 0; c < ch; c++) {
                int p = idx + 2 * c;
                double x = (short) ((data[p] & 0xFF) | (data[p + 1] << 8)) / 32768.0;
                if (c == 0) xRaw0 = x; // simpan masukan mentah untuk profil bunyi
                if (fDengung != null) x = fDengung[c].proses(x);
                if (fDengung2 != null) x = fDengung2[c].proses(x);
                y[c] = x;
            }
            // Profil bunyi dari masukan mentah: pilah bingkai sunyi (bising) vs keras (suara)
            {
                double lo = profLo.proses(xRaw0), hi = profHi.proses(xRaw0);
                double mid = profMidLp.proses(profMidHp.proses(xRaw0));
                double eLo = lo * lo, eHi = hi * hi, eMid = mid * mid, eTot = xRaw0 * xRaw0;
                // lantai bising: pengikut minimum yang naik perlahan
                if (eTot < profFloor) profFloor += 0.01 * (eTot - profFloor);
                else profFloor *= 1.0000115; // naik ~0,3 dB/detik di 48k
                if (profFloor < 1e-9) profFloor = 1e-9;
                if (eTot < profFloor * 4) {            // bingkai sunyi: ini bising
                    profLoQ += eLo; profMidQ += eMid; profHiQ += eHi; profNQ++;
                    profQe += eTot; profQe2 += eTot * eTot;
                } else if (eTot > profFloor * 32) {    // bingkai keras: ini suara
                    profSumL += eTot; profNL++;
                }
            }
            if (dm != null) {
                double m = dm.proses(y[0], y[1]);
                y[0] = m;
                y[1] = m;
            }
            // Mode dua mikrofon: kedua saluran sudah sama, cukup olah satu
            int chP = dm != null ? 1 : ch;
            for (int c = 0; c < chP; c++) {
                double x = y[c];
                if (fBass != null) x = fBass[c].proses(x);
                if (fTreble != null) x = fTreble[c].proses(x);
                if (fJelasCut != null) { x = fJelasCut[c].proses(x); x = fJelasBoost[c].proses(x); }
                if (nr != null) x = nr[c].proses(x);
                if (fDesis != null) {
                    double s = fDesis[c].proses(x);
                    double as = Math.abs(s), af = Math.abs(x);
                    dsEnvS[c] += (as > dsEnvS[c] ? dsAtt : dsRel) * (as - dsEnvS[c]);
                    dsEnvF[c] += (af > dsEnvF[c] ? dsAtt : dsRel) * (af - dsEnvF[c]);
                    double target = 1;
                    if (dsEnvS[c] > 0.01 && dsEnvS[c] > 0.5 * dsEnvF[c]) {
                        target = 0.5 * dsEnvF[c] / dsEnvS[c];
                    }
                    if (target < dsMin) target = dsMin;
                    dsGain[c] += (target < dsGain[c] ? 0.2 : 0.002) * (target - dsGain[c]);
                    x = x - s * (1 - dsGain[c]);
                }
                y[c] = x;
            }
            if (chP < ch) y[1] = y[0];

            // Pengunci suara dekat / jarak suara masuk: suara pelan (jauh) diredam
            if (gAktif) {
                double m = 0;
                for (int c = 0; c < ch; c++) m = Math.max(m, y[c] * y[c]);
                gEnv += (m > gEnv ? gAtt : gRel) * (m - gEnv);
                if (gAuto) {
                    if (frameTotal + f < gBelajarFrame) {
                        gBelajar += gEnv;
                        gLantaiAuto = gBelajar / (frameTotal + f + 1);
                    } else if (((frameTotal + f) & 15) == 0) {
                        if (gEnv < gLantaiAuto) gLantaiAuto += 0.05 * (gEnv - gLantaiAuto);
                        else gLantaiAuto *= gNaik;
                    }
                    double batas = gLantaiAuto * gMargin;
                    if (batas < 1e-6) batas = 1e-6;   // -60 dB
                    if (batas > 1e-3) batas = 1e-3;   // -30 dB
                    gThr = batas;
                }
                // Setelan jarak mengetatkan ambang: suara harus lebih dekat/keras untuk masuk
                boolean buka = gEnv > gThr * gJarak;
                if (buka) gHold = gHoldFrame;
                else if (gHold > 0) gHold--;
                double target = (buka || gHold > 0) ? 1 : gLantai;
                gGain += (target > gGain ? gBuka : gTutup) * (target - gGain);
                if (target < 1) frameTutup++;
                for (int c = 0; c < ch; c++) y[c] *= gGain;
            }

            // Utamakan suara manusia: redam lembut bingkai yang didominasi non-suara
            if (voHp != null) {
                double vb = 0, fb = 0;
                for (int c = 0; c < ch; c++) {
                    double full = y[c];
                    double band = voLp[c].proses(voHp[c].proses(full));
                    voVb[c] = voVb[c] * 0.999 + band * band * 0.001;
                    voFb[c] = voFb[c] * 0.999 + full * full * 0.001;
                    vb += voVb[c];
                    fb += voFb[c];
                }
                double ratio = vb / (fb + 1e-12);
                double want = (ratio - 0.15) / (0.55 - 0.15);
                if (want < 0) want = 0; else if (want > 1) want = 1;
                want = 0.4 + 0.6 * want; // paling dalam -8 dB, jangan sampai merusak suara
                voG += (want < voG ? 0.0008 : 0.0003) * (want - voG);
                for (int c = 0; c < ch; c++) y[c] *= voG;
            }

            for (int c = 0; c < ch; c++) {
                if (ch == 2 && dm == null) y[c] *= (c == 0 ? gainKiri : gainKanan);
                energi = Math.max(energi, y[c] * y[c]);
            }

            double g = penguat;
            if (ratakan) {
                lvEnv += lvA * (energi - lvEnv);
                if ((keluarFrame & 15) == 0) {
                    double levelDb = 10 * Math.log10(lvEnv + 1e-12);
                    double mau = lvGainDb;
                    if (levelDb > -50) {
                        mau = -20 - levelDb;
                        if (mau > 12) mau = 12;
                        if (mau < -12) mau = -12;
                    }
                    lvGainDb += (mau < lvGainDb ? lvAtt16 : lvRel16) * (mau - lvGainDb);
                    lvGain = Math.pow(10, lvGainDb / 20.0);
                }
                g *= lvGain;
            }

            for (int c = 0; c < ch; c++) {
                y[c] *= g;
                double a = Math.abs(y[c]);
                if (a > puncak) puncak = a;
            }
            if (puncak * limGain > 0.944) {
                limGain = 0.944 / puncak;
            } else {
                limGain += (1 - limGain) * limRel;
            }
            double fm = 1;
            if (fade && keluarFrame < fadeMasukFrame) fm = (double) keluarFrame / fadeMasukFrame;
            keluarFrame++;

            for (int c = 0; c < ch; c++) {
                double v = y[c] * limGain * fm;
                if (monRing != null) {
                    int sv = (int) Math.round(v * 32767.0);
                    if (sv > 32767) sv = 32767;
                    if (sv < -32768) sv = -32768;
                    monRing[(int) (monTulis % monLen) * ch + c] = (short) sv;
                }
                if (tunda != null) {
                    int t = tundaPos * ch + c;
                    double lama = tunda[t];
                    tunda[t] = v;
                    v = lama;
                }
                tulis(data, idx + 2 * c, v);
            }
            if (tunda != null) {
                tundaPos++;
                if (tundaPos >= tundaLen) tundaPos = 0;
            }
            if (monRing != null) monTulis++;
            idx += 2 * ch;
        }
        frameTotal += frames;
        bebanNs += System.nanoTime() - mulaiNs;
    }

    /** Membuat pembersih dalam (penghilang bising offline) untuk hasil rapi.
     *  deru: 0 tidak ada, 1 ringan, 2 kuat — seberapa keras nada rendah (deru mesin) dibuang.
     *  jelas: 0 mati, 1 sedang, 2 kuat — olahan kejelasan mik jepit (potong boomy + angkat presence + tahan nada atas).
     *  ratakan: 0/1 — ratakan volume lembut. */
    public PembersihDalam buatPembersih(int srp, int bising, int deru, int jelas, int ratakan) {
        double a, l;
        if (bising <= 0) { a = 1.1; l = 0.28; }
        else if (bising == 1) { a = 1.3; l = 0.20; }
        else if (bising == 2) { a = 1.6; l = 0.12; }
        else { a = 2.0; l = 0.07; }
        return new PembersihDalam(srp, a, l, deru, jelas, ratakan);
    }

    /** Buffer salin langsung (tanpa olah), untuk transcode Opus ke M4A saat berbagi. */
    public PembersihDalam buatLewat(int srp) {
        PembersihDalam p = new PembersihDalam(srp, 1.1, 0.28, 0, 0, 0);
        p.lewat = true;
        return p;
    }

    /** Mengubah data stereo menjadi mono di tempat. Mengembalikan jumlah byte baru. */
    public int jadikanMono(byte[] d, int n) {
        int frames = n / 4;
        for (int f = 0; f < frames; f++) {
            int a = (short) ((d[4 * f] & 0xFF) | (d[4 * f + 1] << 8));
            int b = (short) ((d[4 * f + 2] & 0xFF) | (d[4 * f + 3] << 8));
            int m = (a + b) / 2;
            d[2 * f] = (byte) m;
            d[2 * f + 1] = (byte) (m >> 8);
        }
        return frames * 2;
    }

    /** Mengambil suara hasil olahan untuk dengar langsung (tanpa tunda fade). */
    public int ambilMonitor(byte[] keluar, int max) {
        if (monRing == null) return 0;
        long ada = monTulis - monBaca;
        if (ada > monLen) {
            monBaca = monTulis - monLen / 4;
            ada = monTulis - monBaca;
        }
        int jumlah = (int) Math.min(ada, max / (2 * ch));
        int o = 0;
        for (int i = 0; i < jumlah; i++) {
            int pos = (int) (monBaca % monLen) * ch;
            for (int c = 0; c < ch; c++) {
                short v = monRing[pos + c];
                keluar[o] = (byte) v;
                keluar[o + 1] = (byte) (v >> 8);
                o += 2;
            }
            monBaca++;
        }
        return o;
    }

    /** Membuang suara dengar langsung yang menumpuk (misalnya setelah jeda). */
    public void kosongkanMonitor() {
        monBaca = monTulis;
    }

    // ---------------- Alat ukur untuk laporan ----------------

    /** Statistik: beban_ms, detik, tutup_persen, bising_db */
    public double stat(String nama) {
        if ("beban_ms".equals(nama)) return bebanNs / 1e6;
        if ("detik".equals(nama)) return (double) frameTotal / sr;
        if ("tutup_persen".equals(nama)) return frameTotal == 0 ? 0 : 100.0 * frameTutup / frameTotal;
        if ("frame_total".equals(nama)) return frameTotal;
        if ("frame_tutup".equals(nama)) return frameTutup;
        if ("batas_db".equals(nama)) return 10 * Math.log10(gThr + 1e-20);
        if ("bising_db".equals(nama)) {
            if (nr == null) return 0;
            double t = 0;
            for (PenghilangBising b : nr) t += b.rataDb();
            return t / nr.length;
        }
        // Profil bunyi (dari masukan mentah)
        if ("profil_lantai_db".equals(nama)) return 10 * Math.log10(profFloor + 1e-20);
        if ("profil_n".equals(nama)) return profNQ;
        if ("profil_rendah_db".equals(nama)) return profNQ == 0 ? -120 : 10 * Math.log10(profLoQ / profNQ + 1e-20);
        if ("profil_tengah_db".equals(nama)) return profNQ == 0 ? -120 : 10 * Math.log10(profMidQ / profNQ + 1e-20);
        if ("profil_tinggi_db".equals(nama)) return profNQ == 0 ? -120 : 10 * Math.log10(profHiQ / profNQ + 1e-20);
        if ("profil_suara_db".equals(nama)) return profNL == 0 ? -120 : 10 * Math.log10(profSumL / profNL + 1e-20);
        if ("profil_ubah_db".equals(nama)) {
            if (profNQ < 2) return 0;
            double mean = profQe / profNQ;
            if (mean < 1e-20) return 0;
            double var = profQe2 / profNQ - mean * mean;
            if (var < 0) var = 0;
            double sd = Math.sqrt(var);
            // 0 dB = sangat tetap; makin besar = makin berubah-ubah (terbatas)
            return 10 * Math.log10(1 + sd / mean);
        }
        return 0;
    }

    /** Tingkat suara rata-rata (RMS) dalam dB. */
    public double rmsDb(byte[] d, int n) {
        double t = 0;
        int k = 0;
        for (int i = 0; i + 1 < n; i += 2) {
            double v = (short) ((d[i] & 0xFF) | (d[i + 1] << 8));
            t += v * v;
            k++;
        }
        if (k == 0) return -120;
        return 10 * Math.log10(t / k / (32768.0 * 32768.0) + 1e-12);
    }

    /** Persentase sampel stereo yang kiri dan kanannya persis sama (100 = stereo palsu). */
    public double kembar(byte[] d, int n) {
        int sama = 0, total = 0;
        for (int i = 0; i + 3 < n; i += 4) {
            if (d[i] == d[i + 2] && d[i + 1] == d[i + 3]) sama++;
            total++;
        }
        return total == 0 ? 0 : 100.0 * sama / total;
    }

    /** Selisih kekerasan kiri dibanding kanan, dalam dB. */
    public double selisihDb(byte[] d, int n) {
        double l = 0, r = 0;
        for (int i = 0; i + 3 < n; i += 4) {
            double a = (short) ((d[i] & 0xFF) | (d[i + 1] << 8));
            double b = (short) ((d[i + 2] & 0xFF) | (d[i + 3] << 8));
            l += a * a;
            r += b * b;
        }
        return 10 * Math.log10((l + 1) / (r + 1));
    }

    /** Dipanggil sekali saat rekaman dihentikan. */
    public void mulaiSelesai() {
        sisaIdx = 0;
    }

    /** Mengambil ekor rekaman (dengan fade keluar). Mengembalikan jumlah byte, 0 jika habis. */
    public int ambilSisa(byte[] keluar, int max) {
        if (tunda == null || sisaIdx < 0 || sisaIdx >= tundaLen) return 0;
        int bisa = max / (2 * ch);
        int sisa = tundaLen - sisaIdx;
        int jumlah = Math.min(bisa, sisa);
        int o = 0;
        for (int i = 0; i < jumlah; i++) {
            int pos = (tundaPos + sisaIdx) % tundaLen;
            double fk = 1.0 - (double) sisaIdx / tundaLen;
            for (int c = 0; c < ch; c++) {
                tulis(keluar, o, tunda[pos * ch + c] * fk);
                o += 2;
            }
            sisaIdx++;
        }
        return o;
    }

    private static void tulis(byte[] d, int p, double v) {
        if (Double.isNaN(v) || Double.isInfinite(v)) v = 0;
        int s = (int) Math.round(v * 32767.0);
        if (s > 32767) s = 32767;
        if (s < -32768) s = -32768;
        d[p] = (byte) s;
        d[p + 1] = (byte) (s >> 8);
    }

    // =====================================================
    // Filter biquad (rumus RBJ Audio EQ Cookbook)
    // =====================================================
    // Tingkat energi (dB) pada pita frekuensi lo..hi, untuk kalibrasi pintar.
    public double bandDb(byte[] buf, int n, int srp, int chp, double lo, double hi) {
        int frames = n / (2 * chp);
        if (frames < 2) return -120;
        Biquad h1 = Biquad.highPass(srp, lo, 0.707), h2 = Biquad.highPass(srp, lo, 0.707);
        Biquad l1 = Biquad.lowPass(srp, hi, 0.707), l2 = Biquad.lowPass(srp, hi, 0.707);
        double sum = 0; int idx = 0;
        for (int f = 0; f < frames; f++) {
            double x = 0;
            for (int c = 0; c < chp; c++) {
                int p = idx + 2 * c;
                x += (short) ((buf[p] & 0xFF) | (buf[p + 1] << 8)) / 32768.0;
            }
            x /= chp;
            x = h1.proses(x); x = h2.proses(x); x = l1.proses(x); x = l2.proses(x);
            sum += x * x;
            idx += 2 * chp;
        }
        return 10 * Math.log10(sum / frames + 1e-20);
    }

    static final class Biquad {
        double b0, b1, b2, a1, a2, x1, x2, y1, y2;

        double proses(double x) {
            double v = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
            if (Math.abs(v) < 1e-25) v = 0;
            x2 = x1;
            x1 = x;
            y2 = y1;
            y1 = v;
            return v;
        }

        static Biquad dari(double b0, double b1, double b2, double a0, double a1, double a2) {
            Biquad q = new Biquad();
            q.b0 = b0 / a0;
            q.b1 = b1 / a0;
            q.b2 = b2 / a0;
            q.a1 = a1 / a0;
            q.a2 = a2 / a0;
            return q;
        }

        static Biquad highPass(double fs, double f, double qf) {
            double w = 2 * Math.PI * f / fs, cs = Math.cos(w), al = Math.sin(w) / (2 * qf);
            return dari((1 + cs) / 2, -(1 + cs), (1 + cs) / 2, 1 + al, -2 * cs, 1 - al);
        }

        static Biquad lowShelf(double fs, double f, double db) {
            double A = Math.pow(10, db / 40.0), w = 2 * Math.PI * f / fs;
            double cs = Math.cos(w), sn = Math.sin(w);
            double al = sn / 2 * Math.sqrt(2), sa = 2 * Math.sqrt(A) * al;
            return dari(A * ((A + 1) - (A - 1) * cs + sa),
                    2 * A * ((A - 1) - (A + 1) * cs),
                    A * ((A + 1) - (A - 1) * cs - sa),
                    (A + 1) + (A - 1) * cs + sa,
                    -2 * ((A - 1) + (A + 1) * cs),
                    (A + 1) + (A - 1) * cs - sa);
        }

        static Biquad lowPass(double fs, double f, double qf) {
            double w = 2 * Math.PI * f / fs, cs = Math.cos(w), al = Math.sin(w) / (2 * qf);
            return dari((1 - cs) / 2, 1 - cs, (1 - cs) / 2, 1 + al, -2 * cs, 1 - al);
        }

        static Biquad peaking(double fs, double f, double qf, double db) {
            double A = Math.pow(10, db / 40.0), w = 2 * Math.PI * f / fs;
            double cs = Math.cos(w), al = Math.sin(w) / (2 * qf);
            return dari(1 + al * A, -2 * cs, 1 - al * A, 1 + al / A, -2 * cs, 1 - al / A);
        }

        static Biquad highShelf(double fs, double f, double db) {
            double A = Math.pow(10, db / 40.0), w = 2 * Math.PI * f / fs;
            double cs = Math.cos(w), sn = Math.sin(w);
            double al = sn / 2 * Math.sqrt(2), sa = 2 * Math.sqrt(A) * al;
            return dari(A * ((A + 1) + (A - 1) * cs + sa),
                    -2 * A * ((A - 1) + (A + 1) * cs),
                    A * ((A + 1) + (A - 1) * cs - sa),
                    (A + 1) - (A - 1) * cs + sa,
                    2 * ((A - 1) - (A + 1) * cs),
                    (A + 1) - (A - 1) * cs - sa);
        }
    }

    // =====================================================
    // Penghilang bising cerdas (pengurangan spektral)
    // Belajar dari bising 1,5 detik pertama, lalu terus menyesuaikan.
    // =====================================================
    static final class PenghilangBising {
        static final int N = 1024, H = 512, B = N / 2 + 1;
        final double[] win = new double[N];
        final double[] inBuf = new double[N], ola = new double[N], outBuf = new double[H];
        final double[] re = new double[N], im = new double[N];
        final double[] ps = new double[B], noise = new double[B], gPrev = new double[B], g = new double[B];
        final FFT fft = new FFT(N);
        final double alpha, lantai;
        final int belajar;
        int pos = 0;
        long frame = 0;
        double jumlahDb = 0;
        long jumlahBingkai = 0;

        double rataDb() {
            return jumlahBingkai == 0 ? 0 : jumlahDb / jumlahBingkai;
        }

        PenghilangBising(int sr, int kuat) {
            for (int i = 0; i < N; i++) win[i] = Math.sqrt(0.5 * (1 - Math.cos(2 * Math.PI * i / N)));
            for (int k = 0; k < B; k++) gPrev[k] = 1;
            if (kuat <= 1) {
                alpha = 1.5;
                lantai = 0.35;
            } else if (kuat == 2) {
                alpha = 2.0;
                lantai = 0.2;
            } else {
                alpha = 3.0;
                lantai = 0.1;
            }
            belajar = (int) (1.5 * sr / H);
        }

        double proses(double x) {
            inBuf[N - H + pos] = x;
            double v = outBuf[pos];
            pos++;
            if (pos == H) {
                bingkai();
                pos = 0;
            }
            return v;
        }

        void bingkai() {
            for (int i = 0; i < N; i++) {
                re[i] = inBuf[i] * win[i];
                im[i] = 0;
            }
            fft.ubah(re, im, false);
            for (int k = 0; k < B; k++) {
                double P = re[k] * re[k] + im[k] * im[k];
                ps[k] = frame == 0 ? P : 0.7 * ps[k] + 0.3 * P;
                if (frame < belajar) {
                    noise[k] = frame == 0 ? ps[k] : noise[k] + (ps[k] - noise[k]) / (frame + 1);
                } else if (ps[k] < noise[k]) {
                    noise[k] = 0.85 * noise[k] + 0.15 * ps[k];
                } else {
                    noise[k] *= 1.0015;
                }
                double gg = 1 - alpha * noise[k] / (ps[k] + 1e-20);
                gg = gg <= 0 ? 0 : Math.sqrt(gg);
                if (gg < lantai) gg = lantai;
                gg = gg > gPrev[k] ? 0.5 * gPrev[k] + 0.5 * gg : 0.75 * gPrev[k] + 0.25 * gg;
                gPrev[k] = gg;
            }
            double rata = 0;
            for (int k = 0; k < B; k++) {
                double a = gPrev[k > 0 ? k - 1 : k], b = gPrev[k], c = gPrev[k < B - 1 ? k + 1 : k];
                g[k] = (a + 2 * b + c) / 4;
                rata += g[k];
            }
            jumlahDb += 20 * Math.log10(rata / B + 1e-9);
            jumlahBingkai++;
            for (int k = 0; k < B; k++) {
                re[k] *= g[k];
                im[k] *= g[k];
                if (k > 0 && k < N / 2) {
                    re[N - k] *= g[k];
                    im[N - k] *= g[k];
                }
            }
            fft.ubah(re, im, true);
            System.arraycopy(ola, H, ola, 0, N - H);
            for (int i = N - H; i < N; i++) ola[i] = 0;
            for (int i = 0; i < N; i++) ola[i] += re[i] * win[i];
            System.arraycopy(ola, 0, outBuf, 0, H);
            System.arraycopy(inBuf, H, inBuf, 0, N - H);
            frame++;
        }
    }

    // =====================================================
    // Pembersih dalam: penghilang bising OFFLINE untuk hasil rapi.
    // Dipakai setelah rekaman selesai. Karena melihat seluruh berkas,
    // ia belajar bising lewat statistik minimum (mengikuti lalu lintas
    // yang naik-turun) dan memakai SNR arah-keputusan (Wiener) supaya
    // bersih tanpa bunyi berdenting. Masukan & keluaran PCM 16 bit mono.
    // =====================================================
    public static final class PembersihDalam {
        static final int N = 1024, H = 512, B = N / 2 + 1;
        static final int U = 22, V = 20; // jendela minimum = 440 bingkai (~4,7 detik di 48k, mencakup jeda antar kalimat)
        final double[] win = new double[N];
        final double[] inBuf = new double[N], ola = new double[N];
        final double[] re = new double[N], im = new double[N];
        final double[] ps = new double[B], noise = new double[B];
        final double[] gPrev = new double[B], gammaPrev = new double[B], gTmp = new double[B];
        final double[][] sub = new double[B][U];
        final double[] subMin = new double[B];
        final FFT fft = new FFT(N);
        final double alpha, lantai, bias = 1.3;
        final double binHz, fFull, fPass, loBandHi, loFloorMul;
        // EQ kejelasan mik jepit + leveler lembut
        Biquad fBoom, fPres, fTop;
        final boolean ratakan;
        boolean lewat = false; // mode salin langsung (tanpa olah), untuk transcode ke M4A
        double lvEnv = 0, lvG = 1.0;
        int pos = 0, vCount = 0, uPos = 0;
        long frame = 0;
        short[] outQ = new short[N * 4];
        int qHead = 0, qTail = 0;

        PembersihDalam(int sr, double alpha, double lantai, int deru, int jelas, int rata) {
            this.alpha = alpha;
            this.lantai = lantai;
            this.binHz = (double) sr / N;
            this.ratakan = rata != 0;
            if (jelas >= 2) {
                fBoom = Biquad.peaking(sr, 280, 0.7, -8);
                fPres = Biquad.peaking(sr, 3200, 1.0, 6);
                fTop = Biquad.highShelf(sr, 6500, -5);
            } else if (jelas == 1) {
                fBoom = Biquad.peaking(sr, 280, 0.7, -6);
                fPres = Biquad.peaking(sr, 3200, 1.0, 4);
                fTop = Biquad.highShelf(sr, 6500, -4);
            }
            // Pemotong nada rendah (deru mesin) + penekanan ekstra pita rendah
            if (deru >= 2) { fFull = 100; fPass = 175; loBandHi = 320; loFloorMul = 0.45; }
            else if (deru == 1) { fFull = 60; fPass = 110; loBandHi = 260; loFloorMul = 0.65; }
            else { fFull = 0; fPass = 0; loBandHi = 0; loFloorMul = 1.0; }
            for (int i = 0; i < N; i++) win[i] = Math.sqrt(0.5 * (1 - Math.cos(2 * Math.PI * i / N)));
            for (int k = 0; k < B; k++) {
                gPrev[k] = 1; gammaPrev[k] = 1; noise[k] = 1e-6; subMin[k] = 1e30;
                for (int u = 0; u < U; u++) sub[k][u] = 1e30;
            }
        }

        /** Masukkan PCM 16 bit mono (n byte). */
        public void masuk(byte[] d, int n) {
            int frames = n / 2;
            if (lewat) { // salin langsung, tanpa pengolahan
                for (int f = 0; f < frames; f++) {
                    pushOut((short) ((d[2 * f] & 0xFF) | (d[2 * f + 1] << 8)) / 32768.0);
                }
                return;
            }
            for (int f = 0; f < frames; f++) {
                double x = (short) ((d[2 * f] & 0xFF) | (d[2 * f + 1] << 8)) / 32768.0;
                inBuf[N - H + pos] = x;
                pos++;
                if (pos == H) { bingkai(); pos = 0; }
            }
        }

        /** Dipanggil setelah semua masukan selesai, untuk mengeluarkan ekor. */
        public void tutup() {
            if (lewat) return;
            for (int t = 0; t < N; t++) {
                inBuf[N - H + pos] = 0;
                pos++;
                if (pos == H) { bingkai(); pos = 0; }
            }
        }

        /** Jumlah byte hasil yang siap diambil. */
        public int tersedia() { return (qTail - qHead) * 2; }

        /** Ambil hasil PCM 16 bit mono ke 'out', kembalikan jumlah byte. */
        public int ambil(byte[] out, int maxOut) {
            int avail = qTail - qHead;
            int want = Math.min(avail, maxOut / 2);
            int o = 0;
            for (int i = 0; i < want; i++) {
                short v = outQ[qHead++];
                out[o++] = (byte) v;
                out[o++] = (byte) (v >> 8);
            }
            if (qHead == qTail) { qHead = 0; qTail = 0; }
            return o;
        }

        private void pushOut(double v) {
            if (Double.isNaN(v) || Double.isInfinite(v)) v = 0;
            int s = (int) Math.round(v * 32767.0);
            if (s > 32767) s = 32767;
            if (s < -32768) s = -32768;
            if (qTail >= outQ.length) {
                if (qHead > 0) { System.arraycopy(outQ, qHead, outQ, 0, qTail - qHead); qTail -= qHead; qHead = 0; }
                if (qTail >= outQ.length) { short[] n2 = new short[outQ.length * 2]; System.arraycopy(outQ, 0, n2, 0, qTail); outQ = n2; }
            }
            outQ[qTail++] = (short) s;
        }

        private void bingkai() {
            for (int i = 0; i < N; i++) { re[i] = inBuf[i] * win[i]; im[i] = 0; }
            fft.ubah(re, im, false);
            for (int k = 0; k < B; k++) {
                double P = re[k] * re[k] + im[k] * im[k];
                ps[k] = frame == 0 ? P : 0.8 * ps[k] + 0.2 * P;
                if (ps[k] < subMin[k]) subMin[k] = ps[k];
                double mn = subMin[k];
                for (int u = 0; u < U; u++) if (sub[k][u] < mn) mn = sub[k][u];
                noise[k] = bias * mn + 1e-12;
                double nv = alpha * noise[k] + 1e-20;
                double gamma = P / nv;
                double xi = 0.98 * (gPrev[k] * gPrev[k] * gammaPrev[k]) + 0.02 * Math.max(gamma - 1, 0);
                if (xi < 1e-6) xi = 1e-6;
                double G = xi / (1 + xi);
                double fr = k * binHz;
                // Pita rendah (deru) boleh ditekan lebih dalam: lantai lebih rendah
                double lf = (loBandHi > 0 && fr < loBandHi) ? lantai * loFloorMul : lantai;
                if (G < lf) G = lf;
                // Pemotong nada rendah: buang deru di bawah ambang, landai sampai fPass
                if (fFull > 0) {
                    if (fr < fFull) G = 0;
                    else if (fr < fPass) G *= (fr - fFull) / (fPass - fFull);
                }
                gTmp[k] = G;
                gammaPrev[k] = gamma;
                gPrev[k] = G;
            }
            vCount++;
            if (vCount >= V) {
                vCount = 0;
                for (int k = 0; k < B; k++) { sub[k][uPos] = subMin[k]; subMin[k] = 1e30; }
                uPos++;
                if (uPos >= U) uPos = 0;
            }
            for (int k = 0; k < B; k++) {
                double a = gTmp[k > 0 ? k - 1 : k], b = gTmp[k], c = gTmp[k < B - 1 ? k + 1 : k];
                double g = (a + 2 * b + c) / 4;
                re[k] *= g;
                im[k] *= g;
                if (k > 0 && k < N / 2) { re[N - k] *= g; im[N - k] *= g; }
            }
            fft.ubah(re, im, true);
            System.arraycopy(ola, H, ola, 0, N - H);
            for (int i = N - H; i < N; i++) ola[i] = 0;
            for (int i = 0; i < N; i++) ola[i] += re[i] * win[i];
            for (int i = 0; i < H; i++) pushOut(pascaOlah(ola[i]));
            System.arraycopy(inBuf, H, inBuf, 0, N - H);
            frame++;
        }

        // EQ kejelasan + leveler lembut, dijalankan pada tiap cuplikan keluaran
        private double pascaOlah(double y) {
            if (fBoom != null) { y = fBoom.proses(y); y = fPres.proses(y); y = fTop.proses(y); }
            if (ratakan) {
                // Samakan kekerasan ke sasaran RMS (~ -17 dBFS): bagian pelan diangkat,
                // bagian keras ditahan, hening tidak dipompa. Limiter menjaga puncak.
                double a = Math.abs(y);
                lvEnv = lvEnv * 0.9995 + a * a * 0.0005; // RMS lambat (~0,4 detik)
                double rms = Math.sqrt(lvEnv);
                if (rms > 0.01) { // hanya menyesuaikan saat ada suara (> -40 dB)
                    double want = 0.14 / rms;
                    if (want > 6.0) want = 6.0; else if (want < 0.5) want = 0.5;
                    lvG += (want < lvG ? 0.0008 : 0.00005) * (want - lvG);
                }
                y *= lvG;
                if (y > 0.95) y = 0.95; else if (y < -0.95) y = -0.95;
            }
            return y;
        }
    }

    // =====================================================
    // Mode dua mikrofon (percobaan)
    // Suara dekat terdengar jauh lebih keras di salah satu mikrofon,
    // suara jauh terdengar hampir sama di keduanya. Yang sama diredam.
    // =====================================================
    static final class DuaMik {
        static final int N = 1024, H = 512, B = N / 2 + 1;
        final double[] win = new double[N];
        final double[] inL = new double[N], inR = new double[N], ola = new double[N], outBuf = new double[H];
        final double[] reL = new double[N], imL = new double[N], reR = new double[N], imR = new double[N];
        final double[] dS = new double[B], gPrev = new double[B];
        final FFT fft = new FFT(N);
        int pos = 0;

        DuaMik() {
            for (int i = 0; i < N; i++) win[i] = Math.sqrt(0.5 * (1 - Math.cos(2 * Math.PI * i / N)));
            for (int k = 0; k < B; k++) gPrev[k] = 1;
        }

        double proses(double l, double r) {
            inL[N - H + pos] = l;
            inR[N - H + pos] = r;
            double v = outBuf[pos];
            pos++;
            if (pos == H) {
                bingkai();
                pos = 0;
            }
            return v;
        }

        void bingkai() {
            for (int i = 0; i < N; i++) {
                reL[i] = inL[i] * win[i];
                imL[i] = 0;
                reR[i] = inR[i] * win[i];
                imR[i] = 0;
            }
            fft.ubah(reL, imL, false);
            fft.ubah(reR, imR, false);
            for (int k = 0; k < B; k++) {
                double pl = reL[k] * reL[k] + imL[k] * imL[k];
                double pr = reR[k] * reR[k] + imR[k] * imR[k];
                double d = 10 * Math.log10((pl + 1e-20) / (pr + 1e-20));
                dS[k] = 0.7 * dS[k] + 0.3 * d;
                double gg = (Math.abs(dS[k]) - 2) / 6;
                if (gg < 0.15) gg = 0.15;
                if (gg > 1) gg = 1;
                gg = gg > gPrev[k] ? 0.5 * gPrev[k] + 0.5 * gg : 0.75 * gPrev[k] + 0.25 * gg;
                gPrev[k] = gg;
                boolean kiri = dS[k] >= 0;
                double re = (kiri ? reL[k] : reR[k]) * gg, im = (kiri ? imL[k] : imR[k]) * gg;
                reL[k] = re;
                imL[k] = im;
                if (k > 0 && k < N / 2) {
                    reL[N - k] = re;
                    imL[N - k] = -im;
                }
            }
            fft.ubah(reL, imL, true);
            System.arraycopy(ola, H, ola, 0, N - H);
            for (int i = N - H; i < N; i++) ola[i] = 0;
            for (int i = 0; i < N; i++) ola[i] += reL[i] * win[i];
            System.arraycopy(ola, 0, outBuf, 0, H);
            System.arraycopy(inL, H, inL, 0, N - H);
            System.arraycopy(inR, H, inR, 0, N - H);
        }
    }

    // =====================================================
    // FFT radix-2
    // =====================================================
    static final class FFT {
        final int n;
        final int[] rev;
        final double[] cosT, sinT;

        FFT(int n) {
            this.n = n;
            rev = new int[n];
            int bits = Integer.numberOfTrailingZeros(n);
            for (int i = 0; i < n; i++) rev[i] = Integer.reverse(i) >>> (32 - bits);
            cosT = new double[n / 2];
            sinT = new double[n / 2];
            for (int k = 0; k < n / 2; k++) {
                cosT[k] = Math.cos(2 * Math.PI * k / n);
                sinT[k] = Math.sin(2 * Math.PI * k / n);
            }
        }

        void ubah(double[] re, double[] im, boolean balik) {
            for (int i = 0; i < n; i++) {
                int j = rev[i];
                if (i < j) {
                    double t = re[i]; re[i] = re[j]; re[j] = t;
                    t = im[i]; im[i] = im[j]; im[j] = t;
                }
            }
            for (int size = 2; size <= n; size <<= 1) {
                int half = size >> 1, step = n / size;
                for (int i = 0; i < n; i += size) {
                    for (int j = 0; j < half; j++) {
                        int k = j * step;
                        double wr = cosT[k], wi = balik ? sinT[k] : -sinT[k];
                        int a = i + j, b = a + half;
                        double tr = re[b] * wr - im[b] * wi;
                        double ti = re[b] * wi + im[b] * wr;
                        re[b] = re[a] - tr;
                        im[b] = im[a] - ti;
                        re[a] += tr;
                        im[a] += ti;
                    }
                }
            }
            if (balik) {
                double s = 1.0 / n;
                for (int i = 0; i < n; i++) {
                    re[i] *= s;
                    im[i] *= s;
                }
            }
        }
    }
}
