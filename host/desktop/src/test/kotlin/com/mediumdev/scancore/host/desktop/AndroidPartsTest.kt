package com.mediumdev.scancore.host.desktop

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import android.graphics.Typeface
import android.text.Html
import android.view.View
import android.view.ViewGroup
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

// Android's parts that extensions use, as they behave on a phone.
class AndroidPartsTest {
    private fun picture() =
        Bitmap.createBitmap(4, 4, Bitmap.Config.ARGB_8888).apply {
            for (y in 0 until 4) for (x in 0 until 4) setPixel(x, y, Color.rgb(x * 60, y * 60, 200))
        }

    private fun drawn(
        src: Rect?,
        dst: Rect,
    ): Bitmap = Bitmap.createBitmap(8, 8, Bitmap.Config.ARGB_8888).also { Canvas(it).drawBitmap(picture(), src, dst, null) }

    @Test
    fun drawsAllOfThePictureWithoutASource() {
        val out = drawn(null, Rect(0, 0, 4, 4))
        assertEquals(Color.rgb(180, 180, 200), out.getPixel(3, 3))
        assertEquals(0, out.getPixel(5, 5))
    }

    @Test
    fun leavesOutWhatIsNotThere() {
        // Two rows are below the picture: the other two stay where they belong.
        val out = drawn(Rect(0, 2, 4, 6), Rect(0, 0, 4, 4))
        assertEquals(Color.rgb(60, 120, 200), out.getPixel(1, 0))
        assertEquals(Color.rgb(60, 180, 200), out.getPixel(1, 1))
        assertEquals(0, out.getPixel(1, 2))
        // Nothing at all, and pieces without a size.
        for (src in listOf(Rect(0, 4, 4, 8), Rect(0, 0, 4, 0), Rect(2, 0, 1, 4))) assertEquals(0, drawn(src, Rect(0, 0, 4, 4)).getPixel(0, 0))
        assertEquals(0, drawn(Rect(0, 0, 4, 4), Rect(0, 0, 4, 0)).getPixel(0, 0))
    }

    @Test
    fun makesPicturesFromColours() {
        val out = Bitmap.createBitmap(intArrayOf(Color.RED, Color.GREEN, Color.BLUE, Color.WHITE), 2, 2, Bitmap.Config.ARGB_8888)
        assertEquals(Color.GREEN, out.getPixel(1, 0))
        assertEquals(Color.BLUE, out.getPixel(0, 1))
        val hsv = FloatArray(3)
        Color.colorToHSV(Color.GREEN, hsv)
        assertEquals(120f, hsv[0], 0.5f)
        assertEquals(Color.GREEN, Color.HSVToColor(hsv))
        assertTrue(Typeface.DEFAULT_BOLD.isBold)
    }

    @Test
    fun readsTextOfHtml() {
        val text = Html.fromHtml("<b>Tom &amp; Jerry</b><br>It&#39;s\n  on<p>Next</p>", Html.FROM_HTML_MODE_LEGACY)
        assertEquals("Tom & Jerry\nIt's on\n\nNext", text.toString().trim())
        assertEquals(text.toString().length, text.length)
        assertEquals("a < b", Html.fromHtml("a &lt; b").toString())
    }

    // As Comix opens its reader: a web view on a display nobody sees.
    @Test
    fun holdsAViewOnAHiddenDisplay() {
        val app = android.app.Application()
        val screen = android.media.ImageReader.newInstance(1080, 1920, 1, 2)
        val display =
            android.hardware.display.DisplayManager.INSTANCE
                .createVirtualDisplay("page", 1080, 1920, 320, screen.surface, 0)
        val thread = android.os.HandlerThread("frames").apply { start() }
        val left = java.util.concurrent.CountDownLatch(1)
        screen.setOnImageAvailableListener({ }, android.os.Handler(thread.looper))
        val shown = android.app.Presentation(app, display.display)
        val view = View(app)
        shown.setContentView(view)
        val parent = view.parent as ViewGroup
        parent.setOnHierarchyChangeListener(
            object : ViewGroup.OnHierarchyChangeListener {
                override fun onChildViewAdded(
                    parent: View?,
                    child: View?,
                ) = Unit

                override fun onChildViewRemoved(
                    parent: View?,
                    child: View?,
                ) {
                    assertSame(view, child)
                    left.countDown()
                }
            },
        )
        parent.removeView(view)
        assertEquals(0, left.count)
        assertNull(view.parent)
        shown.dismiss()
        display.release()
        screen.close()
        assertTrue(thread.quitSafely())
    }

    @Test
    fun saysWhatItRunsOn() {
        val settings =
            android.content.res.Resources
                .getSystem()
                .configuration
        assertEquals(android.content.res.Configuration.UI_MODE_NIGHT_YES, settings.uiMode and android.content.res.Configuration.UI_MODE_NIGHT_MASK)
        val network = android.net.ConnectivityManager.INSTANCE
        assertNotNull(network.activeNetwork)
        assertTrue(network.getNetworkCapabilities(network.activeNetwork)!!.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET))
    }
}
