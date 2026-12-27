package com.gurara.flowmusic

/** A refresh preference, never a request to switch the panel resolution. */
internal object DisplayCadence {
    data class Mode(val width: Int, val height: Int, val hz: Float)

    fun preferred(
        current: Mode?,
        supported: List<Mode>,
        foreground: Boolean = true,
        powerSave: Boolean = false,
    ): Float {
        if (!foreground || powerSave || current == null) return 0f
        var best = current.hz.takeIf { it.isFinite() } ?: 0f
        for (candidate in supported) {
            if (candidate.width == current.width && candidate.height == current.height &&
                candidate.hz.isFinite() && candidate.hz > best
            ) best = candidate.hz
        }
        // Leave single-rate 60 Hz panels and the fallback path under OS control.
        return if (best > 61f) best else 0f
    }
}
