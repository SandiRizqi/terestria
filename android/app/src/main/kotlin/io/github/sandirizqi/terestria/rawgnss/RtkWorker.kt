package io.github.sandirizqi.terestria.rawgnss

import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit

/**
 * Satu thread untuk semua panggilan mesin native, dipakai terus melewati
 * stop/start. Mesin native bersifat global; dengan thread per sesi, `close()`
 * sesi lama yang tertahan (DNS/sambung) bisa jalan setelah `open()` sesi baru
 * dan mematikannya tanpa pesan.
 */
class RtkWorker<C>(
    private val open: (C) -> Unit,
    private val close: () -> Unit,
    private val periodMs: Long = 1000,
    private val tick: () -> Unit,
) {
    private val exec = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "phone-rtk").apply { isDaemon = true }
    }
    private var ticker: ScheduledFuture<*>? = null

    val isRunning get() = ticker != null

    fun start(config: C) {
        stop()
        execute { open(config) }
        ticker = exec.scheduleWithFixedDelay(
            { runCatching(tick) }, periodMs, periodMs, TimeUnit.MILLISECONDS)
    }

    fun stop() {
        val t = ticker ?: return
        ticker = null
        t.cancel(false)
        execute(close)
    }

    /** Jalankan di thread mesin, berurutan dengan open/close. */
    fun execute(block: () -> Unit) {
        exec.execute { runCatching(block) }
    }

    /** Tunggu sampai antrean selesai (untuk test). */
    internal fun drain() {
        exec.submit {}.get()
    }
}
