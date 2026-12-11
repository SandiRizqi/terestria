package io.github.sandirizqi.terestria.rawgnss

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.GnssMeasurement
import android.location.GnssMeasurementsEvent
import android.location.GnssStatus
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

/**
 * Raw GNSS untuk Phone RTK (SPEC.md).
 *
 * Channel: io.github.sandirizqi.terestria/raw_gnss
 *   capabilities({seconds}) → {api, hasRawMeasurements, hasCarrierPhase,
 *     adrValidRatio, hasL5, constellations[], epochs, adrSats}
 *   startRecording({dir, sessionId}) / stopRecording() / recordingStatus()
 *     / finalizeOrphans({dir}) — sesi RINEX (RawGnssRecorder) + koreksi
 *     `<id>.rtcm3` selama mesin RTK jalan
 *   startRtk({host, port, mountpoint, user, password, sendGga,
 *     elevationMaskDeg}) / stopRtk() / rtkRunning() — mesin RTK (RtkEngine)
 *   loadOrbits({paths}) — berkas RINEX nav harian untuk mesin RTK
 *   reprocess({obs, base, out, orbits, elevationMaskDeg}) → {epochs, fix, float,
 *     dgps} / reprocessProgress() / cancelReprocess() — olah ulang rekaman
 *   keepAlive({on}) — jaga mesin RTK saat app di background (PhoneRtkService)
 *   remindStillOn() — notifikasi bahwa Phone RTK masih menyala
 *   → Dart: turnOffRequested() — tombol "Turn off" di notifikasi
 *   secureWrite({name, value}) / secureRead({name}) / secureDelete({name})
 *     / secureDeleteAll({name: awalan, except}) — rahasia kecil terenkripsi Keystore (SecureStore)
 *   developerSettings() → {api, developerOptions, forceFullGnss?} — forceFullGnss
 *     tidak ada bila HP menolak app membacanya
 *   openSettings({screen: 'developer' | 'about'}) → true bila layar terbuka
 * EventChannel: .../raw_gnss/solution → solusi per epoch (RtkEngine)
 * EventChannel: .../raw_gnss/satellites → {t, sats: [...]} 1 Hz (SatelliteStream)
 *
 * Error code: PERMISSION (izin lokasi presisi belum ada), LOCATION_DISABLED.
 */
class RawGnssPlugin(private val context: Context) : MethodCallHandler {

    companion object {
        const val CHANNEL = "io.github.sandirizqi.terestria/raw_gnss"
    }

    private val hub = GnssHub(context)
    private val main = Handler(Looper.getMainLooper())
    private val recorder = RawGnssRecorder(hub)
    private val rtk = RtkEngine(hub)
    private val secure = SecureStore(context)
    private val satellites = SatelliteStream(hub) { hasFineLocation() }
    private var turnOff: (() -> Unit)? = null

    fun register(messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, CHANNEL)
        channel.setMethodCallHandler(this)
        // Mesin dihentikan di sini; Dart menyusul menyimpan pilihan Off.
        turnOff = {
            main.post {
                rtk.stop()
                channel.invokeMethod("turnOffRequested", null)
            }
        }
        PhoneRtkService.onTurnOff = turnOff
        EventChannel(messenger, "$CHANNEL/satellites")
            .setStreamHandler(satellites)
        EventChannel(messenger, "$CHANNEL/solution").setStreamHandler(rtk)
    }

    /**
     * Layar app ditutup (mis. Back di Android <= 11): proses bisa tetap hidup
     * tanpa Dart, jadi semua pemakai GNSS harus dihentikan di sini.
     */
    fun dispose() {
        rtk.cancelReprocess()
        rtk.stop()
        rtk.recordBase(null)
        if (recorder.isRecording) recorder.stop {}
        satellites.onCancel(null)
        hub.releaseAll()
        // Layar baru bisa sudah terbuka sebelum yang lama ditutup: service-nya
        // milik layar baru.
        if (PhoneRtkService.onTurnOff === turnOff) {
            PhoneRtkService.onTurnOff = null
            PhoneRtkService.stop(context)
        }
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "capabilities" -> {
                if (!guard(result)) return
                val seconds = (call.argument<Int>("seconds") ?: 15).coerceIn(3, 60)
                probe(seconds, result)
            }
            "startRecording" -> {
                if (!guard(result)) return
                val dir = call.argument<String>("dir")
                val id = call.argument<String>("sessionId")
                if (dir == null || id == null || !id.matches(Regex("[A-Za-z0-9_-]+"))) {
                    result.error("BAD_ARGS", "dir and a safe sessionId are required", null)
                    return
                }
                if (recorder.isRecording) {
                    result.error("BUSY", "A recording is already running", null)
                    return
                }
                try {
                    recorder.start(java.io.File(dir), id)
                    rtk.recordBase(java.io.File(dir, "$id.rtcm3").absolutePath)
                    result.success(recorder.status())
                } catch (t: Throwable) {
                    result.error("IO", t.message ?: "Could not start recording", null)
                }
            }
            "stopRecording" -> {
                rtk.recordBase(null)
                recorder.stop { r -> main.post {
                    r.fold({ result.success(it) },
                        { result.error("IO", it.message ?: "Could not finish recording", null) })
                } }
            }
            "recordingStatus" -> result.success(recorder.status())
            "startRtk" -> {
                if (!guard(result)) return
                try {
                    rtk.start(
                        RtkEngine.Config(
                            host = call.argument<String>("host") ?: "",
                            port = call.argument<Int>("port") ?: 2101,
                            mountpoint = call.argument<String>("mountpoint") ?: "",
                            user = call.argument<String>("user") ?: "",
                            password = call.argument<String>("password") ?: "",
                            sendGga = call.argument<Boolean>("sendGga") ?: true,
                            elevationMaskDeg = call.argument<Double>("elevationMaskDeg") ?: 15.0,
                            seed = call.argument<Double>("lat")?.let { lat ->
                                call.argument<Double>("lon")?.let { lon -> lat to lon }
                            },
                        )
                    )
                    result.success(mapOf("running" to true))
                } catch (t: Throwable) {
                    result.error("RTK", t.message ?: "Could not start Phone RTK", null)
                }
            }
            "stopRtk" -> {
                rtk.stop()
                result.success(mapOf("running" to false))
            }
            "reprocess" -> rtk.reprocess(
                obs = call.argument<String>("obs") ?: "",
                base = call.argument<String>("base") ?: "",
                out = call.argument<String>("out") ?: "",
                orbits = call.argument<List<String>>("orbits") ?: emptyList(),
                elevationMaskDeg = call.argument<Double>("elevationMaskDeg") ?: 15.0,
            ) { r ->
                r.fold({ result.success(it) },
                    { result.error("REPROCESS", it.message ?: "Could not process the recording", null) })
            }
            "reprocessProgress" -> result.success(mapOf("progress" to rtk.reprocessProgress))
            "cancelReprocess" -> {
                rtk.cancelReprocess()
                result.success(null)
            }
            "loadOrbits" -> {
                rtk.loadOrbits(call.argument<List<String>>("paths") ?: emptyList())
                result.success(null)
            }
            "keepAlive" -> {
                val on = call.argument<Boolean>("on") ?: false
                if (!on) PhoneRtkService.stop(context)
                result.success(mapOf("on" to (on && hasFineLocation() && PhoneRtkService.start(context))))
            }
            "remindStillOn" -> {
                PhoneRtkService.remindStillOn(context)
                result.success(null)
            }
            "rtkRunning" -> result.success(mapOf("running" to rtk.isRunning))
            "developerSettings" -> result.success(developerSettings())
            "setForceFullGnss" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                result.success(setForceFullGnss(enabled))
            }
            "openSettings" -> result.success(
                mapOf("opened" to openSettings(call.argument<String>("screen") ?: "developer")))
            "secureWrite", "secureRead", "secureDelete", "secureDeleteAll" -> {
                val name = call.argument<String>("name")
                if (name == null || !name.matches(Regex("[A-Za-z0-9_.-]{1,64}"))) {
                    result.error("BAD_ARGS", "a safe name is required", null)
                    return
                }
                try {
                    when (call.method) {
                        "secureWrite" -> {
                            secure.write(name, call.argument<String>("value") ?: "")
                            result.success(mapOf("ok" to true))
                        }
                        "secureRead" -> result.success(mapOf("value" to secure.read(name)))
                        "secureDeleteAll" -> {
                            secure.deleteAll(name, call.argument<String>("except"))
                            result.success(mapOf("ok" to true))
                        }
                        else -> {
                            secure.delete(name)
                            result.success(mapOf("ok" to true))
                        }
                    }
                } catch (t: Throwable) {
                    result.error("SECURE", "Secure storage is not available", null)
                }
            }
            "rtkVersion" -> try {
                result.success(mapOf("version" to RtkNative.version()))
            } catch (t: Throwable) {
                result.error("UNAVAILABLE", t.message ?: "RTK engine is not available", null)
            }
            "finalizeOrphans" -> {
                val dir = call.argument<String>("dir")
                if (dir == null) {
                    result.error("BAD_ARGS", "dir is required", null)
                    return
                }
                recorder.onIo {
                    val r = runCatching { recorder.finalizeOrphans(java.io.File(dir)) }
                    main.post {
                        r.fold({ result.success(null) },
                            { result.error("IO", it.message ?: "Could not finish old recordings", null) })
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    /** Status Developer options & "Force full GNSS measurements". */
    private fun developerSettings(): Map<String, Any> {
        val cr = context.contentResolver
        val out = mutableMapOf<String, Any>(
            "api" to Build.VERSION.SDK_INT,
            "developerOptions" to
                (Settings.Global.getInt(cr, Settings.Global.DEVELOPMENT_SETTINGS_ENABLED, 0) == 1),
            "canWrite" to canWriteGlobalSettings(),
        )
        // Kunci tersembunyi (Settings.Global.ENABLE_GNSS_RAW_MEAS_FULL_TRACKING);
        // sebagian HP menolak app membacanya → tidak dilaporkan.
        try {
            val v = Settings.Global.getString(cr, "enable_gnss_raw_meas_full_tracking")
            out["forceFullGnss"] = v == "1"
        } catch (_: Throwable) {
        }
        return out
    }

    /**
     * Settings.Global hanya bisa ditulis dengan WRITE_SECURE_SETTINGS. Android
     * tidak pernah menampilkan dialog untuk izin ini; hanya bisa diberikan dari
     * komputer: adb shell pm grant <package> android.permission.WRITE_SECURE_SETTINGS
     */
    private fun canWriteGlobalSettings(): Boolean =
        context.checkSelfPermission(android.Manifest.permission.WRITE_SECURE_SETTINGS) ==
            PackageManager.PERMISSION_GRANTED

    /** Nyalakan/matikan "Force full GNSS measurements" (lihat [canWriteGlobalSettings]). */
    private fun setForceFullGnss(enabled: Boolean): Map<String, Any> {
        val cr = context.contentResolver
        return try {
            val currentValue = Settings.Global.getString(cr, "enable_gnss_raw_meas_full_tracking")
            Settings.Global.putString(cr, "enable_gnss_raw_meas_full_tracking", if (enabled) "1" else "0")
            // Verify the change
            val newValue = Settings.Global.getString(cr, "enable_gnss_raw_meas_full_tracking")
            mapOf(
                "success" to ((newValue == "1") == enabled) as Any,
                "was" to (currentValue == "1") as Any,
                "now" to (newValue == "1") as Any
            )
        } catch (e: SecurityException) {
            mapOf(
                "success" to false as Any,
                "error" to "This app may not change the setting. Turn it on in Developer options." as Any
            )
        } catch (e: Throwable) {
            mapOf(
                "success" to false as Any,
                "error" to (e.message ?: "The setting could not be changed") as Any
            )
        }
    }

    /** Buka layar Developer options / About phone; cadangan: Settings utama. */
    private fun openSettings(screen: String): Boolean {
        val action = if (screen == "about") Settings.ACTION_DEVICE_INFO_SETTINGS
        else Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS
        for (a in listOf(action, Settings.ACTION_SETTINGS)) {
            try {
                context.startActivity(Intent(a).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (_: Throwable) {
            }
        }
        return false
    }

    private fun hasFineLocation() =
        context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    /** true bila izin & GPS siap; bila tidak, [result] sudah dijawab error. */
    private fun guard(result: Result): Boolean {
        if (!hasFineLocation()) {
            result.error("PERMISSION", "Precise location permission is required", null)
            return false
        }
        if (!hub.isGpsEnabled) {
            result.error("LOCATION_DISABLED", "Turn on location (GPS) first", null)
            return false
        }
        return true
    }

    /**
     * Dengarkan measurement selama [seconds] detik (berhenti lebih awal bila
     * sudah 10 epoch, atau langsung bila status NOT_SUPPORTED).
     */
    private fun probe(seconds: Int, result: Result) {
        var epochs = 0
        var anyEvent = false // event kosong tetap bukti raw GNSS didukung
        var sats = 0 // satelit terbanyak dalam satu epoch
        var total = 0
        var adrValid = 0
        var adrSats = 0 // satelit ber-ADR valid terbanyak dalam satu epoch
        var l5 = false
        var notSupported = false
        val cons = linkedSetOf<String>()
        var done = false

        lateinit var onEvent: (GnssMeasurementsEvent) -> Unit
        lateinit var onStatus: (Int) -> Unit
        lateinit var timeout: Runnable

        fun finish() {
            if (done) return
            done = true
            main.removeCallbacks(timeout)
            hub.removeMeasurementListener(onEvent, onStatus)
            result.success(
                mapOf(
                    "api" to Build.VERSION.SDK_INT,
                    "hasRawMeasurements" to (!notSupported && epochs > 0),
                    "hasCarrierPhase" to (adrValid > 0),
                    "adrValidRatio" to (if (total == 0) 0.0 else adrValid.toDouble() / total),
                    "hasL5" to l5,
                    "constellations" to cons.toList(),
                    "epochs" to epochs,
                    "adrSats" to adrSats,
                    "measurementsSupported" to (!notSupported && (anyEvent || hub.reportsMeasurements)),
                    "sats" to sats,
                )
            )
        }

        onEvent = { event ->
            anyEvent = true
            if (event.measurements.isNotEmpty()) epochs++
            sats = maxOf(sats, event.measurements.distinctBy { it.constellationType to it.svid }.size)
            val adrThisEpoch = hashSetOf<String>()
            for (m in event.measurements) {
                total++
                if (m.accumulatedDeltaRangeState and GnssMeasurement.ADR_STATE_VALID != 0) {
                    adrValid++
                    adrThisEpoch += "${m.constellationType}:${m.svid}"
                }
                if (m.hasCarrierFrequencyHz() && GnssCodes.isLowBand(m.carrierFrequencyHz.toDouble())) l5 = true
                GnssCodes.constellation(m.constellationType)?.let { cons += it }
            }
            adrSats = maxOf(adrSats, adrThisEpoch.size)
            // ADR butuh beberapa detik untuk terkunci: berhenti awal hanya
            // bila sudah cukup satelit; selain itu tunggu sampai batas waktu.
            if (epochs >= 10 && adrSats >= 8) finish()
        }
        onStatus = { status ->
            if (status == GnssMeasurementsEvent.Callback.STATUS_NOT_SUPPORTED) {
                notSupported = true
                finish()
            }
        }
        timeout = Runnable { finish() }
        hub.addMeasurementListener(onEvent, onStatus)
        main.postDelayed(timeout, seconds * 1000L)
    }
}

/** Pemetaan kode Android GNSS → kode teks yang dipakai Dart & RINEX. */
object GnssCodes {
    /** L5/E5a/B2a = 1176.45 MHz; E5b/B2b = 1207.14; L1/E1/B1C = 1575.42; B1I 1561.098; G1 ~1602. */
    fun isLowBand(hz: Double): Boolean = hz < 1.3e9

    /**
     * Nama band dari frekuensi pembawa. Tanpa frekuensi (HP lama) dianggap
     * band L1-an konstelasi tersebut.
     */
    fun band(sys: String, hz: Double?): String {
        val f = hz ?: 1575.42e6
        val low = isLowBand(f)
        return when (sys) {
            "GPS", "QZS", "SBS" -> if (low) "L5" else "L1"
            "GAL" -> if (!low) "E1" else if (f > 1.19e9) "E5b" else "E5a"
            "BDS" -> when {
                // Dicampur dengan B2a/E5a = jarak & fase dua sinyal saling menimpa.
                low && f > 1.19e9 -> "B2b"
                low -> "B2a"
                f < 1570e6 -> "B1I"
                else -> "B1C"
            }
            "GLO" -> "G1"
            "IRN" -> "L5"
            else -> if (low) "L5" else "L1"
        }
    }

    fun constellation(type: Int): String? = when (type) {
        GnssStatus.CONSTELLATION_GPS -> "GPS"
        GnssStatus.CONSTELLATION_GLONASS -> "GLO"
        GnssStatus.CONSTELLATION_GALILEO -> "GAL"
        GnssStatus.CONSTELLATION_BEIDOU -> "BDS"
        GnssStatus.CONSTELLATION_QZSS -> "QZS"
        GnssStatus.CONSTELLATION_IRNSS -> "IRN"
        GnssStatus.CONSTELLATION_SBAS -> "SBS"
        else -> null
    }
}
