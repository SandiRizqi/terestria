package io.github.sandirizqi.terestria.ar

import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLExt
import android.opengl.EGLSurface
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.Matrix
import android.view.Surface
import com.google.ar.core.Coordinates2d
import com.google.ar.core.Frame
import com.google.ar.core.TrackingState
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.nio.IntBuffer

/** Segitiga satu warna dari Dart; lihat `ar_mesh.dart`. */
class ArMesh private constructor(val positions: FloatBuffer, val indices: IntBuffer, val count: Int, val color: FloatArray) {
    companion object {
        fun from(m: Map<String, Any>): ArMesh? {
            val positions = m["positions"] as? FloatArray ?: return null
            val indices = m["indices"] as? IntArray ?: return null
            val argb = (m["color"] as? Number)?.toInt() ?: return null
            val points = positions.size / 3
            if (points == 0 || indices.isEmpty() || indices.any { it < 0 || it >= points }) return null
            val part = { shift: Int -> (argb shr shift and 0xFF) / 255f }
            return ArMesh(buffer(positions), buffer(indices), indices.size, floatArrayOf(part(16), part(8), part(0), part(24)))
        }

        private fun direct(bytes: Int) = ByteBuffer.allocateDirect(bytes).order(ByteOrder.nativeOrder())
        fun buffer(v: FloatArray): FloatBuffer = direct(v.size * 4).asFloatBuffer().apply { put(v); position(0) }
        private fun buffer(v: IntArray): IntBuffer = direct(v.size * 4).asIntBuffer().apply { put(v); position(0) }
    }
}

/** Menggambar kamera dan [meshes] dengan OpenGL ES 2. Semua fungsi dipanggil dari satu thread. */
class ArRenderer {
    var meshes: List<ArMesh> = emptyList()
    val view = FloatArray(16).also { Matrix.setIdentityM(it, 0) }
    val projection = FloatArray(16).also { Matrix.setIdentityM(it, 0) }
    var cameraTexture = 0
        private set
    var width = 0
        private set
    var height = 0
        private set

    /** False selama Flutter belum punya permukaan untuk digambar (mis. app di latar). */
    val ready get() = window != EGL14.EGL_NO_SURFACE

    private var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var context: EGLContext = EGL14.EGL_NO_CONTEXT
    private var config: EGLConfig? = null
    private var idle: EGLSurface = EGL14.EGL_NO_SURFACE
    private var window: EGLSurface = EGL14.EGL_NO_SURFACE

    private var cameraProgram = 0
    private var meshProgram = 0
    private val model = FloatArray(16).also { Matrix.setIdentityM(it, 0) }
    private val viewModel = FloatArray(16)
    private val mvp = FloatArray(16)

    private val corners = ArMesh.buffer(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f))
    private val cameraUv = ArMesh.buffer(FloatArray(8))
    private var uvReady = false

    fun attach(surface: Surface) {
        if (display == EGL14.EGL_NO_DISPLAY) setUp()
        detach()
        if (!surface.isValid) return
        window = EGL14.eglCreateWindowSurface(display, config, surface, intArrayOf(EGL14.EGL_NONE), 0)
        if (window == EGL14.EGL_NO_SURFACE) return
        check(EGL14.eglMakeCurrent(display, window, window, context)) { "EGL surface: ${EGL14.eglGetError()}" }
        val size = IntArray(1)
        EGL14.eglQuerySurface(display, window, EGL14.EGL_WIDTH, size, 0)
        width = size[0]
        EGL14.eglQuerySurface(display, window, EGL14.EGL_HEIGHT, size, 0)
        height = size[0]
        uvReady = false
    }

    /** Lepas permukaan; konteks dan texture kamera tetap hidup. */
    fun detach() {
        if (window == EGL14.EGL_NO_SURFACE) return
        EGL14.eglMakeCurrent(display, idle, idle, context)
        EGL14.eglDestroySurface(display, window)
        window = EGL14.EGL_NO_SURFACE
    }

    fun release() {
        if (display == EGL14.EGL_NO_DISPLAY) return
        detach()
        EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
        EGL14.eglDestroySurface(display, idle)
        EGL14.eglDestroyContext(display, context)
        EGL14.eglReleaseThread()
        display = EGL14.EGL_NO_DISPLAY
    }

    fun place(yaw: Float, x: Float, y: Float, z: Float) {
        Matrix.setIdentityM(model, 0)
        Matrix.translateM(model, 0, x, y, z)
        Matrix.rotateM(model, 0, Math.toDegrees(yaw.toDouble()).toFloat(), 0f, 1f, 0f)
    }

    fun draw(frame: Frame) {
        GLES20.glViewport(0, 0, width, height)
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
        if (frame.timestamp != 0L) drawCamera(frame)
        val camera = frame.camera
        camera.getViewMatrix(view, 0)
        camera.getProjectionMatrix(projection, 0, 0.05f, 200f)
        if (camera.trackingState == TrackingState.TRACKING) drawMeshes()
        EGL14.eglSwapBuffers(display, window)
    }

    private fun drawCamera(frame: Frame) {
        if (!uvReady || frame.hasDisplayGeometryChanged()) {
            frame.transformCoordinates2d(
                Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES, corners,
                Coordinates2d.TEXTURE_NORMALIZED, cameraUv,
            )
            uvReady = true
        }
        GLES20.glDisable(GLES20.GL_BLEND)
        GLES20.glUseProgram(cameraProgram)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, cameraTexture)
        val position = GLES20.glGetAttribLocation(cameraProgram, "position")
        val uv = GLES20.glGetAttribLocation(cameraProgram, "uv")
        GLES20.glVertexAttribPointer(position, 2, GLES20.GL_FLOAT, false, 0, corners)
        GLES20.glVertexAttribPointer(uv, 2, GLES20.GL_FLOAT, false, 0, cameraUv)
        GLES20.glEnableVertexAttribArray(position)
        GLES20.glEnableVertexAttribArray(uv)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(position)
        GLES20.glDisableVertexAttribArray(uv)
    }

    private fun drawMeshes() {
        Matrix.multiplyMM(viewModel, 0, view, 0, model, 0)
        Matrix.multiplyMM(mvp, 0, projection, 0, viewModel, 0)
        GLES20.glEnable(GLES20.GL_BLEND)
        GLES20.glBlendFuncSeparate(GLES20.GL_SRC_ALPHA, GLES20.GL_ONE_MINUS_SRC_ALPHA, GLES20.GL_ONE, GLES20.GL_ONE)
        GLES20.glUseProgram(meshProgram)
        GLES20.glUniformMatrix4fv(GLES20.glGetUniformLocation(meshProgram, "mvp"), 1, false, mvp, 0)
        val color = GLES20.glGetUniformLocation(meshProgram, "color")
        val position = GLES20.glGetAttribLocation(meshProgram, "position")
        GLES20.glEnableVertexAttribArray(position)
        for (mesh in meshes) {
            GLES20.glUniform4fv(color, 1, mesh.color, 0)
            GLES20.glVertexAttribPointer(position, 3, GLES20.GL_FLOAT, false, 0, mesh.positions)
            GLES20.glDrawElements(GLES20.GL_TRIANGLES, mesh.count, GLES20.GL_UNSIGNED_INT, mesh.indices)
        }
        GLES20.glDisableVertexAttribArray(position)
    }

    private fun setUp() {
        display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        val version = IntArray(2)
        check(EGL14.eglInitialize(display, version, 0, version, 1)) { "EGL is not available" }
        val configs = arrayOfNulls<EGLConfig>(1)
        val found = IntArray(1)
        // ES 3: indeks 32 bit tanpa ekstensi; semua perangkat ARCore mendukungnya.
        EGL14.eglChooseConfig(
            display,
            intArrayOf(
                EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_RENDERABLE_TYPE, EGLExt.EGL_OPENGL_ES3_BIT_KHR,
                EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT or EGL14.EGL_PBUFFER_BIT, EGL14.EGL_NONE,
            ),
            0, configs, 0, 1, found, 0,
        )
        config = checkNotNull(configs[0]) { "No EGL config" }
        context = EGL14.eglCreateContext(
            display, config, EGL14.EGL_NO_CONTEXT, intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE), 0)
        check(context != EGL14.EGL_NO_CONTEXT) { "No OpenGL ES 3 context: ${EGL14.eglGetError()}" }
        idle = EGL14.eglCreatePbufferSurface(
            display, config, intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0)
        check(EGL14.eglMakeCurrent(display, idle, idle, context)) { "EGL surface: ${EGL14.eglGetError()}" }

        val name = IntArray(1)
        GLES20.glGenTextures(1, name, 0)
        cameraTexture = name[0]
        val target = GLES11Ext.GL_TEXTURE_EXTERNAL_OES
        GLES20.glBindTexture(target, cameraTexture)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)

        cameraProgram = program(
            "attribute vec4 position; attribute vec2 uv; varying vec2 at;" +
                "void main() { gl_Position = position; at = uv; }",
            "#extension GL_OES_EGL_image_external : require\n" +
                "precision mediump float; varying vec2 at; uniform samplerExternalOES camera;" +
                "void main() { gl_FragColor = texture2D(camera, at); }",
        )
        meshProgram = program(
            "uniform mat4 mvp; attribute vec4 position; void main() { gl_Position = mvp * position; }",
            "precision mediump float; uniform vec4 color; void main() { gl_FragColor = color; }",
        )
    }

    private fun program(vertex: String, fragment: String): Int {
        val program = GLES20.glCreateProgram()
        for ((type, source) in listOf(GLES20.GL_VERTEX_SHADER to vertex, GLES20.GL_FRAGMENT_SHADER to fragment)) {
            val shader = GLES20.glCreateShader(type)
            GLES20.glShaderSource(shader, source)
            GLES20.glCompileShader(shader)
            GLES20.glAttachShader(program, shader)
        }
        GLES20.glLinkProgram(program)
        val linked = IntArray(1)
        GLES20.glGetProgramiv(program, GLES20.GL_LINK_STATUS, linked, 0)
        check(linked[0] != 0) { "Shader: ${GLES20.glGetProgramInfoLog(program)}" }
        return program
    }
}
