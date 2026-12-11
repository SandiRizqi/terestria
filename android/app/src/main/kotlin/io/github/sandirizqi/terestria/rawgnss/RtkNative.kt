package io.github.sandirizqi.terestria.rawgnss

/** JNI ke `librtkengine.so` (cpp/rtk_engine.c). Panggil dari satu thread. */
object RtkNative {
    init {
        System.loadLibrary("rtkengine")
    }

    @JvmStatic external fun version(): String

    /** [ntripPath] format RTKLIB `user:pass@host:port/mount`; kosong = tanpa base. */
    @JvmStatic external fun open(ntripPath: String, elevationMaskDeg: Double, sendGga: Boolean): Boolean
    /** Posisi GPS HP untuk GGA selama belum ada solusi; panggil setelah [open]. */
    @JvmStatic external fun setApproxPosition(lat: Double, lon: Double, h: Double)
    /** Rekam koreksi RTCM3 ke berkas; kosong = berhenti. Panggil setelah [open]. */
    @JvmStatic external fun recordBase(path: String)
    /** Orbit dari berkas RINEX nav, pengisi satelit yang belum dikirim caster. */
    @JvmStatic external fun loadOrbits(paths: Array<String>): Int
    /** Olah ulang rekaman; "" atau alasan gagal. [counts]: epoch, Fix, Float, DGPS. */
    @JvmStatic external fun reprocess(
        obs: String, base: String, out: String, elevationMaskDeg: Double, counts: IntArray): String
    /** Aman dari thread mana pun selama [reprocess] berjalan. */
    @JvmStatic external fun cancelReprocess(cancel: Boolean)
    @JvmStatic external fun reprocessProgress(): Int
    @JvmStatic external fun close()
    @JvmStatic external fun poll()

    @JvmStatic external fun processEpoch(
        week: Int, tow: Double,
        sys: CharArray, prn: IntArray, code: Array<String>,
        p: DoubleArray, l: DoubleArray, d: DoubleArray, snr: DoubleArray, lli: IntArray,
    ): DoubleArray

    @JvmStatic external fun status(): DoubleArray
    @JvmStatic external fun statusMessage(): String
    /** Kenapa epoch terakhir (tidak) menghasilkan posisi. */
    @JvmStatic external fun diagnosis(): String
    @JvmStatic external fun baseSatellites(): Array<String>
}
