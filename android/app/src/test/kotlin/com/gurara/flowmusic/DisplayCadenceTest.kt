package com.gurara.flowmusic

import org.junit.Assert.assertEquals
import org.junit.Test

class DisplayCadenceTest {
    private fun mode(rate: Float, width: Int = 1080, height: Int = 2400) =
        DisplayCadence.Mode(width, height, rate)

    @Test fun selectsOnlyRatesInTheCurrentResolution() {
        val normal = mode(60f)
        val panel = listOf(normal, mode(120f), mode(90f), mode(144f, 720, 1600))
        assertEquals(120f, DisplayCadence.preferred(normal, panel), 0f)
        assertEquals(90f, DisplayCadence.preferred(normal, listOf(normal,mode(90f))), 0f)
        assertEquals(144f, DisplayCadence.preferred(normal, panel + mode(144f)), 0f)
        assertEquals(0f, DisplayCadence.preferred(normal, listOf(normal, mode(120f, 1440, 3200))), 0f)
    }

    @Test fun preservesFractionalRatesAndAvoidsFeedbackLoops() {
        val normal=mode(59.94f)
        val fast=mode(119.88f)
        assertEquals(119.88f, DisplayCadence.preferred(normal, listOf(normal,fast)), 0f)
        assertEquals(119.88f, DisplayCadence.preferred(fast, listOf(normal,fast)), 0f)
        assertEquals(119.88f, DisplayCadence.preferred(fast, emptyList()), 0f)
        assertEquals(0f, DisplayCadence.preferred(normal, listOf(mode(Float.NaN),mode(0f))), 0f)
    }

    @Test fun savingPowerOrLeavingTheForegroundClearsTheVote() {
        val mode = mode(120f)
        assertEquals(0f, DisplayCadence.preferred(mode, listOf(mode), foreground=false), 0f)
        assertEquals(0f, DisplayCadence.preferred(mode, listOf(mode), powerSave=true), 0f)
        assertEquals(0f, DisplayCadence.preferred(null, listOf(mode)), 0f)
    }
}
