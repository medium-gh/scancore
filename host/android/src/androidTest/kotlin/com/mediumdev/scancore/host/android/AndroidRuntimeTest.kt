package com.mediumdev.scancore.host.android

import android.app.Application
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.mediumdev.scancore.host.CloudStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class AndroidRuntimeTest {
    @Test
    fun loadsPluginFromTheRuntimeInstalledAfterStartup() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val app = instrumentation.targetContext.applicationContext as Application
        val assets = instrumentation.context.assets
        val root = File(app.cacheDir, "runtime-" + System.nanoTime()).apply { mkdirs() }
        val jar = File(root, "downloaded-runtime.jar")
        val plugin = File(root, "test.cs3")
        try {
            Bridge.start(app, File(root, "host").path, "SCANCORE test", "test", jar.path, File(root, "echo.jar").path)
            assertNull(CloudStream.runtimeClasses!!.invoke())
            assets.open("cloudstream-runtime-android.jar").use { input -> jar.outputStream().use { input.copyTo(it) } }
            assets.open("testcs.cs3").use { input -> plugin.outputStream().use { input.copyTo(it) } }
            val source = AndroidLoader(app).load("testcs", plugin.path, null).anime.single()
            assertEquals("Test CloudStream", source.name)
        } finally {
            root.deleteRecursively()
        }
    }
}
