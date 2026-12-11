package io.github.sandirizqi.terestria.rawgnss

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Collections
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

class RtkWorkerTest {
    /** Restart saat poll lama masih tertahan (DNS/sambung di sinyal buruk). */
    @Test
    fun closeLamaSelaluSebelumOpenBaru() {
        val log = Collections.synchronizedList(mutableListOf<String>())
        val polling = CountDownLatch(1)
        val release = CountDownLatch(1)
        val w = RtkWorker<String>(open = { log += "open:$it" }, close = { log += "close" }, periodMs = 5) {
            if (polling.count > 0) {
                polling.countDown()
                release.await(2, TimeUnit.SECONDS)
            }
        }
        w.start("lama")
        assertTrue(polling.await(2, TimeUnit.SECONDS))
        w.stop()
        w.start("baru")
        release.countDown()
        w.drain()
        assertEquals(listOf("open:lama", "close", "open:baru"), log.toList())
        w.stop()
        w.drain()
        assertEquals("close", log.last())
    }

    @Test
    fun tickBerhentiSetelahStopDanTahanGalat() {
        var n = 0
        val w = RtkWorker<String>(open = {}, close = {}, periodMs = 5) { n++; error("boom") }
        w.start("a")
        Thread.sleep(80)
        w.stop()
        w.drain()
        val seen = n
        assertTrue("tick tetap jalan walau ada galat: $seen", seen > 1)
        Thread.sleep(40)
        assertEquals(seen, n)
    }
}
