package io.github.sandirizqi.terestria.rawgnss

import android.annotation.SuppressLint
import android.content.Context
import android.location.GnssMeasurementRequest
import android.location.GnssMeasurementsEvent
import android.location.GnssStatus
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper

/**
 * Satu titik pendaftaran GNSS untuk semua pemakai raw GNSS (probe kemampuan,
 * stream satelit, perekam RINEX, mesin RTK).
 *
 * - Raw measurement hanya mengalir bila mesin GNSS menyala, jadi selama ada
 *   pendengar hub meminta update lokasi GPS_PROVIDER (listener kosong).
 * - Android 12+ (API 31): measurement diminta dengan full tracking agar
 *   carrier phase tidak terputus duty cycling.
 * - Semua callback berjalan di main looper.
 *
 * Pemanggil wajib sudah memegang izin ACCESS_FINE_LOCATION.
 */
class GnssHub(context: Context) {
    private val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val main = Handler(Looper.getMainLooper())

    private val measurementListeners = mutableListOf<(GnssMeasurementsEvent) -> Unit>()
    private val measurementStatusListeners = mutableListOf<(Int) -> Unit>()
    private val statusListeners = mutableListOf<(GnssStatus) -> Unit>()
    private val locationListeners = mutableListOf<(Location) -> Unit>()

    private var registered = false

    private val locationListener = object : LocationListener {
        override fun onLocationChanged(location: Location) {
            locationListeners.toList().forEach { it(location) }
        }
        @Deprecated("Deprecated in Java")
        override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
        override fun onProviderEnabled(provider: String) {}
        override fun onProviderDisabled(provider: String) {}
    }

    private val measurementCallback = object : GnssMeasurementsEvent.Callback() {
        override fun onGnssMeasurementsReceived(event: GnssMeasurementsEvent) {
            measurementListeners.toList().forEach { it(event) }
        }
        override fun onStatusChanged(status: Int) {
            measurementStatusListeners.toList().forEach { it(status) }
        }
    }

    private val statusCallback = object : GnssStatus.Callback() {
        override fun onSatelliteStatusChanged(status: GnssStatus) {
            statusListeners.toList().forEach { it(status) }
        }
    }

    val isGpsEnabled: Boolean
        get() = lm.isProviderEnabled(LocationManager.GPS_PROVIDER)

    /** Chip menyatakan mendukung raw measurement (Android 12+). */
    val reportsMeasurements: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && lm.gnssCapabilities.hasMeasurements()

    fun addMeasurementListener(
        onEvent: (GnssMeasurementsEvent) -> Unit,
        onStatus: (Int) -> Unit = {},
    ) {
        measurementListeners += onEvent
        measurementStatusListeners += onStatus
        ensureRegistered()
    }

    fun removeMeasurementListener(onEvent: (GnssMeasurementsEvent) -> Unit, onStatus: (Int) -> Unit = {}) {
        measurementListeners -= onEvent
        measurementStatusListeners -= onStatus
        releaseIfIdle()
    }

    fun addStatusListener(l: (GnssStatus) -> Unit) {
        statusListeners += l
        ensureRegistered()
    }

    fun removeStatusListener(l: (GnssStatus) -> Unit) {
        statusListeners -= l
        releaseIfIdle()
    }

    fun addLocationListener(l: (Location) -> Unit) {
        locationListeners += l
        ensureRegistered()
    }

    fun removeLocationListener(l: (Location) -> Unit) {
        locationListeners -= l
        releaseIfIdle()
    }

    /** Lepas semua pendengar; GPS berhenti. */
    fun releaseAll() {
        measurementListeners.clear()
        measurementStatusListeners.clear()
        statusListeners.clear()
        locationListeners.clear()
        releaseIfIdle()
    }

    private fun idle() = measurementListeners.isEmpty() && statusListeners.isEmpty() &&
        locationListeners.isEmpty()

    @SuppressLint("MissingPermission")
    private fun ensureRegistered() {
        if (registered) return
        registered = true
        lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 1000L, 0f, locationListener, Looper.getMainLooper())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val request = GnssMeasurementRequest.Builder().setFullTracking(true).build()
            lm.registerGnssMeasurementsCallback(request, { r -> main.post(r) }, measurementCallback)
        } else {
            @Suppress("DEPRECATION")
            lm.registerGnssMeasurementsCallback(measurementCallback, main)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            lm.registerGnssStatusCallback({ r -> main.post(r) }, statusCallback)
        } else {
            @Suppress("DEPRECATION")
            lm.registerGnssStatusCallback(statusCallback, main)
        }
    }

    private fun releaseIfIdle() {
        if (!registered || !idle()) return
        registered = false
        lm.unregisterGnssMeasurementsCallback(measurementCallback)
        lm.unregisterGnssStatusCallback(statusCallback)
        lm.removeUpdates(locationListener)
    }
}
