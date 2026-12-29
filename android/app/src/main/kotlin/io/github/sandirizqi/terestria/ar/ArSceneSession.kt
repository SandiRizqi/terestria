package io.github.sandirizqi.terestria.ar

import android.app.Activity
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.Surface
import com.google.ar.core.Config
import com.google.ar.core.Frame
import com.google.ar.core.Plane
import com.google.ar.core.Session
import com.google.ar.core.TrackingFailureReason
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.CameraNotAvailableException
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Satu sesi ARCore yang digambar ke Texture Flutter, di thread sendiri. Semua panggilan ARCore dan
 * GL terjadi di thread itu; hasil ke Dart dikirim dari thread utama.
 *
 * Channel io.github.sandirizqi.terestria/ar_view_<id>:
 *   setMeshes({meshes: [{positions, indices, color}]}), setTransform({yaw, x, y, z}),
 *   resize({width, height}), pause(), resume(), dispose()
 * Aliran .../frames: {tracking, issue, view, projection, planes: [tinggi, luas, ...], fps}
 */
class ArSceneSession(
    private val activity: Activity,
    messenger: BinaryMessenger,
    textures: TextureRegistry,
    private var width: Int,
    private var height: Int,
    private val onDisposed: (ArSceneSession) -> Unit,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler, TextureRegistry.SurfaceProducer.Callback {

    private val session = Session(activity).apply {
        configure(Config(this).apply {
            planeFindingMode = Config.PlaneFindingMode.HORIZONTAL
            lightEstimationMode = Config.LightEstimationMode.DISABLED
            focusMode = Config.FocusMode.AUTO
            updateMode = Config.UpdateMode.BLOCKING
        })
    }
    // `also`, bukan `apply`: di dalam `apply`, width dan height terbaca sebagai milik producer (1x1).
    private val producer = textures.createSurfaceProducer().also { it.setSize(width, height) }
    val id: Long = producer.id()

    private val methods = MethodChannel(messenger, "${ArViewPlugin.VIEW}_$id")
    private val events = EventChannel(messenger, "${ArViewPlugin.VIEW}_$id/frames")
    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("ar-render").apply { start() }
    private val gl = Handler(thread.looper)
    private val renderer = ArRenderer()

    // Thread utama
    private var sink: EventChannel.EventSink? = null
    private var disposed = false

    /** Galat yang terjadi sebelum Dart mendengarkan aliran, dikirim saat [onListen]. */
    private var lastError: Pair<String, String>? = null

    // Thread GL
    private var running = false
    private var frames = 0
    private var fpsStart = 0L
    private var fps = 0.0

    init {
        producer.setCallback(this)
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
        val surface = producer.surface
        onGl {
            renderer.attach(surface)
            session.setCameraTextureName(renderer.cameraTexture)
            start()
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setMeshes" -> {
                val meshes = call.argument<List<Map<String, Any>>>("meshes").orEmpty().mapNotNull(ArMesh::from)
                onGl { renderer.meshes = meshes }
            }
            "setTransform" -> {
                val value = { key: String -> call.argument<Number>(key)?.toFloat() ?: 0f }
                val (yaw, x, y, z) = listOf("yaw", "x", "y", "z").map(value)
                onGl { renderer.place(yaw, x, y, z) }
            }
            "resize" -> {
                width = call.argument<Int>("width") ?: width
                height = call.argument<Int>("height") ?: height
                producer.setSize(width, height)
                val surface = producer.surface
                onGl { renderer.attach(surface) }
            }
            "pause" -> onGl { stop() }
            "resume" -> onGl { start() }
            "dispose" -> dispose()
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        this.sink = sink
        lastError?.let { (code, message) -> sink.error(code, message, null) }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onSurfaceAvailable() {
        if (disposed) return
        val surface = producer.surface
        onGl { renderer.attach(surface) }
    }

    override fun onSurfaceCleanup() {
        onGl { renderer.detach() }
    }

    /**
     * Mesin Flutter akan dilepas tanpa Dart sempat memanggil dispose (app ditutup sistem). Tunggu
     * gambar terakhir selesai: gambar yang tiba setelah mesin lepas membuat app crash.
     */
    fun disposeNow() {
        if (disposed) return
        val stopped = CountDownLatch(1)
        gl.post {
            quietly { stop() }
            quietly { renderer.detach() }
            stopped.countDown()
        }
        stopped.await(2, TimeUnit.SECONDS)
        producer.release()
        dispose(releaseProducer = false)
    }

    private fun dispose(releaseProducer: Boolean = true) {
        if (disposed) return
        disposed = true
        sink = null
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        gl.post {
            quietly { stop() }
            quietly { renderer.release() }
            quietly { session.close() }
            if (releaseProducer) main.post { producer.release() }
            thread.quitSafely()
        }
        onDisposed(this)
    }

    /**
     * Jalankan [work] di thread GL. Galat di thread itu akan menutup seluruh app, padahal user bisa
     * sedang mengisi data: sesi dihentikan dan galatnya dikirim ke Dart.
     */
    private fun onGl(work: () -> Unit) {
        gl.post { guarded(work) }
    }

    private fun guarded(work: () -> Unit): Boolean {
        try {
            work()
            return true
        } catch (e: Exception) {
            Log.e("ArSceneSession", "Camera view stopped", e)
            quietly { stop() }
            fail(
                when (e) {
                    is CameraNotAvailableException -> "cameraUnavailable"
                    is SecurityException -> "cameraDenied"
                    else -> "sessionFailed"
                }, e)
            return false
        }
    }

    /** Untuk pembersihan: langkah berikutnya tetap jalan walau yang ini gagal. */
    private fun quietly(work: () -> Unit) {
        try {
            work()
        } catch (e: Exception) {
            Log.w("ArSceneSession", "Cleanup failed", e)
        }
    }

    private fun start() {
        if (running) return
        session.resume()
        running = true
        main.post { lastError = null }
        frames = 0
        fpsStart = SystemClock.elapsedRealtime()
        gl.post(loop)
    }

    private fun stop() {
        if (!running) return
        running = false
        gl.removeCallbacks(loop)
        session.pause()
    }

    private val loop = object : Runnable {
        override fun run() {
            if (!running) return
            if (!guarded { if (renderer.ready) draw() }) return
            // update() menunggu frame kamera berikutnya, jadi putaran ini mengikuti laju kamera.
            if (renderer.ready) gl.post(this) else gl.postDelayed(this, 100)
        }
    }

    private fun draw() {
        session.setDisplayGeometry(displayRotation(), renderer.width, renderer.height)
        val frame = session.update()
        renderer.draw(frame)
        frames++
        val now = SystemClock.elapsedRealtime()
        if (now - fpsStart >= 1000) {
            fps = frames * 1000.0 / (now - fpsStart)
            frames = 0
            fpsStart = now
        }
        val message = describe(frame)
        main.post { sink?.success(message) }
    }

    @Suppress("DEPRECATION")
    private fun displayRotation(): Int = activity.windowManager?.defaultDisplay?.rotation ?: Surface.ROTATION_0

    private fun describe(frame: Frame): Map<String, Any?> {
        val camera = frame.camera
        val planes = session.getAllTrackables(Plane::class.java)
            .filter { it.type == Plane.Type.HORIZONTAL_UPWARD_FACING && it.trackingState == TrackingState.TRACKING && it.subsumedBy == null }
            .flatMap { listOf(it.centerPose.ty().toDouble(), (it.extentX * it.extentZ).toDouble()) }
        val issue = if (camera.trackingState == TrackingState.TRACKING) null else when (camera.trackingFailureReason) {
            TrackingFailureReason.NONE -> "initializing"
            TrackingFailureReason.EXCESSIVE_MOTION -> "motion"
            TrackingFailureReason.INSUFFICIENT_LIGHT -> "light"
            TrackingFailureReason.INSUFFICIENT_FEATURES -> "features"
            else -> "other"
        }
        return mapOf(
            "tracking" to when (camera.trackingState) {
                TrackingState.TRACKING -> "normal"
                TrackingState.PAUSED -> "limited"
                else -> "none"
            },
            "issue" to issue,
            "view" to doubles(renderer.view),
            "projection" to doubles(renderer.projection),
            "planes" to planes.toDoubleArray(),
            "fps" to fps,
        )
    }

    private fun doubles(m: FloatArray) = DoubleArray(m.size) { m[it].toDouble() }

    private fun fail(code: String, e: Exception) {
        main.post {
            lastError = code to e.toString()
            sink?.error(code, e.toString(), null)
        }
    }
}
