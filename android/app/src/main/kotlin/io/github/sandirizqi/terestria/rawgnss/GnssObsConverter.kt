package io.github.sandirizqi.terestria.rawgnss

/**
 * Konversi raw GNSS Android → observasi (pseudorange, carrier phase, doppler,
 * C/N0) per epoch. Murni (tanpa android.*) agar teruji JUnit; adaptor dari
 * GnssMeasurement/GnssClock ada di [RawGnssAdapter].
 *
 * Rumus mengikuti "Using GNSS Raw Measurements on Android Devices" (GSA 2017)
 * dan gps-measurement-tools Google:
 *   tRx (GPST, ns) = TimeNanos + TimeOffsetNanos − (FullBiasNanos + BiasNanos)
 *   PR = (tRx − ReceivedSvTimeNanos) · c, dengan tRx dipotong ke skala waktu
 *   satelit: minggu (GPS/GAL/QZS/IRN), minggu − 14 s (BDS), hari UTC(SU)
 *   (GLONASS = GPST + 3 jam − leap second).
 * Aritmetika bilangan besar memakai Long agar presisi nanodetik tidak hilang.
 */
object GnssObsConverter {
    const val C = 299_792_458.0
    const val NS_WEEK = 604_800L * 1_000_000_000L
    const val NS_DAY = 86_400L * 1_000_000_000L
    private const val BDS_OFFSET_NS = 14L * 1_000_000_000L
    private const val GLO_OFFSET_NS = 3L * 3_600L * 1_000_000_000L

    // GnssMeasurement.STATE_* (nilai tetap dari Android API)
    const val STATE_CODE_LOCK = 1
    const val STATE_TOW_DECODED = 8
    const val STATE_MSEC_AMBIGUOUS = 16
    const val STATE_GLO_TOD_DECODED = 128
    const val STATE_TOW_KNOWN = 16384
    const val STATE_GLO_TOD_KNOWN = 32768

    // GnssMeasurement.ADR_STATE_*
    const val ADR_VALID = 1
    const val ADR_RESET = 2
    const val ADR_CYCLE_SLIP = 4

    /** Ketidakpastian waktu terima di atas ini (~150 m) → pseudorange dibuang. */
    const val MAX_TIME_UNCERTAINTY_NS = 500L

    private const val MIN_PR = 1.0e7
    private const val MAX_PR = 5.0e7

    data class Clock(
        val timeNanos: Long,
        val fullBiasNanos: Long?,
        val biasNanos: Double = 0.0,
        val leapSecond: Int? = null,
        /** HardwareClockDiscontinuityCount, lihat [ClockJumps]. */
        val discontinuityCount: Int = 0,
    )

    data class Meas(
        val sys: String,
        val svid: Int,
        val timeOffsetNanos: Double,
        val state: Int,
        val receivedSvTimeNanos: Long,
        val receivedSvTimeUncertaintyNanos: Long,
        val cn0: Double,
        val pseudorangeRateMps: Double,
        val adrState: Int,
        val adrMeters: Double,
        val carrierFrequencyHz: Double?,
        /** Huruf kode RINEX dari HP ("C" = C/A); null = Android < 10. */
        val codeType: String? = null,
    )

    data class Obs(
        val sys: String,
        val prn: Int,
        val band: String,
        /** meter; null = tidak layak. */
        val pseudorange: Double?,
        /** cycle; null = ADR tidak valid. */
        val carrierCycles: Double?,
        /** Hz */
        val doppler: Double?,
        val cn0: Double,
        /** Loss of lock (cycle slip / reset) sejak epoch sebelumnya. */
        val lossOfLock: Boolean,
    )

    data class Epoch(
        /** GPST sejak 1980-01-06, ns (bagian bulat) + pecahan ns. */
        val gpsTimeNanos: Long,
        val gpsTimeFracNanos: Double,
        val obs: List<Obs>,
    )

    /** Alasan pseudorange dibuang, untuk menelusuri "tidak ada solusi". */
    fun rejected(clock: Clock, meas: List<Meas>): String {
        if (clock.fullBiasNanos == null) return "phone clock has no GPS time yet"
        var tow = 0
        var uncertain = 0
        for (m in meas) {
            if (m.sys == "SBS") continue
            if (!timeKnown(m)) tow++
            else if (m.receivedSvTimeUncertaintyNanos > MAX_TIME_UNCERTAINTY_NS) uncertain++
        }
        return "signals ${meas.size}, no time lock $tow, imprecise $uncertain"
    }

    /**
     * L1C pada GPS/QZSS: frekuensinya sama dengan L1 C/A, tetapi hitungan
     * carrier phase-nya lain. Bila bergantian mengisi satu satelit, fasenya
     * meloncat tanpa tanda. Base mengirim C/A, jadi hanya C/A yang dipakai.
     */
    private fun secondL1(m: Meas, band: String): Boolean =
        band == "L1" && (m.sys == "GPS" || m.sys == "QZS") &&
            m.codeType != null && m.codeType != "C" && m.codeType != "UNKNOWN"

    /** Waktu kirim satelit sudah pasti (bukan hanya tahu milidetiknya). */
    private fun timeKnown(m: Meas): Boolean =
        if (m.sys == "GLO") m.state and (STATE_GLO_TOD_DECODED or STATE_GLO_TOD_KNOWN) != 0
        else m.state and (STATE_TOW_DECODED or STATE_TOW_KNOWN) != 0 && m.state and STATE_MSEC_AMBIGUOUS == 0

    /**
     * null bila jam belum punya FullBias (waktu GPS belum diketahui).
     * [clockJumped] = jam chip meloncat: carrier phase tidak tersambung lagi.
     */
    fun convert(clock: Clock, meas: List<Meas>, clockJumped: Boolean = false): Epoch? {
        val fullBias = clock.fullBiasNanos ?: return null
        val rxLong = clock.timeNanos - fullBias
        val leap = clock.leapSecond ?: 18
        val out = ArrayList<Obs>(meas.size)
        val seen = HashSet<Triple<String, Int, String>>()
        for (m in meas) {
            val band = GnssCodes.band(m.sys, m.carrierFrequencyHz)
            // Tanpa jenis kode: yang pertama disebut HP, jangan saling menimpa.
            if (secondL1(m, band) || !seen.add(Triple(m.sys, m.svid, band))) continue
            val frac = m.timeOffsetNanos - clock.biasNanos
            val pr = pseudorange(m, rxLong, frac, leap)
            val wavelength = C / (m.carrierFrequencyHz ?: defaultFrequency(m.sys))
            val adrOk = m.adrState and ADR_VALID != 0 && m.adrState and ADR_RESET == 0
            val lol = clockJumped || m.adrState and (ADR_RESET or ADR_CYCLE_SLIP) != 0
            out += Obs(
                sys = m.sys,
                prn = m.svid,
                band = band,
                pseudorange = pr,
                carrierCycles = if (adrOk) m.adrMeters / wavelength else null,
                doppler = -m.pseudorangeRateMps / wavelength,
                cn0 = m.cn0,
                lossOfLock = lol,
            )
        }
        // Waktu epoch: pakai TimeOffset 0 (semua measurement satu epoch).
        return Epoch(rxLong, -clock.biasNanos, out)
    }

    private fun pseudorange(m: Meas, rxLong: Long, frac: Double, leap: Int): Double? {
        if (m.receivedSvTimeUncertaintyNanos > MAX_TIME_UNCERTAINTY_NS || !timeKnown(m)) return null
        val tRx: Double
        val period: Long
        when (m.sys) {
            "GLO" -> {
                val day = Math.floorMod(rxLong + GLO_OFFSET_NS - leap * 1_000_000_000L, NS_DAY)
                tRx = day.toDouble() + frac
                period = NS_DAY
            }
            "SBS" -> return null
            else -> {
                val shifted = if (m.sys == "BDS") rxLong - BDS_OFFSET_NS else rxLong
                tRx = Math.floorMod(shifted, NS_WEEK).toDouble() + frac
                period = NS_WEEK
            }
        }
        var dt = tRx - m.receivedSvTimeNanos.toDouble()
        // Lintas batas minggu/hari antara kirim & terima.
        if (dt > period / 2) dt -= period else if (dt < -period / 2) dt += period
        val pr = dt * 1e-9 * C
        return if (pr in MIN_PR..MAX_PR) pr else null
    }

    fun defaultFrequency(sys: String): Double = when (sys) {
        "GLO" -> 1602.0e6
        "BDS" -> 1561.098e6
        else -> 1575.42e6
    }

    /** Detik GPS (float) — dipakai untuk tes & log. */
    fun gpsSeconds(e: Epoch): Double = e.gpsTimeNanos / 1e9 + e.gpsTimeFracNanos / 1e9
}

/** Mendeteksi loncatan jam chip antar epoch (satu objek per pemakai). */
class ClockJumps {
    private var last: Int? = null

    fun jumped(c: GnssObsConverter.Clock): Boolean {
        val before = last
        last = c.discontinuityCount
        return before != null && before != c.discontinuityCount
    }
}
