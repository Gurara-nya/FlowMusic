package com.gurara.flowmusic

import com.ryanheise.audioservice.AudioServiceActivity
import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : AudioServiceActivity() {
    private var cadence: PlaybackDisplay? = null
    private var updates: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        maybeRequestNotificationPermissionOnce()
        val installer = UpdateInstaller(this)
        updates = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.gurara.flowmusic/updates")
        updates?.setMethodCallHandler { call, result ->
            val path = call.arguments as? String
            if (call.method == "legacyUpdateRoot") {
                // Some Android 7 images predate the ISRG Root X1 trust anchor.
                val root = if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.N_MR1) {
                    resources.openRawResource(R.raw.flow_isrg_root_x1).use { it.readBytes() }
                } else null
                result.success(root)
            } else if (call.method != "openInstaller" || path == null) {
                result.notImplemented()
            } else {
                thread(name = "Check downloaded release") {
                    val check = runCatching { installer.verifiedPackage(path) }
                    runOnUiThread {
                        if (check.isFailure || isFinishing || isDestroyed) {
                            result.error("INVALID_PACKAGE", "Invalid or incompatible update", null)
                        } else {
                            runCatching { installer.open(check.getOrThrow()) }
                                .onSuccess { result.success(it) }
                                .onFailure { result.error("INSTALLER", "Installer unavailable", null) }
                        }
                    }
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        updates?.setMethodCallHandler(null)
        updates = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onFlutterSurfaceViewCreated(view: FlutterSurfaceView) {
        super.onFlutterSurfaceViewCreated(view)
        cadence?.dispose()
        cadence = PlaybackDisplay(view, window)
    }

    override fun onResume() {
        super.onResume()
        cadence?.resume()
    }

    override fun onPause() {
        cadence?.pause()
        super.onPause()
    }

    override fun onDestroy() {
        cadence?.dispose()
        cadence = null
        super.onDestroy()
    }

    private fun maybeRequestNotificationPermissionOnce() {
        if (Build.VERSION.SDK_INT < 33) return
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) return
        val prefs = getSharedPreferences("flow_android_permissions", Context.MODE_PRIVATE)
        if (prefs.getBoolean("asked_post_notifications", false)) return
        prefs.edit().putBoolean("asked_post_notifications", true).apply()
        window.decorView.post {
            if (!isFinishing && !isDestroyed) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    1124,
                )
            }
        }
    }
}
