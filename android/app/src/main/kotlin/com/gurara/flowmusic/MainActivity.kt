package com.gurara.flowmusic

import com.ryanheise.audioservice.AudioServiceActivity
import android.os.Build
import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : AudioServiceActivity() {
    private var cadence: PlaybackDisplay? = null
    private var updates: MethodChannel? = null
    private var siteStorage: MethodChannel? = null
    private var siteOpened = false

    private fun flushSiteStorage() {
        if (!siteOpened) return
        thread(name = "Persist web session") {
            runCatching { CookieManager.getInstance().flush() }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        siteStorage = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.gurara.flowmusic/web-storage"
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method == "flush") {
                    siteOpened = true
                    flushSiteStorage()
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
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
        siteStorage?.setMethodCallHandler(null)
        siteStorage = null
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
        flushSiteStorage()
        cadence?.pause()
        super.onPause()
    }

    override fun onDestroy() {
        cadence?.dispose()
        cadence = null
        super.onDestroy()
    }
}
