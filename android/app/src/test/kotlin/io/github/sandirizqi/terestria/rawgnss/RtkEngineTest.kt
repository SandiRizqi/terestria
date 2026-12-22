package io.github.sandirizqi.terestria.rawgnss

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RtkEngineTest {
    private fun o(sys: String, prn: Int, band: String, pr: Double? = 2.1e7, l: Double? = 1.1e8, lol: Boolean = false) =
        GnssObsConverter.Obs(sys, prn, band, pr, l, 12.5, 40.0, lol)

    @Test
    fun larikRoverHanyaSinyalYangDikenalRtklib() {
        // 2026-12-08 10:00:00 GPST = minggu 2447, tow 2*86400 + 36000
        val week = 2447L
        val towNs = (2L * 86400 + 36000) * 1_000_000_000L
        val e = GnssObsConverter.Epoch(week * GnssObsConverter.NS_WEEK + towNs, 500.0, listOf(
            o("GPS", 5, "L1"), o("GPS", 5, "L5", l = null, lol = true),
            o("GAL", 11, "E5a"), o("BDS", 30, "B1I"),
            o("GLO", 95, "G1"),            // svid FCN → dibuang
            o("SBS", 131, "L1"),           // SBAS → dibuang
            o("GPS", 7, "L1", pr = null, l = null), // kosong → dibuang
        ))
        val a = RtkEngine.roverArrays(e)
        assertEquals(2447, a.week)
        assertEquals(2 * 86400 + 36000 + 5e-7, a.tow, 1e-9)
        assertArrayEquals(charArrayOf('G', 'G', 'E', 'C'), a.sys)
        assertArrayEquals(arrayOf("1C", "5Q", "5Q", "2I"), a.code)
        assertTrue(a.l[1].isNaN())
        assertEquals(1, a.lli[1])
        assertEquals(0, a.lli[0])
    }

    @Test
    fun pathNtripRtklib() {
        val c = RtkEngine.Config("nrtk.big.go.id", 2001, "CJKT", "user", "p:a@ss", true, 15.0)
        assertEquals("user:p:a@ss@nrtk.big.go.id:2001/CJKT", c.ntripPath())
        assertEquals("", c.copy(mountpoint = "").ntripPath())
    }

    @Test
    fun eventSolusiDanStatus() {
        val sol = doubleArrayOf(1.0, -6.2, 106.8, 30.5, 0.01, 0.012, 0.03, 14.0, 1.0, 5.2, 2.1, 1.8, 0.9, 1.5, 3500.0, 20.0)
        val st = doubleArrayOf(3.0, 12000.0, 450.0, -6.21, 106.81, 40.0, 20.0, 2.0, 1077.0, 0.5, 1019.0, 12.0)
        val cfg = RtkEngine.Config("h", 2001, "CJKT", "u", "p", true, 15.0)
        val ev = RtkEngine.solutionEvent(sol, st, "", arrayOf("G05"), cfg, 1000L)
        assertEquals(1, ev["q"])
        assertEquals("x", RtkEngine.solutionEvent(sol, st, "", emptyArray(), cfg, 1000L, "x")["diag"])
        assertEquals(3.5, ev["baselineKm"] as Double, 1e-9)
        @Suppress("UNCHECKED_CAST") val ntrip = ev["ntrip"] as Map<String, Any?>
        assertEquals("streaming", ntrip["state"])
        assertEquals(12000L, ntrip["bytes"])
        @Suppress("UNCHECKED_CAST") val msgs = ev["rtcmMsgs"] as List<Map<String, Any>>
        assertEquals(listOf(1077, 1019), msgs.map { it["type"] })
        @Suppress("UNCHECKED_CAST") val base = ev["base"] as Map<String, Any?>
        assertEquals("CJKT", base["mountpoint"])

        val off = RtkEngine.solutionEvent(sol, doubleArrayOf(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0), "", emptyArray(),
            cfg.copy(host = ""), 1000L)
        @Suppress("UNCHECKED_CAST") assertEquals("off", (off["ntrip"] as Map<String, Any?>)["state"])
        assertNull(off["base"])
    }

    @Test
    fun posisiHpIkutHanyaBilaMasihBaru() {
        val p = RtkEngine.PhonePosition(-6.2, 106.8, 4.0, 1000L, 50.0)
        fun at(ms: Long) = RtkEngine.solutionEvent(DoubleArray(16), DoubleArray(8), "", emptyArray(), null, ms, "", p)["phone"]
        assertEquals(mapOf("lat" to -6.2, "lon" to 106.8, "acc" to 4.0, "t" to 1000L, "alt" to 50.0, "speed" to null), at(3000L))
        assertNull(at(7000L))
    }
}
