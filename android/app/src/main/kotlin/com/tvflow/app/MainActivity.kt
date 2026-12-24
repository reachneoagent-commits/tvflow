package com.tvflow.app

import android.app.UiModeManager
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tvflow/device").setMethodCallHandler { call, result ->
            if (call.method == "isTv") {
                val ui = getSystemService(UI_MODE_SERVICE) as UiModeManager
                val pm = packageManager
                val tv = ui.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
                    pm.hasSystemFeature("android.software.leanback") ||
                    pm.hasSystemFeature("amazon.hardware.fire_tv")
                result.success(tv)
            } else if (call.method == "libraryDir") {
                // Where the VPN engine is; see lib/vpn/vpn_service.dart.
                result.success(applicationInfo.nativeLibraryDir)
            } else if (call.method == "canInstall") {
                result.success(Build.VERSION.SDK_INT < Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls())
            } else if (call.method == "openInstallSettings") {
                result.success(openInstallSettings())
            } else if (call.method == "installApk") {
                result.success(installApk(call.arguments as? String))
            } else {
                result.notImplemented()
            }
        }
    }

    /** The "install unknown apps" page, or the nearest settings page the device has. */
    private fun openInstallSettings(): Boolean {
        val pages = mutableListOf<Intent>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            pages.add(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
        }
        pages.add(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS))
        pages.add(Intent(Settings.ACTION_SETTINGS))
        for (page in pages) {
            try {
                startActivity(page)
                return true
            } catch (e: Exception) {
                // Not on this device; try the next one.
            }
        }
        return false
    }

    /** Opens the system installer for a package TVflow downloaded into its own cache. */
    private fun installApk(path: String?): Boolean {
        if (path == null) return false
        return try {
            val uri = FileProvider.getUriForFile(this, "$packageName.updates", File(path))
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            true
        } catch (e: Exception) {
            Log.w("TVflow", "Could not open the installer", e)
            false
        }
    }
}

/** Its own class so it cannot clash with a plugin's FileProvider. */
class UpdateFileProvider : FileProvider()
