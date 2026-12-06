package com.mediumdev.scancore.host.cloudstream

import com.lagradost.cloudstream3.plugins.Plugin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.PrintWriter
import java.io.StringWriter
import java.net.URLClassLoader
import java.nio.file.Files
import java.util.spi.ToolProvider
import javax.tools.ToolProvider.getSystemJavaCompiler

class PluginAbiTest {
    @get:Rule
    val temporary = TemporaryFolder()

    @Test
    fun compiledPluginReadsCloudStreamStabilityField() {
        val reference = temporary.newFolder("reference").toPath()
        val fixture = temporary.newFolder("fixture").toPath()
        val plugin = reference.resolve("Plugin.java")
        val consumer = fixture.resolve("Consumer.java")
        Files.writeString(plugin, """
            package com.lagradost.cloudstream3.plugins;
            public abstract class Plugin {
                public static final int ${'$'}stable = Integer.parseInt("8");
            }
        """.trimIndent())
        Files.writeString(consumer, """
            import com.lagradost.cloudstream3.plugins.Plugin;
            public class Consumer extends Plugin {
                public static final int inheritedStability = Plugin.${'$'}stable;
            }
        """.trimIndent())
        val javac = getSystemJavaCompiler()
        assertEquals(0, javac.run(null, null, null, "-d", reference.toString(), plugin.toString()))
        assertEquals(0, javac.run(null, null, null, "-d", fixture.toString(), "-classpath", reference.toString(), consumer.toString()))

        val bytecode = StringWriter()
        val output = PrintWriter(bytecode)
        val javap = ToolProvider.findFirst("javap").orElseThrow()
        assertEquals(0, javap.run(output, output, "-c", "-classpath", fixture.toString(), "Consumer"))
        assertTrue(bytecode.toString().contains(Regex("""getstatic.*Plugin\.\${'$'}stable:I""")))

        // Exclude the reference stub so class initialization links against the actual runtime.
        URLClassLoader(arrayOf(fixture.toUri().toURL()), Plugin::class.java.classLoader).use { loader ->
            val loaded = Class.forName("Consumer", true, loader)
            assertEquals(8, loaded.getField("inheritedStability").getInt(null))
        }
    }
}
