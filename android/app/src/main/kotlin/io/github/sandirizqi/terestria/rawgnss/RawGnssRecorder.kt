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

/**
 * Perekam sesi RINEX (SPEC.md §1 butir 2). Body ditulis ke `<id>.obs.part`
 * selama merekam; saat stop, header + body digabung menjadi `<id>.obs`.
 * Sisa `.part` dari app yang mati di tengah rekaman diselesaikan saat
 * [finalizeOrphans].
 */
class RawGnssRecorder(private val hub: GnssHub) {

    private var sessionId: String? = null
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
            if (epoch != null && w != null && w.write(epoch) && w.epochCount % 10 == 0) out?.flush()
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
        finalizeOrphans(sessionDir)
        val o = BufferedWriter(FileWriter(File(sessionDir, "$id.obs.part")))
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
    }

    fun status(): Map<String, Any?> = mapOf(
        "recording" to isRecording,
        "sessionId" to sessionId,
        "epochs" to (writer?.epochCount ?: 0),
        "startedAt" to (if (isRecording) startedAtMs else null),
        "error" to lastError,
    )

    /** Selesaikan rekaman. Return info file, atau null bila tidak merekam. */
    fun stop(): Map<String, Any?>? {
        val id = sessionId ?: return null
        hub.removeMeasurementListener(onEvent)
        hub.removeLocationListener(onLocation)
        val w = writer!!
        out?.close()
        val obs = File(dir, "$id.obs")
        assemble(File(dir, "$id.obs.part"), obs, w.header(meta(id, approx)))
        val result = mapOf(
            "sessionId" to id,
            "obsPath" to obs.absolutePath,
            "epochs" to w.epochCount,
            "systems" to w.systems.toList(),
            "deviceModel" to deviceModel(),
            "error" to lastError,
        )
        sessionId = null
        writer = null
        out = null
        return result
    }

    /** `.part` tanpa sesi aktif → `.obs` dengan header semua sistem. */
    fun finalizeOrphans(sessionDir: File) {
        sessionDir.listFiles { f -> f.name.endsWith(".obs.part") }?.forEach { part ->
            val id = part.name.removeSuffix(".obs.part")
            if (id == sessionId) return@forEach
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
        )
    }
}
