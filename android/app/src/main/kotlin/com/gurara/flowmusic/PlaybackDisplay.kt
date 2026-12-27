package com.gurara.flowmusic

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.PowerManager
import android.view.Display
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.Window

/**
 * The audio service outlives the page. Only the visible Flutter surface
 * requests the panel's native cadence. Android decides the actual rate.
 */
internal class PlaybackDisplay(private val view: SurfaceView, private val window: Window) :
    SurfaceHolder.Callback, DisplayManager.DisplayListener {
    private val context = view.context
    private val displays = context.getSystemService(DisplayManager::class.java)
    private val power = context.getSystemService(PowerManager::class.java)
    private var foreground = false
    private var requested = 0f
    private var surfaceRate = 0f

    private val saver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = applyPreference()
    }

    init {
        view.holder.addCallback(this)
    }

    fun resume() {
        if (foreground) return
        foreground = true
        displays.registerDisplayListener(this, null)
        val filter = IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
        if (Build.VERSION.SDK_INT >= 33) {
            context.registerReceiver(saver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(saver, filter)
        }
        applyPreference()
    }

    fun pause() {
        if (!foreground) return
        foreground = false
        displays.unregisterDisplayListener(this)
        context.unregisterReceiver(saver)
        applyPreference()
    }

    fun dispose() {
        pause()
        view.holder.removeCallback(this)
    }

    override fun onDisplayChanged(displayId: Int) {
        if (displayId == view.display?.displayId) applyPreference()
    }

    override fun onDisplayAdded(displayId: Int) = Unit
    override fun onDisplayRemoved(displayId: Int) = Unit

    override fun surfaceCreated(holder: SurfaceHolder) {
        surfaceRate = 0f
        applyPreference()
    }

    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) =
        applyPreference()

    override fun surfaceDestroyed(holder: SurfaceHolder) {
        surfaceRate = 0f
    }

    private fun Display.Mode.spec() =
        DisplayCadence.Mode(physicalWidth, physicalHeight, refreshRate)

    private fun applyPreference() {
        val display = view.display
        val rate = if (!foreground || display == null || power.isPowerSaveMode) {
            0f
        } else {
            DisplayCadence.preferred(display.mode.spec(), display.supportedModes.map { it.spec() })
        }
        if (rate != requested) {
            requested = rate
            // A rate hint never pins a mode ID or changes system settings.
            val params = window.attributes
            if (params.preferredRefreshRate != rate) {
                params.preferredRefreshRate = rate
                window.attributes = params
            }
            if (Build.VERSION.SDK_INT >= 35) {
                view.requestedFrameRate =
                    if (rate > 0f) rate else View.REQUESTED_FRAME_RATE_CATEGORY_DEFAULT
            }
        }

        // Flutter composites into a SurfaceView. It can be replaced on
        // rotation without creating a new Activity or a new engine.
        if (Build.VERSION.SDK_INT < 30 || surfaceRate == rate) return
        val surface = view.holder.surface
        if (!surface.isValid) return
        try {
            if (Build.VERSION.SDK_INT >= 31) {
                surface.setFrameRate(
                    rate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT,
                    Surface.CHANGE_FRAME_RATE_ONLY_IF_SEAMLESS,
                )
            } else {
                surface.setFrameRate(rate, Surface.FRAME_RATE_COMPATIBILITY_DEFAULT)
            }
            surfaceRate = rate
        } catch (_: IllegalStateException) {
            // The next surfaceCreated will reapply the same preference.
            surfaceRate = 0f
        }
    }
}
