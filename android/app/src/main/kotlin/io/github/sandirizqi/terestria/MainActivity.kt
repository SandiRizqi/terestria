package io.github.sandirizqi.terestria

import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity: FlutterActivity() {
    private val CHANNEL = "io.github.sandirizqi.terestria/python"
    private val mainHandler = Handler(Looper.getMainLooper())
    private var arView: io.github.sandirizqi.terestria.ar.ArViewPlugin? = null
    private var rawGnss: io.github.sandirizqi.terestria.rawgnss.RawGnssPlugin? = null

    private class RenderOutcome(
        val data: Map<String, Any>? = null,
        val code: String = "",
        val error: String? = null,
    )

    /**
     * Render satu halaman PDF ke PNG langsung di native (tanpa menyalin piksel
     * ke Dart). Kehabisan memori dikembalikan sebagai error, bukan crash.
     */
    private fun renderPdfPage(pdfPath: String, outputPath: String, pageNumber: Int, dpi: Int): RenderOutcome {
        val pdfFile = File(pdfPath)
        if (!pdfFile.exists()) return RenderOutcome(code = "FILE_NOT_FOUND", error = "PDF file not found")
        var fd: ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        var page: PdfRenderer.Page? = null
        var bitmap: Bitmap? = null
        return try {
            fd = ParcelFileDescriptor.open(pdfFile, ParcelFileDescriptor.MODE_READ_ONLY)
            renderer = PdfRenderer(fd)
            if (pageNumber >= renderer.pageCount) {
                return RenderOutcome(code = "INVALID_PAGE", error = "Page $pageNumber does not exist")
            }
            page = renderer.openPage(pageNumber)
            val scale = dpi / 72f
            val width = (page.width * scale).toInt()
            val height = (page.height * scale).toInt()
            if (width <= 0 || height <= 0) {
                return RenderOutcome(code = "INVALID_SIZE", error = "Invalid page size ${width}x$height")
            }
            bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            val outputFile = File(outputPath)
            outputFile.parentFile?.mkdirs()
            FileOutputStream(outputFile).use { out -> bitmap.compress(Bitmap.CompressFormat.PNG, 100, out) }
            RenderOutcome(
                data = mapOf(
                    "success" to true,
                    "outputPath" to outputPath,
                    "width" to width,
                    "height" to height,
                    "dpi" to dpi,
                )
            )
        } catch (e: OutOfMemoryError) {
            RenderOutcome(code = "OUT_OF_MEMORY", error = "Not enough memory to render the page at $dpi DPI")
        } catch (e: Throwable) {
            RenderOutcome(code = "CONVERSION_ERROR", error = e.message ?: e.javaClass.simpleName)
        } finally {
            bitmap?.recycle()
            try { page?.close() } catch (_: Throwable) {}
            try { renderer?.close() } catch (_: Throwable) {}
            try { fd?.close() } catch (_: Throwable) {}
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        arView?.dispose()
        arView = null
        rawGnss?.dispose()
        rawGnss = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // GraphHopper offline routing
        RoutingPlugin(applicationContext).register(flutterEngine.dartExecutor.binaryMessenger)

        // Free storage & battery optimization status (field readiness)
        DeviceHealthPlugin(applicationContext).register(flutterEngine.dartExecutor.binaryMessenger)

        // Basemap PDF per tile (tasks/spec-pdf-tiles.md)
        PdfTilesPlugin().register(flutterEngine.dartExecutor.binaryMessenger)

        // Camera view (tasks/spec-locimap-131.md `camera-view`)
        arView = io.github.sandirizqi.terestria.ar.ArViewPlugin(this)
            .also { it.register(flutterEngine.dartExecutor.binaryMessenger, flutterEngine.renderer) }

        // Raw GNSS / Phone RTK (SPEC.md)
        rawGnss = io.github.sandirizqi.terestria.rawgnss.RawGnssPlugin(applicationContext)
            .also { it.register(flutterEngine.dartExecutor.binaryMessenger) }
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "initializePython" -> {
                    // Python is no longer used, return false or error
                    result.error("NOT_SUPPORTED", "Python is no longer supported in this app", null)
                }
                
                "runPythonCode" -> {
                    // Python is no longer used, return error
                    result.error("NOT_SUPPORTED", "Python is no longer supported in this app", null)
                }
                
                "callPythonFunction" -> {
                    // Python is no longer used, return error
                    result.error("NOT_SUPPORTED", "Python is no longer supported in this app", null)
                }
                
                "pdfToImage" -> {
                    val pdfPath = call.argument<String>("pdfPath")
                    val outputPath = call.argument<String>("outputPath")
                    val pageNumber = call.argument<Int>("page") ?: 0
                    val dpi = call.argument<Int>("dpi") ?: 150
                    if (pdfPath == null || outputPath == null) {
                        result.error("INVALID_ARGS", "PDF path and output path are required", null)
                        return@setMethodCallHandler
                    }
                    // Render di thread latar: halaman besar butuh detik-an dan
                    // bitmap besar; UI tidak boleh macet.
                    Thread {
                        val outcome = renderPdfPage(pdfPath, outputPath, pageNumber, dpi)
                        mainHandler.post {
                            if (outcome.error == null) result.success(outcome.data)
                            else result.error(outcome.code, outcome.error, null)
                        }
                    }.start()
                }
                
                else -> {
                    result.notImplemented()
                }
            }
        }
    }
}
