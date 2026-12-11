package io.github.sandirizqi.terestria.rawgnss

import org.junit.Assert.assertEquals
import org.junit.Test

class GnssCodesTest {
    @Test
    fun bandDariFrekuensi() {
        assertEquals("L1", GnssCodes.band("GPS", 1575.42e6))
        assertEquals("L5", GnssCodes.band("GPS", 1176.45e6))
        assertEquals("E1", GnssCodes.band("GAL", 1575.42e6))
        assertEquals("E5a", GnssCodes.band("GAL", 1176.45e6))
        assertEquals("B1I", GnssCodes.band("BDS", 1561.098e6))
        assertEquals("B1C", GnssCodes.band("BDS", 1575.42e6))
        assertEquals("B2a", GnssCodes.band("BDS", 1176.45e6))
        assertEquals("E5b", GnssCodes.band("GAL", 1207.14e6))
        assertEquals("B2b", GnssCodes.band("BDS", 1207.14e6))
        assertEquals("G1", GnssCodes.band("GLO", 1602.5625e6))
        assertEquals("L5", GnssCodes.band("QZS", 1176.45e6))
    }

    @Test
    fun tanpaFrekuensiDianggapL1() {
        assertEquals("L1", GnssCodes.band("GPS", null))
        assertEquals("E1", GnssCodes.band("GAL", null))
    }
}
