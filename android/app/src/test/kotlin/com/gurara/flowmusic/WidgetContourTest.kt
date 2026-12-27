package com.gurara.flowmusic

import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import org.junit.Assert.assertEquals
import org.junit.Test
import org.w3c.dom.Element

class WidgetContourTest {
    private fun resource(path: String): Element =
        DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File("src/main/res/$path.xml")).documentElement

    @Test fun cardAndCoverUseOneInsetAtEveryDensity() {
        val layout = resource("layout/widget_player")
        val card = layout.getElementsByTagName("LinearLayout").item(0) as Element
        val cover = layout.getElementsByTagName("ImageView").item(0) as Element
        val corners = resource("drawable/widget_surface").getElementsByTagName("corners").item(0) as Element
        val values = resource("values/playback_widget").getElementsByTagName("dimen")
        val dimensions = (0 until values.length).associate {
            val entry = values.item(it) as Element
            "@dimen/" + entry.getAttribute("name") to entry.textContent.removeSuffix("dp").toFloat()
        }
        val inset = card.getAttribute("android:paddingStart")
        assertEquals(inset, card.getAttribute("android:paddingTop"))
        assertEquals(inset, card.getAttribute("android:paddingBottom"))
        assertEquals(cover.getAttribute("android:layout_width"), cover.getAttribute("android:layout_height"))
        val side = dimensions.getValue(cover.getAttribute("android:layout_width"))
        val outer = dimensions.getValue(corners.getAttribute("android:radius"))
        val gap = dimensions.getValue(inset)
        for (density in listOf(1f, 1.5f, 2f, 2.625f, 3f, 4f)) {
            val bitmap = maxOf(144f, side * density)
            val inner = sleeveRadius(bitmap, side * density, outer * density, gap * density)
            assertEquals(outer, gap + inner * side / bitmap, 0.0001f)
        }
    }
}
