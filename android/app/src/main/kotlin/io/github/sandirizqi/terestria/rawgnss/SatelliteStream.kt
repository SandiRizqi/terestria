package io.github.sandirizqi.terestria.rawgnss

import android.location.GnssMeasurement
import android.location.GnssMeasurementsEvent
import android.location.GnssStatus
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.EventChannel

/**
 * EventChannel `.../raw_gnss/satellites`: snapshot satelit 1 Hz untuk layar
 * GNSS Status (SPEC.md §3.1b).
 *
 * Gabungan GnssStatus (az/el/used/ephemeris + C/N0 per sinyal) dan
 * GnssMeasurement (ADR valid, cycle slip, lock time, C/N0). Lock time dihitung
 * sendiri: detik sejak ADR valid terus-menerus tanpa reset/slip.
 */
class SatelliteStream(private val hub: GnssHub, private val hasPermission: () -> Boolean) :
    EventChannel.StreamHandler {

    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null

    private var lastStatus: GnssStatus? = null
    private var lastMeasurements: Collection<GnssMeasurement> = emptyList()
    private var lastMeasurementsAt = 0L

    /** kunci "sys-prn-band" → waktu (elapsedRealtime ms) awal lock carrier. */
    private val lockStart = HashMap<String, Long>()

    private val onStatus: (GnssStatus) -> Unit = { lastStatus = it }
    private val onMeasurements: (GnssMeasurementsEvent) -> Unit = { e ->
        lastMeasurements = e.measurements
        lastMeasurementsAt = SystemClock.elapsedRealtime()
        updateLocks(e.measurements)
    }

    private val tick = object : Runnable {
        override fun run() {
            sink?.success(snapshot())
            main.postDelayed(this, 1000L)
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        if (!hasPermission()) {
            events.error("PERMISSION", "Precise location permission is required", null)
            return
        }
        sink = events
        hub.addStatusListener(onStatus)
        hub.addMeasurementListener(onMeasurements)
        main.postDelayed(tick, 1000L)
    }

    override fun onCancel(arguments: Any?) {
        main.removeCallbacks(tick)
        hub.removeStatusListener(onStatus)
        hub.removeMeasurementListener(onMeasurements)
        sink = null
        lastStatus = null
        lastMeasurements = emptyList()
        lockStart.clear()
    }

    private fun updateLocks(ms: Collection<GnssMeasurement>) {
        val now = SystemClock.elapsedRealtime()
        val seen = HashSet<String>()
        for (m in ms) {
            val key = keyOf(m) ?: continue
            seen += key
            val st = m.accumulatedDeltaRangeState
            val valid = st and GnssMeasurement.ADR_STATE_VALID != 0
            val broken = st and (GnssMeasurement.ADR_STATE_RESET or GnssMeasurement.ADR_STATE_CYCLE_SLIP) != 0
            if (!valid || broken) lockStart.remove(key) else lockStart.putIfAbsent(key, now)
        }
        lockStart.keys.retainAll(seen)
    }

    private fun keyOf(m: GnssMeasurement): String? {
        val sys = GnssCodes.constellation(m.constellationType) ?: return null
        val hz = if (m.hasCarrierFrequencyHz()) m.carrierFrequencyHz.toDouble() else null
        return "$sys-${m.svid}-${GnssCodes.band(sys, hz)}"
    }

    private fun snapshot(): Map<String, Any> {
        val now = SystemClock.elapsedRealtime()
        // sys-prn → satelit; sys-prn → (band → sinyal)
        val sats = LinkedHashMap<String, MutableMap<String, Any>>()
        val signals = HashMap<String, LinkedHashMap<String, MutableMap<String, Any>>>()

        lastStatus?.let { st ->
            for (i in 0 until st.satelliteCount) {
                val sys = GnssCodes.constellation(st.getConstellationType(i)) ?: continue
                val prn = st.getSvid(i)
                val id = "$sys-$prn"
                val sat = sats.getOrPut(id) {
                    mutableMapOf(
                        "sys" to sys, "prn" to prn,
                        "az" to st.getAzimuthDegrees(i).toDouble(),
                        "el" to st.getElevationDegrees(i).toDouble(),
                        "used" to false, "hasEph" to false,
                    )
                }
                if (st.usedInFix(i)) sat["used"] = true
                if (st.hasEphemerisData(i)) sat["hasEph"] = true
                val hz = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && st.hasCarrierFrequencyHz(i))
                    st.getCarrierFrequencyHz(i).toDouble() else null
                val band = GnssCodes.band(sys, hz)
                val cn0 = st.getCn0DbHz(i).toDouble()
                if (cn0 > 0) {
                    signals.getOrPut(id) { LinkedHashMap() }[band] = mutableMapOf(
                        "band" to band, "cn0" to cn0,
                        "adrValid" to false, "cycleSlip" to false, "lockSec" to 0.0,
                    )
                }
            }
        }

        if (now - lastMeasurementsAt <= 2000L) {
            for (m in lastMeasurements) {
                val sys = GnssCodes.constellation(m.constellationType) ?: continue
                val id = "$sys-${m.svid}"
                val hz = if (m.hasCarrierFrequencyHz()) m.carrierFrequencyHz.toDouble() else null
                val band = GnssCodes.band(sys, hz)
                val st = m.accumulatedDeltaRangeState
                val sig = signals.getOrPut(id) { LinkedHashMap() }.getOrPut(band) {
                    mutableMapOf("band" to band)
                }
                sig["cn0"] = m.cn0DbHz
                sig["adrValid"] = st and GnssMeasurement.ADR_STATE_VALID != 0
                sig["cycleSlip"] = st and (GnssMeasurement.ADR_STATE_RESET or GnssMeasurement.ADR_STATE_CYCLE_SLIP) != 0
                sig["lockSec"] = lockStart["$id-$band"]?.let { (now - it) / 1000.0 } ?: 0.0
                sats.getOrPut(id) {
                    mutableMapOf("sys" to sys, "prn" to m.svid, "az" to 0.0, "el" to 0.0,
                        "used" to false, "hasEph" to false)
                }
            }
        }

        for ((id, sat) in sats) sat["signals"] = signals[id]?.values?.toList() ?: emptyList<Any>()
        return mapOf("t" to System.currentTimeMillis(), "sats" to sats.values.toList())
    }
}
