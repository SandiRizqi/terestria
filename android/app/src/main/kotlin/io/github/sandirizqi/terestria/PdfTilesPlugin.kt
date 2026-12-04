package io.github.sandirizqi.terestria

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicInteger

/**
 * Render basemap PDF per tile (tasks/spec-pdf-tiles.md §2.5).
 *
 * Channel: io.github.sandirizqi.terestria/pdf_tiles
 *   open({path}) → {docId, pages: [{widthPts, heightPts}]}
 *   renderTile({docId, page, left, top, width, height, sizePx}) → PNG bytes
 *     area dalam pt halaman, origin kiri-atas; bagian di luar halaman transparan
 *   close({docId})
 * Error codes: FILE_NOT_FOUND, INVALID_DOC, INVALID_PAGE, OUT_OF_MEMORY, RENDER_ERROR.
 *
 * PdfRenderer tidak thread-safe → setiap dokumen punya satu thread sendiri;
 * semua kerja di thread itu, hasil dikirim di main thread.
 */
class PdfTilesPlugin : MethodCallHandler {

    companion object {
        const val CHANNEL = "io.github.sandirizqi.terestria/pdf_tiles"
    }

    private class Doc(
        val executor: ExecutorService,
        val fd: ParcelFileDescriptor,
        val renderer: PdfRenderer,
    ) {
        /** Dipakai ulang antar tile (ukuran sama) agar tidak alokasi tiap tile. */
        var bitmap: Bitmap? = null
    }

    private val docs = HashMap<Int, Doc>()
    private val nextId = AtomicInteger(1)
    private val main = Handler(Looper.getMainLooper())

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "open" -> open(call, result)
            "renderTile" -> renderTile(call, result)
            "close" -> close(call, result)
            else -> result.notImplemented()
        }
    }

    private fun reply(result: Result, block: () -> Any?) {
        val outcome: Any? = try {
            block()
        } catch (e: OutOfMemoryError) {
            PluginError("OUT_OF_MEMORY", "Not enough memory to render the tile")
        } catch (e: PluginError) {
            e
        } catch (e: Throwable) {
            PluginError("RENDER_ERROR", e.message ?: e.javaClass.simpleName)
        }
        main.post {
            if (outcome is PluginError) result.error(outcome.code, outcome.message, null)
            else result.success(outcome)
        }
    }

    private class PluginError(val code: String, override val message: String) : Exception(message)

    private fun open(call: MethodCall, result: Result) {
        val path = call.argument<String>("path")
        if (path == null) {
            result.error("INVALID_ARGS", "path is required", null)
            return
        }
        val executor = Executors.newSingleThreadExecutor()
        executor.execute {
            reply(result) {
                val file = File(path)
                if (!file.exists()) {
                    executor.shutdown()
                    throw PluginError("FILE_NOT_FOUND", "PDF file not found")
                }
                val fd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
                val renderer = try {
                    PdfRenderer(fd)
                } catch (e: Throwable) {
                    fd.close()
                    executor.shutdown()
                    throw PluginError("RENDER_ERROR", "The PDF could not be opened: ${e.message}")
                }
                val pages = (0 until renderer.pageCount).map { i ->
                    renderer.openPage(i).use { p ->
                        mapOf("widthPts" to p.width.toDouble(), "heightPts" to p.height.toDouble())
                    }
                }
                val id = nextId.getAndIncrement()
                synchronized(docs) { docs[id] = Doc(executor, fd, renderer) }
                mapOf("docId" to id, "pages" to pages)
            }
        }
    }

    private fun renderTile(call: MethodCall, result: Result) {
        val id = call.argument<Int>("docId") ?: -1
        val doc = synchronized(docs) { docs[id] }
        if (doc == null) {
            result.error("INVALID_DOC", "Document $id is not open", null)
            return
        }
        val pageIndex = call.argument<Int>("page") ?: 0
        val left = (call.argument<Double>("left") ?: 0.0).toFloat()
        val top = (call.argument<Double>("top") ?: 0.0).toFloat()
        val width = (call.argument<Double>("width") ?: 0.0).toFloat()
        val height = (call.argument<Double>("height") ?: 0.0).toFloat()
        val size = call.argument<Int>("sizePx") ?: 512
        try {
            doc.executor.execute { renderOn(doc, result, pageIndex, left, top, width, height, size) }
        } catch (e: RejectedExecutionException) {
            result.error("INVALID_DOC", "Document $id is closed", null)
        }
    }

    private fun renderOn(
        doc: Doc, result: Result, pageIndex: Int,
        left: Float, top: Float, width: Float, height: Float, size: Int,
    ) {
        run {
            reply(result) {
                if (pageIndex < 0 || pageIndex >= doc.renderer.pageCount) {
                    throw PluginError("INVALID_PAGE", "Page $pageIndex does not exist")
                }
                if (width <= 0f || height <= 0f || size <= 0) {
                    throw PluginError("RENDER_ERROR", "Invalid tile area")
                }
                val bmp = doc.bitmap?.takeIf { it.width == size && it.height == size }
                    ?: Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888).also {
                        doc.bitmap?.recycle()
                        doc.bitmap = it
                    }
                bmp.eraseColor(Color.TRANSPARENT)
                // Titik halaman p → (p - kiri-atas area) × skala.
                val m = Matrix()
                m.setTranslate(-left, -top)
                m.postScale(size / width, size / height)
                doc.renderer.openPage(pageIndex).use { page ->
                    page.render(bmp, null, m, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                }
                val out = ByteArrayOutputStream()
                bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
                out.toByteArray()
            }
        }
    }

    private fun close(call: MethodCall, result: Result) {
        val id = call.argument<Int>("docId") ?: -1
        val doc = synchronized(docs) { docs.remove(id) }
        if (doc == null) {
            result.success(null)
            return
        }
        // Lewat executor dokumen: menunggu render yang sedang berjalan selesai.
        doc.executor.execute {
            try {
                doc.bitmap?.recycle()
                doc.renderer.close()
                doc.fd.close()
            } catch (_: Throwable) {
            }
            main.post { result.success(null) }
        }
        doc.executor.shutdown()
    }
}
