package bangjoni.suara;

import net.sourceforge.lame.mp3.Lame;
import net.sourceforge.lame.mp3.MPEGMode;

import java.io.BufferedOutputStream;
import java.io.FileOutputStream;
import java.io.OutputStream;
import java.io.RandomAccessFile;

/**
 * Pengubah WAV (PCM 16 bit) menjadi MP3 memakai LAME port Java murni (java-lame, LGPL).
 * Dipakai untuk keluaran MP3: rekaman disimpan sebagai WAV lalu diubah di akhir.
 * Tidak memakai javax.sound (tidak ada di Android); membaca WAV sendiri dan memberi
 * LAME penyangga float dalam rentang nilai 16 bit (-32768..32767).
 *
 * Bisa dijalankan BERTAHAP (mulai -> langkah berkali-kali -> tutup) supaya tidak
 * membekukan layar: tiap langkah hanya menyandi satu potong kecil.
 */
public final class Mp3 {

    private static int le16(byte[] b, int o) { return (b[o] & 0xFF) | ((b[o + 1] & 0xFF) << 8); }
    private static long le32(byte[] b, int o) {
        return (b[o] & 0xFFL) | ((b[o + 1] & 0xFFL) << 8) | ((b[o + 2] & 0xFFL) << 16) | ((b[o + 3] & 0xFFL) << 24);
    }

    private static final int BLOK = 8192; // sampel per saluran per langkah

    private RandomAccessFile f;
    private OutputStream out;
    private Lame lame;
    private int channels;
    private long sisa;
    private byte[] raw;
    private float[] kiri, kanan;
    private byte[] mp3buf;
    private boolean selesai = false;
    private String galat = null;

    public String galat() { return galat; }

    /** Siapkan pengubahan. Mengembalikan null bila siap, atau pesan galat. */
    public String mulai(String wavPath, String mp3Path, int kbps) {
        try {
            f = new RandomAccessFile(wavPath, "r");
            long fileLen = f.length();
            byte[] h = new byte[12];
            f.readFully(h);
            if (h[0] != 'R' || h[1] != 'I' || h[2] != 'F' || h[3] != 'F'
                || h[8] != 'W' || h[9] != 'A' || h[10] != 'V' || h[11] != 'E') return "bukan berkas WAV";
            int sampleRate = 0, bits = 0;
            long dataOffset = -1, dataLen = 0;
            channels = 0;
            byte[] ch = new byte[8];
            while (f.getFilePointer() + 8 <= fileLen) {
                f.readFully(ch);
                long sz = le32(ch, 4);
                String id = "" + (char) ch[0] + (char) ch[1] + (char) ch[2] + (char) ch[3];
                long pos = f.getFilePointer();
                if (id.equals("fmt ")) {
                    byte[] fmt = new byte[(int) Math.min(sz, 40)];
                    f.readFully(fmt);
                    channels = le16(fmt, 2);
                    sampleRate = (int) le32(fmt, 4);
                    bits = le16(fmt, 14);
                    f.seek(pos + sz + (sz & 1));
                } else if (id.equals("data")) {
                    dataOffset = pos; dataLen = sz; break;
                } else {
                    f.seek(pos + sz + (sz & 1));
                }
            }
            if (dataOffset < 0 || channels < 1 || channels > 2 || sampleRate <= 0) return "header WAV tidak lengkap";
            if (bits != 16) return "WAV harus 16 bit";
            long maxData = fileLen - dataOffset;
            if (dataLen <= 0 || dataLen > maxData) dataLen = maxData;

            lame = new Lame();
            lame.getFlags().setInNumChannels(channels);
            lame.getFlags().setInSampleRate(sampleRate);
            lame.getFlags().setMode(channels == 2 ? MPEGMode.JOINT_STEREO : MPEGMode.MONO);
            lame.getFlags().setBitRate(kbps);
            lame.getFlags().setQuality(2);
            lame.getFlags().setWriteId3tagAutomatic(false);
            if (lame.initParams() < 0) return "LAME gagal disiapkan";

            out = new BufferedOutputStream(new FileOutputStream(mp3Path), 1 << 16);
            raw = new byte[BLOK * channels * 2];
            kiri = new float[BLOK];
            kanan = new float[BLOK];
            mp3buf = new byte[(int) (1.25 * BLOK) + 7200];
            f.seek(dataOffset);
            sisa = dataLen;
            return null;
        } catch (Throwable e) {
            galat = "gagal MP3: " + e;
            return galat;
        }
    }

    /** Sandikan satu potong. 1 = masih ada, 0 = selesai. Cek galat() setelah 0. */
    public int langkah() {
        if (selesai) return 0;
        try {
            if (sisa > 0) {
                int mau = (int) Math.min(raw.length, sisa);
                int baca = 0;
                while (baca < mau) {
                    int r = f.read(raw, baca, mau - baca);
                    if (r <= 0) break;
                    baca += r;
                }
                if (baca <= 0) { return flushAkhir(); }
                sisa -= baca;
                int ns = baca / (2 * channels);
                if (ns <= 0) { return flushAkhir(); }
                // LAME float encodeBuffer mengharapkan nilai sampel digeser 16 bit (nilai16 * 65536),
                // lihat Lame.encodeBuffer yang mengalikan 1/65536 dan "internal expects +/- 32768".
                if (channels == 2) {
                    for (int i = 0; i < ns; i++) {
                        kiri[i] = (short) ((raw[4 * i] & 0xFF) | (raw[4 * i + 1] << 8)) * 65536.0f;
                        kanan[i] = (short) ((raw[4 * i + 2] & 0xFF) | (raw[4 * i + 3] << 8)) * 65536.0f;
                    }
                } else {
                    for (int i = 0; i < ns; i++) {
                        float s = (short) ((raw[2 * i] & 0xFF) | (raw[2 * i + 1] << 8)) * 65536.0f;
                        kiri[i] = s; kanan[i] = s;
                    }
                }
                int enc = lame.encodeBuffer(kiri, kanan, ns, mp3buf);
                if (enc < 0) { galat = "LAME gagal menyandi (" + enc + ")"; selesai = true; return 0; }
                if (enc > 0) out.write(mp3buf, 0, enc);
                if (sisa <= 0) return flushAkhir();
                return 1;
            }
            return flushAkhir();
        } catch (Throwable e) {
            galat = "gagal MP3: " + e;
            selesai = true;
            return 0;
        }
    }

    private int flushAkhir() throws Exception {
        int akhir = lame.encodeFlush(mp3buf);
        if (akhir > 0) out.write(mp3buf, 0, akhir);
        selesai = true;
        return 0;
    }

    public void tutup() {
        try { if (lame != null) lame.close(); } catch (Throwable ignored) {}
        try { if (out != null) { out.flush(); out.close(); } } catch (Throwable ignored) {}
        try { if (f != null) f.close(); } catch (Throwable ignored) {}
    }

    /** Sekali jalan (dipakai untuk uji). null bila sukses, atau pesan galat. */
    public String encodeWavToMp3(String wavPath, String mp3Path, int kbps) {
        String e = mulai(wavPath, mp3Path, kbps);
        if (e != null) { tutup(); return e; }
        while (langkah() != 0) { /* lanjut */ }
        tutup();
        return galat;
    }
}
