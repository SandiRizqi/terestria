package io.github.sandirizqi.terestria.rawgnss

import android.location.GnssClock
import android.location.GnssMeasurement
import android.location.GnssMeasurementsEvent
import android.location.Location
import android.os.Build
import java.io.BufferedWriter
import java.io.File
import java.io.FileWriter
import java.time.LocalDateTime
import java.time.ZoneOffset
import java.util.concurrent.Executors

/**
 * Perekam sesi RINEX (SPEC.md §1 butir 2). Body ditulis ke `<id>.obs.part`
 * selama merekam; saat stop, header + body digabung menjadi `<id>.obs`.
 * Sisa `.part` dari app yang mati di tengah rekaman diselesaikan saat
 * [finalizeOrphans]. Penggabungan (bisa puluhan MB) berjalan di [io], bukan
 * di main thread.
 */
class RawGnssRecorder(private val hub: GnssHub) {

    companion object {
        /** Rekaman berhenti menulis di bawah ini: ruang untuk data survei. */
        const val MIN_FREE_BYTES = 500L * 1024 * 1024
        private const val LOW_SPACE = "Recording stopped: less than 500 MB of storage is free"
    }

    private val io = Executors.newSingleThreadExecutor { r -> Thread(r, "gnss-recorder").apply { isDaemon = true } }

    /** Pekerjaan berkas berurutan di luar main thread. */
    fun onIo(block: () -> Unit) = io.execute { runCatching(block) }

    private var sessionId: String? = null

    /** Sesi yang `.part`-nya masih ditulis atau belum selesai digabung. */
    private val busy: MutableSet<String> = java.util.concurrent.ConcurrentHashMap.newKeySet()
    private var dir: File? = null
    private var out: BufferedWriter? = null
    private var writer: RinexObsWriter? = null
    private var approx: DoubleArray? = null
    private var startedAtMs = 0L
    private var lastError: String? = null
    private var jumps = ClockJumps()

    val isRecording get() = sessionId != null

    private val onEvent: (GnssMeasurementsEvent) -> Unit = { e ->
        try {
            val clock = RawGnssAdapter.clock(e.clock)
            val epoch = GnssObsConverter.convert(clock, e.measurements.mapNotNull(RawGnssAdapter::meas), jumps.jumped(clock))
            val w = writer
            if (epoch != null && w != null && lastError != LOW_SPACE && w.write(epoch) && w.epochCount % 10 == 0) {
                out?.flush()
                if ((dir?.usableSpace ?: Long.MAX_VALUE) < MIN_FREE_BYTES) lastError = LOW_SPACE
            }
        } catch (t: Throwable) {
            lastError = t.message ?: t.javaClass.simpleName
        }
    }

    private val onLocation: (Location) -> Unit = { loc ->
        if (approx == null && loc.accuracy < 50f) {
            approx = llhToEcef(loc.latitude, loc.longitude, loc.altitude)
        }
    }

    fun start(sessionDir: File, id: String) {
        check(!isRecording) { "Already recording" }
        sessionDir.mkdirs()
        check(sessionDir.usableSpace >= MIN_FREE_BYTES) { "Less than 500 MB of storage is free" }
        val o = BufferedWriter(FileWriter(File(sessionDir, "$id.obs.part")))
        busy += id
        sessionId = id
        dir = sessionDir
        out = o
        writer = RinexObsWriter(o)
        approx = null
        lastError = null
        jumps = ClockJumps()
        startedAtMs = System.currentTimeMillis()
        hub.addMeasurementListener(onEvent)
        hub.addLocationListener(onLocation)
        onIo { finalizeOrphans(sessionDir) }
    }

    fun status(): Map<String, Any?> = mapOf(
        "recording" to isRecording,
        "sessionId" to sessionId,
        "epochs" to (writer?.epochCount ?: 0),
        "startedAt" to (if (isRecording) startedAtMs else null),
        "error" to lastError,
    )

    /**
     * Selesaikan rekaman. [done] (di thread [io]) menerima info file, null bila
     * tidak merekam, atau error.
     */
    fun stop(done: (kotlin.Result<Map<String, Any?>?>) -> Unit) {
        val id = sessionId ?: return done(kotlin.Result.success(null))
        hub.removeMeasurementListener(onEvent)
        hub.removeLocationListener(onLocation)
        val w = writer!!
        val o = out
        val folder = dir
        val xyz = approx
        val error = lastError
        writer = null
        out = null
        io.execute {
            done(runCatching {
                o?.close()
                val obs = File(folder, "$id.obs")
                assemble(File(folder, "$id.obs.part"), obs, w.header(meta(id, xyz)))
                mapOf(
                    "sessionId" to id,
                    "obsPath" to obs.absolutePath,
                    "epochs" to w.epochCount,
                    "systems" to w.systems.toList(),
                    "deviceModel" to deviceModel(),
                    "error" to error,
                )
            }.also { busy -= id })
        }
        sessionId = null
    }

    /** `.part` tanpa sesi aktif → `.obs` dengan header semua sistem. */
    fun finalizeOrphans(sessionDir: File) {
        sessionDir.listFiles { f -> f.name.endsWith(".obs.part") }?.forEach { part ->
            val id = part.name.removeSuffix(".obs.part")
            if (id in busy) return@forEach
            val firstEpoch = part.useLines { lines -> lines.firstOrNull { it.startsWith("> ") } }
            if (firstEpoch == null) {
                part.delete()
                return@forEach
            }
            val header = RinexObsWriter.recoveryHeader(meta(id, null), firstEpoch)
            assemble(part, File(sessionDir, "$id.obs"), header)
        }
    }

    private fun assemble(part: File, obs: File, header: String) {
        obs.bufferedWriter().use { w ->
            w.write(header)
            if (part.exists()) part.bufferedReader().use { it.copyTo(w) }
        }
        part.delete()
    }

    private fun meta(id: String, xyz: DoubleArray?) = RinexObsWriter.Meta(
        markerName = id,
        receiverModel = deviceModel(),
        receiverVersion = "Android ${Build.VERSION.RELEASE}",
        approxXyz = xyz,
        runDateUtc = LocalDateTime.now(ZoneOffset.UTC),
    )

    private fun deviceModel() = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
}

/** GnssMeasurement/GnssClock (android.*) → data murni converter. */
object RawGnssAdapter {
    fun clock(c: GnssClock) = GnssObsConverter.Clock(
        timeNanos = c.timeNanos,
        fullBiasNanos = if (c.hasFullBiasNanos()) c.fullBiasNanos else null,
        biasNanos = if (c.hasBiasNanos()) c.biasNanos else 0.0,
        leapSecond = if (c.hasLeapSecond()) c.leapSecond else null,
        discontinuityCount = c.hardwareClockDiscontinuityCount,
    )

    fun meas(m: GnssMeasurement): GnssObsConverter.Meas? {
        val sys = GnssCodes.constellation(m.constellationType) ?: return null
        return GnssObsConverter.Meas(
            sys = sys,
            svid = m.svid,
            timeOffsetNanos = m.timeOffsetNanos,
            state = m.state,
            receivedSvTimeNanos = m.receivedSvTimeNanos,
            receivedSvTimeUncertaintyNanos = m.receivedSvTimeUncertaintyNanos,
            cn0 = m.cn0DbHz,
            pseudorangeRateMps = m.pseudorangeRateMetersPerSecond,
            adrState = m.accumulatedDeltaRangeState,
            adrMeters = m.accumulatedDeltaRangeMeters,
            carrierFrequencyHz = if (m.hasCarrierFrequencyHz()) m.carrierFrequencyHz.toDouble() else null,
            codeType = if (Build.VERSION.SDK_INT >= 29 && m.hasCodeType()) m.codeType else null,
        )
    }
}
