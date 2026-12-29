package io.github.sandirizqi.terestria.ar

import android.app.Activity
import com.google.ar.core.ArCoreApk
import com.google.ar.core.exceptions.FatalException
import com.google.ar.core.exceptions.UnavailableDeviceNotCompatibleException
import com.google.ar.core.exceptions.UnavailableException
import com.google.ar.core.exceptions.UnavailableUserDeclinedInstallationException
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

/**
 * Kamera AR dengan objek peta (tasks/spec-ar-view.md (LociMap) §5). Kontrak SAMA dengan iOS
 * `ArViewPlugin.swift`; klien Dart: `ar_platform.dart`. Kode ini hanya menggambar segitiga dan
 * melaporkan pose; rute, record, dan arah utara dihitung di Dart.
 *
 * Channel: io.github.sandirizqi.terestria/ar
 *   availability() → supported | needsInstall | unsupported | unknown
 *   requestInstall() → true bila siap, false bila layar pemasangan dibuka
 *   create({width, height}) → id texture; selanjutnya lihat [ArSceneSession]
 */
class ArViewPlugin(private val activity: Activity) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "io.github.sandirizqi.terestria/ar"
        const val VIEW = "io.github.sandirizqi.terestria/ar_view"
    }

    private lateinit var messenger: BinaryMessenger
    private lateinit var textures: TextureRegistry
    private val sessions = mutableSetOf<ArSceneSession>()

    fun register(messenger: BinaryMessenger, textures: TextureRegistry) {
        this.messenger = messenger
        this.textures = textures
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    /** Dipanggil sebelum mesin Flutter dilepas. */
    fun dispose() {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(null)
        sessions.toList().forEach { it.disposeNow() }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "availability" -> ArCoreApk.getInstance().checkAvailabilityAsync(activity) { result.success(name(it)) }
            "requestInstall" -> requestInstall(result)
            "create" -> {
                val width = call.argument<Int>("width") ?: 0
                val height = call.argument<Int>("height") ?: 0
                try {
                    val session = ArSceneSession(activity, messenger, textures, width, height) { sessions.remove(it) }
                    sessions.add(session)
                    result.success(session.id)
                } catch (e: SecurityException) {
                    result.error("cameraDenied", e.message, null)
                } catch (e: UnavailableException) {
                    result.error("sessionFailed", e.toString(), null)
                } catch (e: FatalException) {
                    // Galat internal ARCore, mis. kamera belakang yang tidak dikenali.
                    result.error("sessionFailed", e.toString(), null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun requestInstall(result: MethodChannel.Result) {
        try {
            val status = ArCoreApk.getInstance().requestInstall(activity, true)
            result.success(status == ArCoreApk.InstallStatus.INSTALLED)
        } catch (e: UnavailableUserDeclinedInstallationException) {
            result.error("installDeclined", e.message, null)
        } catch (e: UnavailableDeviceNotCompatibleException) {
            result.error("unsupported", e.message, null)
        } catch (e: UnavailableException) {
            result.error("installFailed", e.toString(), null)
        }
    }

    private fun name(a: ArCoreApk.Availability): String = when (a) {
        ArCoreApk.Availability.SUPPORTED_INSTALLED -> "supported"
        ArCoreApk.Availability.SUPPORTED_APK_TOO_OLD,
        ArCoreApk.Availability.SUPPORTED_NOT_INSTALLED -> "needsInstall"
        ArCoreApk.Availability.UNSUPPORTED_DEVICE_NOT_CAPABLE -> "unsupported"
        else -> "unknown"
    }
}
