package io.github.sandirizqi.terestria.rawgnss

import io.github.sandirizqi.terestria.rawgnss.GnssObsConverter.C
import io.github.sandirizqi.terestria.rawgnss.GnssObsConverter.NS_DAY
import io.github.sandirizqi.terestria.rawgnss.GnssObsConverter.NS_WEEK
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Duration
import java.time.LocalDateTime

/**
 * Data sintetis: waktu terima diketahui → ReceivedSvTimeNanos dibuat dari
 * jarak semu yang diinginkan, lalu converter harus mengembalikannya.
 */
class GnssObsConverterTest {
    private val gpsEpoch = LocalDateTime.of(1980, 1, 6, 0, 0)
    private fun gpsNs(t: LocalDateTime) = Duration.between(gpsEpoch, t).toNanos()

    private val hw = 5_000_000_000_000L // TimeNanos jam perangkat
    private val bias = 0.25

    private fun clockAt(rxGpsNs: Long) =
        GnssObsConverter.Clock(timeNanos = hw, fullBiasNanos = hw - rxGpsNs, biasNanos = bias, leapSecond = 18)

    private fun meas(
        sys: String, svTime: Long, state: Int = GnssObsConverter.STATE_TOW_DECODED,
        adrState: Int = 0, adrMeters: Double = 0.0, prr: Double = 0.0,
        freq: Double? = 1575.42e6, unc: Long = 10, codeType: String? = null, cn0: Double = 42.0,
    ) = GnssObsConverter.Meas(sys, 7, 0.0, state, svTime, unc, cn0, prr, adrState, adrMeters, freq, codeType)

    /** svTime agar PR ≈ [pr] terhadap tRx di skala [scaleNs]. */
    private fun svTimeFor(tRxScale: Double, pr: Double, period: Long): Long {
        val t = Math.round(tRxScale - pr / C * 1e9)
        return Math.floorMod(t, period)
    }

    @Test
    fun gpsPseudorange() {
        val rx = gpsNs(LocalDateTime.of(2026, 12, 8, 10, 0, 0))
        val tRxWeek = Math.floorMod(rx, NS_WEEK) - bias
        val sv = svTimeFor(tRxWeek, 22_000_000.0, NS_WEEK)
        val o = GnssObsConverter.convert(clockAt(rx), listOf(meas("GPS", sv)))!!.obs.single()
        assertEquals(22_000_000.0, o.pseudorange!!, 0.2)
        assertEquals("L1", o.band)
    }

    @Test
    fun lintasBatasMinggu() {
        // Diterima 10 ms setelah awal minggu; dikirim di minggu sebelumnya.
        val weekStart = (gpsNs(LocalDateTime.of(2026, 12, 6, 0, 0)) / NS_WEEK) * NS_WEEK
        val rx = weekStart + 10_000_000L
        val tRxWeek = Math.floorMod(rx, NS_WEEK) - bias
        val sv = svTimeFor(tRxWeek, 23_500_000.0, NS_WEEK)
        assertTrue(sv > NS_WEEK / 2) // memang di akhir minggu lalu
        val o = GnssObsConverter.convert(clockAt(rx), listOf(meas("GPS", sv)))!!.obs.single()
        assertEquals(23_500_000.0, o.pseudorange!!, 0.2)
    }

    @Test
    fun beidouMemakaiBdtMinus14Detik() {
        val rx = gpsNs(LocalDateTime.of(2026, 12, 8, 10, 0, 0))
        val tRxBdt = Math.floorMod(rx - 14_000_000_000L, NS_WEEK) - bias
        val sv = svTimeFor(tRxBdt, 38_000_000.0, NS_WEEK)
        val o = GnssObsConverter.convert(clockAt(rx), listOf(meas("BDS", sv, freq = 1561.098e6)))!!.obs.single()
        assertEquals(38_000_000.0, o.pseudorange!!, 0.2)
        assertEquals("B1I", o.band)
    }

    @Test
    fun glonassMemakaiHariUtcSuPlus3Jam() {
        val rx = gpsNs(LocalDateTime.of(2026, 12, 8, 22, 30, 0)) // +3 jam → lewat tengah malam
        val tod = Math.floorMod(rx + 3L * 3600 * 1_000_000_000L - 18L * 1_000_000_000L, NS_DAY) - bias
        val sv = svTimeFor(tod, 20_000_000.0, NS_DAY)
        val o = GnssObsConverter.convert(
            clockAt(rx), listOf(meas("GLO", sv, state = GnssObsConverter.STATE_GLO_TOD_DECODED, freq = 1602.5625e6))
        )!!.obs.single()
        assertEquals(20_000_000.0, o.pseudorange!!, 0.2)
    }

    @Test
    fun towBelumDiketahuiAtauTidakPastiDibuang() {
        val rx = gpsNs(LocalDateTime.of(2026, 12, 8, 10, 0, 0))
        val sv = svTimeFor(Math.floorMod(rx, NS_WEEK).toDouble(), 22e6, NS_WEEK)
        for (m in listOf(meas("GPS", sv, state = GnssObsConverter.STATE_CODE_LOCK), meas("GPS", sv, unc = 5000))) {
            assertNull(GnssObsConverter.convert(clockAt(rx), listOf(m))!!.obs.single().pseudorange)
        }
    }

    @Test
    fun tanpaFullBiasTidakAdaEpoch() {
        assertNull(GnssObsConverter.convert(GnssObsConverter.Clock(hw, null), emptyList()))
    }

    @Test
    fun carrierPhaseDopplerDanLli() {
        val rx = gpsNs(LocalDateTime.of(2026, 12, 8, 10, 0, 0))
        val lambda = C / 1575.42e6
        val ok = GnssObsConverter.convert(
            clockAt(rx), listOf(meas("GPS", 0, adrState = GnssObsConverter.ADR_VALID, adrMeters = 10 * lambda, prr = -100.0))
        )!!.obs.single()
        assertEquals(10.0, ok.carrierCycles!!, 1e-9)
        assertEquals(100.0 / lambda, ok.doppler!!, 1e-6)
        assertFalse(ok.lossOfLock)

        val slip = GnssObsConverter.convert(
            clockAt(rx),
            listOf(meas("GPS", 0, adrState = GnssObsConverter.ADR_VALID or GnssObsConverter.ADR_CYCLE_SLIP, adrMeters = lambda)),
        )!!.obs.single()
        assertTrue(slip.lossOfLock)
        assertEquals(1.0, slip.carrierCycles!!, 1e-9)

        val reset = GnssObsConverter.convert(
            clockAt(rx), listOf(meas("GPS", 0, adrState = GnssObsConverter.ADR_VALID or GnssObsConverter.ADR_RESET))
        )!!.obs.single()
        assertNull(reset.carrierCycles)
        assertTrue(reset.lossOfLock)
    }

    @Test
    fun waktuEpochGpst() {
        val rx = gpsNs(LocalDateTime.of(2026, 12, 8, 10, 0, 0))
        val e = GnssObsConverter.convert(clockAt(rx), emptyList())!!
        val (t, sec) = RinexObsWriter.gpsCalendar(e.gpsTimeNanos, e.gpsTimeFracNanos)
        // −0,25 ns dibulatkan ke 100 ns → tepat 10:00:00, bukan "59.9999999…" / "60.0000000"
        assertEquals(LocalDateTime.of(2026, 12, 8, 10, 0, 0), t)
        assertEquals(0.0, sec, 1e-12)
        val (t2, sec2) = RinexObsWriter.gpsCalendar(rx, -40.0) // 40 ns sebelum → bulat ke detik penuh
        assertEquals(LocalDateTime.of(2026, 12, 8, 10, 0, 0), t2)
        assertEquals(0.0, sec2, 1e-12)
        val (t3, sec3) = RinexObsWriter.gpsCalendar(rx, -1_000_000.0) // 1 ms sebelum
        assertEquals(LocalDateTime.of(2026, 12, 8, 9, 59, 59), t3)
        assertEquals(59.999, sec3, 1e-9)
    }

    @Test
    fun waktuMilidetikAmbiguDibuang() {
        val rx = gpsNs(LocalDateTime.of(2026, 12, 8, 10, 0, 0))
        val sv = svTimeFor(Math.floorMod(rx, NS_WEEK) - bias, 22_000_000.0, NS_WEEK)
        val st = GnssObsConverter.STATE_TOW_DECODED or GnssObsConverter.STATE_MSEC_AMBIGUOUS
        val m = listOf(meas("GPS", sv, state = st))
        assertNull(GnssObsConverter.convert(clockAt(rx), m)!!.obs.single().pseudorange)
        assertTrue(GnssObsConverter.rejected(clockAt(rx), m).contains("no time lock 1"))
    }

    @Test
    fun loncatanJamMemutusCarrierPhaseSekali() {
        val rx = gpsNs(LocalDateTime.of(2026, 12, 8, 10, 0, 0))
        val m = listOf(meas("GPS", 1L, adrState = 1, adrMeters = 100.0))
        val jumps = ClockJumps()
        fun lost(count: Int): Boolean {
            val c = clockAt(rx).copy(discontinuityCount = count)
            return GnssObsConverter.convert(c, m, jumps.jumped(c))!!.obs.single().lossOfLock
        }
        assertFalse("epoch pertama", lost(3))
        assertFalse("sama", lost(3))
        assertTrue("berubah", lost(4))
        assertFalse("sesudahnya", lost(4))
    }

    /** L1 C/A dan L1C: frekuensi sama, hitungan carrier phase berbeda. */
    private fun kembar(vararg m: Pair<String?, Double>, sys: String = "QZS", freq: Double = 1575.42e6): List<Double?> {
        val rx = gpsNs(LocalDateTime.of(2026, 12, 8, 10, 0, 0))
        val sv = svTimeFor(Math.floorMod(rx, NS_WEEK) - bias, 36_000_000.0, NS_WEEK)
        return GnssObsConverter.convert(clockAt(rx), m.map { (code, cn0) ->
            meas(sys, sv, adrState = GnssObsConverter.ADR_VALID, adrMeters = cn0, codeType = code, cn0 = cn0, freq = freq)
        })!!.obs.map { it.cn0 }
    }

    @Test
    fun sinyalKembarL1HanyaCaYangDipakai() {
        assertEquals(listOf(33.0), kembar("C" to 33.0, "X" to 39.0))
        assertEquals(listOf(33.0), kembar("X" to 39.0, "C" to 33.0))
        assertEquals(listOf(33.0), kembar("L" to 39.0, "C" to 33.0, sys = "GPS"))
        assertEquals("C/A hilang sesaat: L1C tidak menggantikannya", emptyList<Double>(), kembar("X" to 39.0))
    }

    @Test
    fun sinyalKembarTanpaJenisKodeTidakSalingMenimpa() {
        assertEquals(listOf(33.0), kembar(null to 33.0, null to 39.0))
        assertEquals(listOf(33.0), kembar("UNKNOWN" to 33.0))
    }

    @Test
    fun jenisKodeBandLainTidakDisaring() {
        assertEquals(listOf(40.0), kembar("X" to 40.0, freq = 1176.45e6))
        assertEquals(listOf(40.0), kembar("X" to 40.0, sys = "GAL"))
    }
}
