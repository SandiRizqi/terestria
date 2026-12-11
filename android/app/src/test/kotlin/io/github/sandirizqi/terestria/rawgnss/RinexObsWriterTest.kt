package io.github.sandirizqi.terestria.rawgnss

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Duration
import java.time.LocalDateTime

class RinexObsWriterTest {
    private fun gpsNs(t: LocalDateTime) = Duration.between(LocalDateTime.of(1980, 1, 6, 0, 0), t).toNanos()

    private fun obs(sys: String, prn: Int, band: String, pr: Double? = 2.2e7, l: Double? = 1.1e8, lol: Boolean = false) =
        GnssObsConverter.Obs(sys, prn, band, pr, l, -500.25, 41.5, lol)

    private val meta = RinexObsWriter.Meta(
        markerName = "S20261208",
        receiverModel = "Pixel 8",
        receiverVersion = "Android 15",
        approxXyz = llhToEcef(-6.2, 106.8, 30.0),
        runDateUtc = LocalDateTime.of(2026, 12, 8, 11, 0, 0),
    )

    @Test
    fun epochDanBarisSatelit() {
        val body = StringBuilder()
        val w = RinexObsWriter(body)
        val t = gpsNs(LocalDateTime.of(2026, 12, 8, 10, 0, 1))
        assertTrue(w.write(GnssObsConverter.Epoch(t, 500_000.0, listOf(
            obs("GPS", 5, "L1"), obs("GPS", 5, "L5", lol = true), obs("GAL", 11, "E1", pr = null),
        ))))
        val lines = body.lines()
        assertEquals("> 2026 12 08 10 00  1.0005000  0  2", lines[0])
        // G05: C1C L1C D1C S1C C5Q L5Q(LLI=1) D5Q S5Q
        val g = lines[1]
        assertTrue(g.startsWith("G05"))
        assertEquals("  22000000.000  ", g.substring(3, 19))
        assertEquals(" 110000000.000  ", g.substring(19, 35))
        assertEquals("      -500.250  ", g.substring(35, 51))
        assertEquals("        41.500", g.substring(51, 65))
        assertEquals(" 110000000.0001 ", g.substring(83, 99)) // L5Q dengan LLI
        // E11 tanpa pseudorange: kolom C kosong
        assertTrue(lines[2].startsWith("E11" + " ".repeat(16)))
        assertEquals(1, w.epochCount)
    }

    @Test
    fun putusSinyalDitulisWalauCarrierPhaseKosong() {
        val sb = StringBuilder()
        RinexObsWriter(sb).write(GnssObsConverter.Epoch(
            gpsNs(LocalDateTime.of(2026, 12, 8, 3, 0, 1)), 0.0,
            listOf(obs("GPS", 5, "L1", l = null, lol = true))))
        assertEquals(" ".repeat(14) + "1 ", sb.lines()[1].substring(19, 35))
    }

    @Test
    fun epochTanpaObsLayakTidakDitulis() {
        val body = StringBuilder()
        val w = RinexObsWriter(body)
        assertFalse(w.write(GnssObsConverter.Epoch(0, 0.0, listOf(obs("SBS", 1, "L1"), obs("GPS", 2, "L1", pr = null, l = null)))))
        assertEquals("", body.toString())
    }

    @Test
    fun headerLabelDiKolom61DanTipeObsPerSistem() {
        val w = RinexObsWriter(StringBuilder())
        w.write(GnssObsConverter.Epoch(gpsNs(LocalDateTime.of(2026, 12, 8, 10, 0)), 0.0,
            listOf(obs("GPS", 5, "L1"), obs("BDS", 30, "B1I"), obs("GLO", 3, "G1"))))
        val h = w.header(meta)
        val lines = h.trimEnd('\n').lines()
        lines.forEach { assertTrue("panjang <= 80: $it", it.length <= 80) }
        assertEquals("     3.04           OBSERVATION DATA    M                   RINEX VERSION / TYPE", lines[0])
        assertTrue(lines.any { it.startsWith("G    8 C1C L1C D1C S1C C5Q L5Q D5Q S5Q") && it.endsWith("SYS / # / OBS TYPES") })
        assertTrue(lines.any { it.startsWith("C   12 C2I L2I D2I S2I C1P L1P D1P S1P C5P L5P D5P S5P") })
        assertTrue(lines.any { it.startsWith("R    4 C1C L1C D1C S1C") })
        assertFalse(lines.any { it.startsWith("E ") })
        assertTrue(lines.any { it.startsWith("  2026    12     8    10     0    0.0000000     GPS") && it.endsWith("TIME OF FIRST OBS") })
        assertTrue(lines.any { it.endsWith("GLONASS SLOT / FRQ #") })
        assertEquals("END OF HEADER", lines.last().substring(60).trim())
        val xyzLine = lines.first { it.endsWith("APPROX POSITION XYZ") }
        assertTrue(xyzLine.contains("-1"))
    }

    @Test
    fun ecefJakarta() {
        val xyz = llhToEcef(0.0, 0.0, 0.0)
        assertEquals(6378137.0, xyz[0], 1e-6)
        assertEquals(0.0, xyz[1], 1e-6)
    }

    @Test
    fun headerPemulihanDariBarisEpoch() {
        val h = RinexObsWriter.recoveryHeader(meta, "> 2026 12 08 10 00  1.0005000  0  2")
        val lines = h.trimEnd('\n').lines()
        assertTrue(lines.any { it.startsWith("  2026    12     8    10     0    1.0005000     GPS") })
        listOf("G ", "R ", "E ", "C ", "J ", "I ").forEach { p -> assertTrue(p, lines.any { it.startsWith(p) && it.endsWith("SYS / # / OBS TYPES") }) }
        assertEquals("END OF HEADER", lines.last().substring(60).trim())
    }

    @Test
    fun qzssMemakaiNomorRinexBukanSvidAndroid() {
        val body = StringBuilder()
        RinexObsWriter(body).write(GnssObsConverter.Epoch(0, 0.0, listOf(obs("QZS", 193, "L1"), obs("QZS", 199, "L1"))))
        assertTrue(body.toString(), body.lines()[1].startsWith("J01"))
        assertTrue(body.toString(), body.lines()[2].startsWith("J07"))
    }

    @Test
    fun glonassTanpaNomorSlotDibuang() {
        assertFalse(RinexObsWriter(StringBuilder()).write(GnssObsConverter.Epoch(0, 0.0, listOf(obs("GLO", 100, "G1")))))
    }
}
