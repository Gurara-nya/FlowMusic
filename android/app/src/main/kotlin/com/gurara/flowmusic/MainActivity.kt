package com.gurara.flowmusic

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.android.FlutterSurfaceView

class MainActivity : AudioServiceActivity() {
    private var cadence: PlaybackDisplay? = null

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
