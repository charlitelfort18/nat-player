package com.natplayer.nat_player

import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val UPDATER_CHANNEL = "com.natplayer.nat_player/updater"
        private const val CAPABILITIES_CHANNEL = "com.natplayer.nat_player/device_capabilities"
        private const val EXO_VIEW_TYPE = "nat_exo_player_view"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Register native Media3 / ExoPlayer SurfaceView PlatformView
        flutterEngine
            .platformViewsController
            .registry
            .registerViewFactory(
                EXO_VIEW_TYPE,
                NatExoPlayerViewFactory(flutterEngine.dartExecutor.binaryMessenger),
            )

        // Expose hardware MediaCodecList capabilities for Jellyfin DeviceProfile
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CAPABILITIES_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "getCapabilities") {
                    result.success(DeviceCapabilitiesProbe.getCapabilities())
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "installApk") {
                    val filePath = call.argument<String>("filePath")
                    if (filePath.isNullOrEmpty()) {
                        result.error("INVALID_PATH", "APK file path is empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val file = File(filePath)
                        val uri = FileProvider.getUriForFile(
                            this,
                            "${applicationContext.packageName}.fileprovider",
                            file
                        )
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("INSTALL_ERROR", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }
}
