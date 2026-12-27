package com.gurara.flowmusic

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

class MainActivity : AudioServiceActivity() {
    private var cadence: PlaybackDisplay? = null
    private var updates: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val installer = UpdateInstaller(this)
        updates = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.gurara.flowmusic/updates")
        updates?.setMethodCallHandler { call, result ->
            val path = call.arguments as? String
            if (call.method != "openInstaller" || path == null) {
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
}
