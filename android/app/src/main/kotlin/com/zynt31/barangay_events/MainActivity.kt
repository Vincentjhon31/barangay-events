package com.zynt31.barangay_events

import android.content.Intent
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // In-app updates: opens Android's "Update this app?" screen for an APK
        // the app downloaded into cache/updates/.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ebongabong/app_update")
            .setMethodCallHandler { call, result ->
                if (call.method != "installApk") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                if (path == null) {
                    result.error("bad_args", "Missing path", null)
                    return@setMethodCallHandler
                }
                try {
                    val uri = FileProvider.getUriForFile(this, "$packageName.updates", File(path))
                    startActivity(
                        Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
                    )
                    result.success(null)
                } catch (e: Exception) {
                    result.error("install_failed", e.message, null)
                }
            }
        // Notification sounds the superadmin uploaded (lib/notification_sounds.dart):
        // the app downloads them into files/notification_sounds/ and hands
        // Android a content:// address for each one's notification channel.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ebongabong/notification_sound")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "soundsDirectory" -> {
                        val dir = File(filesDir, "notification_sounds")
                        dir.mkdirs()
                        result.success(dir.absolutePath)
                    }
                    "contentUri" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("bad_args", "Missing path", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = FileProvider.getUriForFile(this, "$packageName.updates", File(path))
                            // Android 9+ lets the notification system read a channel's
                            // sound from the posting app by itself; Android 8 needs an
                            // explicit grant (which lasts until the phone restarts, and
                            // is renewed each time the app syncs its sounds).
                            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
                                grantUriPermission("com.android.systemui", uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            result.success(uri.toString())
                        } catch (e: Exception) {
                            result.error("uri_failed", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}

// Own subclass so this provider can't clash with a plugin's FileProvider.
class UpdateFileProvider : FileProvider()
