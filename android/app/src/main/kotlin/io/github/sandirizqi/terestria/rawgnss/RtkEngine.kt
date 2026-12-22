package io.github.sandirizqi.terestria.rawgnss

import android.location.GnssMeasurementsEvent
import android.location.Location
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel

/**
 * Phone RTK real-time (SPEC.md §1 butir 3): measurement HP → observasi
 * (GnssObsConverter) → RTKLIB (RtkNative) bersama koreksi NTRIP → solusi ke
 * EventChannel `.../raw_gnss/solution` (spec §3.1).
 *
 * Semua panggilan RtkNative di satu thread [RtkWorker]; event dikirim di main.
 */
class RtkEngine(private val hub: GnssHub) : EventChannel.StreamHandler {

    data class Config(
        val host: String,
        val port: Int,
        val mountpoint: String,
        val user: String,
        val password: String,
        val sendGga: Boolean,
        val elevationMaskDeg: Double,
        /** Posisi kasar HP (lat, lon) agar GGA bisa dikirim sejak awal. */
        val seed: Pair<Double, Double>? = null,
    ) {
        /** Path NTRIP RTKLIB; kosong bila tanpa caster (solusi single saja). */
        fun ntripPath(): String =
            if (host.isBlank() || mountpoint.isBlank()) ""
            else "$user:$password@$host:$port/$mountpoint"
    }

    /** Posisi hitungan chip HP sendiri (tanpa koreksi). */
    data class PhonePosition(
        val lat: Double, val lon: Double, val accuracy: Double, val timeMs: Long,
        val altitude: Double? = null, val speed: Double? = null,
    )

    /** Larik sejajar per sinyal untuk RtkNative.processEpoch. */
    class RoverArrays(
        val week: Int,
        val tow: Double,
        val sys: CharArray,
        val prn: IntArray,
        val code: Array<String>,
        val p: DoubleArray,
        val l: DoubleArray,
        val d: DoubleArray,
        val snr: DoubleArray,
        val lli: IntArray,
    )

    companion object {
        /** Epoch converter → larik JNI. Murni, diuji JUnit. */
        fun roverArrays(e: GnssObsConverter.Epoch): RoverArrays {
            val rows = e.obs.mapNotNull { o ->
                val ch = RinexObsWriter.SYS_CHAR[o.sys] ?: return@mapNotNull null
                val code = RinexObsWriter.signalCode(o.sys, o.band) ?: return@mapNotNull null
                if (o.sys == "GLO" && o.prn !in 1..27) return@mapNotNull null // svid FCN, bukan slot
                if (o.pseudorange == null && o.carrierCycles == null) return@mapNotNull null
                Triple(ch, code, o)
            }
            val week = Math.floorDiv(e.gpsTimeNanos, GnssObsConverter.NS_WEEK)
            val tow = (Math.floorMod(e.gpsTimeNanos, GnssObsConverter.NS_WEEK) + e.gpsTimeFracNanos) / 1e9
            return RoverArrays(
                week = week.toInt(),
                tow = tow,
                sys = CharArray(rows.size) { rows[it].first },
                prn = IntArray(rows.size) { rows[it].third.prn },
                code = Array(rows.size) { rows[it].second },
                p = DoubleArray(rows.size) { rows[it].third.pseudorange ?: Double.NaN },
                l = DoubleArray(rows.size) { rows[it].third.carrierCycles ?: Double.NaN },
                d = DoubleArray(rows.size) { rows[it].third.doppler ?: Double.NaN },
                snr = DoubleArray(rows.size) { rows[it].third.cn0 },
                lli = IntArray(rows.size) { if (rows[it].third.lossOfLock) 1 else 0 },
            )
        }

        /** Posisi GPS HP lebih lama dari ini tidak dibandingkan dengan RTK. */
        private const val PHONE_MAX_AGE_MS = 5000L

        /** Tanpa epoch HP selama ini → status tetap dikirim dari poll. */
        private const val STATUS_GAP_MS = 2500L

        private val NTRIP_STATE = mapOf(-1 to "error", 0 to "closed", 1 to "waiting", 2 to "connecting", 3 to "streaming")

        /** Hasil JNI (solusi + status) → map event untuk Dart. */
        fun solutionEvent(
            sol: DoubleArray, st: DoubleArray, message: String, baseSats: Array<String>,
            config: Config?, timeMs: Long, diagnosis: String = "", phone: PhonePosition? = null,
        ): Map<String, Any?> {
            val msgs = ArrayList<Map<String, Any>>()
            val nm = st.getOrElse(7) { 0.0 }.toInt()
            for (i in 0 until nm) {
                val type = st.getOrNull(8 + i * 2) ?: break
                val age = st.getOrNull(9 + i * 2) ?: break
                msgs += mapOf("type" to type.toInt(), "age" to age)
            }
            val baseLat = st.getOrElse(3) { 0.0 }
            val baseLon = st.getOrElse(4) { 0.0 }
            return mapOf(
                "t" to timeMs,
                "diag" to diagnosis,
                "q" to sol[0].toInt(),
                "lat" to sol[1], "lon" to sol[2], "h" to sol[3],
                "sdn" to sol[4], "sde" to sol[5], "sdu" to sol[6],
                "ns" to sol[7].toInt(), "age" to sol[8], "ratio" to sol[9],
                "gdop" to sol[10], "pdop" to sol[11], "hdop" to sol[12], "vdop" to sol[13],
                "baselineKm" to sol[14] / 1000.0,
                "nbase" to sol[15].toInt(),
                "base" to if (baseLat == 0.0 && baseLon == 0.0) null else mapOf(
                    "mountpoint" to config?.mountpoint,
                    "lat" to baseLat, "lon" to baseLon, "h" to st.getOrElse(5) { 0.0 },
                ),
                "ntrip" to mapOf(
                    "state" to (if (config?.ntripPath().isNullOrEmpty()) "off"
                        else NTRIP_STATE[st.getOrElse(0) { 0.0 }.toInt()] ?: "closed"),
                    "bytes" to st.getOrElse(1) { 0.0 }.toLong(),
                    "message" to message,
                ),
                "rtcmBps" to st.getOrElse(2) { 0.0 },
                "rtcmMsgs" to msgs,
                "baseSats" to baseSats.toList(),
                "phone" to phone?.takeIf { timeMs - it.timeMs <= PHONE_MAX_AGE_MS }?.let {
                    mapOf("lat" to it.lat, "lon" to it.lon, "acc" to it.accuracy,
                        "t" to it.timeMs, "alt" to it.altitude, "speed" to it.speed)
                },
            )
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null

    @Volatile private var config: Config? = null
    @Volatile private var lastEventMs = 0L
    private val jumps = ClockJumps()
    @Volatile private var phone: PhonePosition? = null

    /** Berkas rekaman koreksi; bertahan melewati stop/start mesin. */
    @Volatile private var baseFile = ""

    fun recordBase(path: String?) {
        baseFile = path ?: ""
        if (isRunning) worker.execute { RtkNative.recordBase(baseFile) }
    }

    /** Orbit harian ([DailyOrbits] di Dart); berlaku juga untuk start berikutnya. */
    fun loadOrbits(paths: List<String>) =
        worker.execute { RtkNative.loadOrbits(paths.toTypedArray()) }

    @Volatile private var reprocessing = false

    /** Kemajuan olah ulang 0..1. */
    val reprocessProgress get() = if (reprocessing) RtkNative.reprocessProgress() / 1000.0 else 0.0

    fun cancelReprocess() {
        if (reprocessing) RtkNative.cancelReprocess(true)
    }

    /** Olah ulang rekaman di thread mesin. [done] dipanggil di main thread. */
    fun reprocess(
        obs: String, base: String, out: String, orbits: List<String>, elevationMaskDeg: Double,
        done: (kotlin.Result<Map<String, Int>>) -> Unit,
    ) {
        worker.execute {
            val r = runCatching {
                check(!isRunning) { "Phone RTK is running" }
                RtkNative.cancelReprocess(false)
                reprocessing = true
                RtkNative.loadOrbits(orbits.toTypedArray())
                val n = IntArray(4)
                val fail = RtkNative.reprocess(obs, base, out, elevationMaskDeg, n)
                check(fail.isEmpty()) { fail }
                mapOf("epochs" to n[0], "fix" to n[1], "float" to n[2], "dgps" to n[3])
            }
            reprocessing = false
            main.post { done(r) }
        }
    }

    // Tick: jaga koneksi NTRIP walau epoch HP belum mengalir, dan tetap
    // laporkan status koreksi agar layar tidak terlihat macet.
    private val worker = RtkWorker(
        open = { c: Config ->
            RtkNative.open(c.ntripPath(), c.elevationMaskDeg, c.sendGga)
            RtkNative.recordBase(baseFile)
        },
        close = { RtkNative.close() },
    ) {
        RtkNative.poll()
        if (System.currentTimeMillis() - lastEventMs > STATUS_GAP_MS) emit(DoubleArray(16), "no GNSS signals from the phone")
    }

    val isRunning get() = worker.isRunning

    /** GPS HP → posisi kasar untuk GGA (InaCORS butuh sebelum mengirim data). */
    private val onLocation: (Location) -> Unit = { l ->
        val h = if (l.hasAltitude()) l.altitude else 0.0
        if (l.hasAccuracy()) {
            phone = PhonePosition(
                l.latitude, l.longitude, l.accuracy.toDouble(), System.currentTimeMillis(),
                if (l.hasAltitude()) l.altitude else null,
                if (l.hasSpeed()) l.speed.toDouble() else null,
            )
        }
        worker.execute { RtkNative.setApproxPosition(l.latitude, l.longitude, h) }
    }

    private val onEvent: (GnssMeasurementsEvent) -> Unit = { ev ->
        val clock = RawGnssAdapter.clock(ev.clock)
        val meas = ev.measurements.mapNotNull(RawGnssAdapter::meas)
        worker.execute { process(clock, meas) }
    }

    fun start(c: Config) {
        stop()
        cancelReprocess() // survei lebih penting daripada olah ulang
        config = c
        worker.start(c)
        c.seed?.let { (lat, lon) ->
            worker.execute { RtkNative.setApproxPosition(lat, lon, 0.0) }
        }
        hub.addMeasurementListener(onEvent)
        hub.addLocationListener(onLocation)
    }

    fun stop() {
        if (!worker.isRunning) return
        hub.removeMeasurementListener(onEvent)
        hub.removeLocationListener(onLocation)
        worker.stop()
        config = null
    }

    private fun process(clock: GnssObsConverter.Clock, meas: List<GnssObsConverter.Meas>) {
        val rejected = GnssObsConverter.rejected(clock, meas)
        val epoch = GnssObsConverter.convert(clock, meas, jumps.jumped(clock)) ?: return emit(DoubleArray(16), rejected)
        val a = roverArrays(epoch)
        val sol = RtkNative.processEpoch(a.week, a.tow, a.sys, a.prn, a.code, a.p, a.l, a.d, a.snr, a.lli)
        emit(sol, if (a.prn.isEmpty()) rejected else "$rejected | ${RtkNative.diagnosis()}")
    }

    private fun emit(sol: DoubleArray, diagnosis: String) {
        lastEventMs = System.currentTimeMillis()
        val ev = solutionEvent(
            sol, RtkNative.status(), RtkNative.statusMessage(), RtkNative.baseSatellites(),
            config, lastEventMs, diagnosis, phone,
        )
        main.post { sink?.success(ev) }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }
}
