package com.mediumdev.scancore.host.desktop

import java.io.File
import java.io.PrintStream

// The host inside the app itself (iPhone and iPad, where an app may not start
// a program): the same lines as over the pipes of Main.kt, through two
// functions that the app gives this class (tools/ios/extensions/Runner/Run.c).
//
//   --root <folder> [--user-agent <ua>] [--app-version <v>] [--log <file>]
object Embedded {
    // The next request line in UTF-8, or null when none came for `waitMs`.
    // The first call tells the app that the host stands.
    @JvmStatic
    external fun next(waitMs: Long): ByteArray?

    // An answer line, from any thread.
    @JvmStatic
    external fun reply(line: ByteArray)

    @JvmStatic
    fun main(args: Array<String>) {
        val options = optionsOf(args)
        // The app's own output is not for what extensions print.
        options["log"]?.let { path ->
            val log = PrintStream(File(path).outputStream(), true, "UTF-8")
            System.setOut(log)
            System.setErr(log)
        }
        val server = serverFor(File(options.getValue("root")).apply { mkdirs() }, options).first
        android.webkit.WebView.setProviderFactory { view -> AppPage.providerFor(view, server) }
        val answer = { text: String -> reply(text.toByteArray()) }
        var idle = false
        while (true) {
            // Java keeps the memory it once had until it tidies up. It shares
            // the app's here, so it does that as soon as there is time.
            val line = next(if (idle) Long.MAX_VALUE else IDLE_MS)
            if (line == null) {
                idle = true
                System.gc()
                continue
            }
            idle = false
            try {
                server.submit(line.toString(Charsets.UTF_8), answer)
            } catch (e: Throwable) {
                e.printStackTrace()
            }
        }
    }

    private const val IDLE_MS = 15_000L
}
