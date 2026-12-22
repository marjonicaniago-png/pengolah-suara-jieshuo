package bangjoni.suara;

/**
 * Pustaka uji kecil untuk Perekam Suara Jieshuo.
 * Tujuannya memastikan Jieshuo bisa memuat pustaka Java (.dex),
 * mengirim data suara ke Java, dan menerima hasil olahannya.
 * Buatan Bang Joni.
 */
public class Uji {

    public String halo() {
        return "Pustaka berhasil dimuat";
    }

    public String versi() {
        return "uji-1";
    }

    /** Mencari suara paling keras di potongan suara 16 bit. */
    public int puncak(byte[] data, int n) {
        int p = 0;
        for (int i = 0; i + 1 < n; i += 2) {
            int s = (short) ((data[i] & 0xFF) | (data[i + 1] << 8));
            if (s < 0) s = -s;
            if (s > p) p = s;
        }
        return p;
    }

    /** Menguatkan suara langsung di dalam data yang dikirim. */
    public void kuatkan(byte[] data, int n, double kali) {
        for (int i = 0; i + 1 < n; i += 2) {
            int s = (short) ((data[i] & 0xFF) | (data[i + 1] << 8));
            int v = (int) Math.round(s * kali);
            if (v > 32767) v = 32767;
            if (v < -32768) v = -32768;
            data[i] = (byte) v;
            data[i + 1] = (byte) (v >> 8);
        }
    }

    /** Mengukur berapa milidetik untuk mengolah sejumlah detik suara mono 48 kHz. */
    public long ukurKecepatan(int detik) {
        byte[] b = new byte[96000];
        long mulai = System.nanoTime();
        for (int k = 0; k < detik; k++) {
            kuatkan(b, b.length, 1.0);
        }
        return (System.nanoTime() - mulai) / 1000000L;
    }
}
