package com.mediumdev.scancore.host.desktop

import android.app.Application
import android.os.Handler
import android.os.Looper
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import eu.kanade.tachiyomi.network.HostNetwork
import eu.kanade.tachiyomi.network.MemoryCookieJar
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import xyz.nulldev.androidcompat.webkit.PageExtras
import java.nio.file.Files
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

// The iPhone's web view as extensions see it, with this test as the app: it
// takes what the host asks and says what happens in the page.
class AppPageTest {
    private val asked = LinkedBlockingQueue<JsonObject>()
    private val news = LinkedBlockingQueue<String>()

    private fun app(params: JsonObject): JsonElement? {
        if (params["do"]!!.jsonPrimitive.content != "next") {
            asked += params
            return JsonPrimitive(true)
        }
        val one = news.poll(200, TimeUnit.MILLISECONDS) ?: return JsonArray(emptyList())
        return if (one.isEmpty()) JsonNull else Json.parseToJsonElement(one).jsonArray
    }

    private fun next(what: String): JsonObject {
        val one = asked.poll(20, TimeUnit.SECONDS) ?: error("the app was not asked: $what")
        assertEquals(what, one["do"]!!.jsonPrimitive.content)
        return one
    }

    private fun onMain(what: () -> Unit) {
        val done = LinkedBlockingQueue<Result<Unit>>()
        Handler(Looper.getMainLooper()).post { done += runCatching(what) }
        done.poll(20, TimeUnit.SECONDS)!!.getOrThrow()
    }

    @Suppress("unused")
    private class Bridge(
        val said: MutableList<String>,
    ) {
        @JavascriptInterface
        fun add(
            a: Int,
            text: String?,
            sure: Boolean,
        ): String {
            said += "$a $text $sure ${Thread.currentThread().name.substringAfterLast('-')}"
            return "sum"
        }

        @JavascriptInterface
        fun plain() {
            said += "plain"
        }

        fun hidden() = "never"
    }

    @Test
    fun drivesThePhonesPage() {
        if (System.getProperty("scancore.host.root") == null) setUp(Files.createTempDirectory("scancore-page-test").toFile(), "Phone", "test")
        val heard = CopyOnWriteArrayList<String>()
        lateinit var view: WebView
        HostNetwork.cookieJar.let { it as MemoryCookieJar }.clear()
        onMain {
            WebView.setProviderFactory { v -> AppPage.providerFor(v) { params, _ -> app(params) } }
            view = WebView(Application())
            view.settings.userAgentString = "Extension/1"
            view.addJavascriptInterface(Bridge(heard), "bridge")
            (view.webViewProvider as PageExtras).addDocumentStartScript("window.early = 1", arrayOf("https://site.test"))
            view.loadUrl("https://site.test/watch", mapOf("Referer" to "https://from.test/"))
            // Set last, as some do.
            view.webViewClient =
                object : WebViewClient() {
                    override fun shouldInterceptRequest(
                        view: WebView,
                        request: WebResourceRequest,
                    ): WebResourceResponse? {
                        heard += "request ${request.url} ${request.requestHeaders.toSortedMap()} ${request.isForMainFrame}"
                        return if (request.url.toString().endsWith("/data.json")) WebResourceResponse("application/json", "utf-8", "{}".byteInputStream()) else null
                    }

                    override fun shouldOverrideUrlLoading(
                        view: WebView,
                        request: WebResourceRequest,
                    ) = request.url.toString().contains("ads")

                    override fun onPageStarted(
                        view: WebView,
                        url: String,
                        favicon: android.graphics.Bitmap?,
                    ) {
                        heard += "started $url"
                    }

                    override fun onPageFinished(
                        view: WebView,
                        url: String,
                    ) {
                        heard += "finished $url ${view.url} ${view.title}"
                        view.evaluateJavascript("javascript:1 + 1") { heard += "ran $it" }
                    }
                }
            assertEquals("https://site.test/watch", view.url)
        }
        val load = next("load")
        assertEquals("https://site.test/watch", load["url"]!!.jsonPrimitive.content)
        assertEquals("Extension/1", load["agent"]!!.jsonPrimitive.content)
        assertEquals("""{"Referer":"https://from.test/"}""", load["headers"].toString())
        val scripts = load["scripts"]!!.jsonArray.map { it.jsonPrimitive.content }
        assertEquals(2, scripts.size)
        assertTrue(scripts[0].take(3000), """{"calls":{"bridge":["""" in scripts[0] && """"watch":true,"log":false}""" in scripts[0] && "GIVEN;" !in scripts[0])
        assertFalse("hidden" in scripts[0].lineSequence().first { "\"calls\"" in it })
        assertTrue("window.early = 1" in scripts[1] && "https://site.test" in scripts[1])

        // The page comes, asks for things, calls the extension and goes on.
        news += """[{"event":"started","url":"https://site.test/watch"},
            {"event":"request","of":"https://site.test/data.json","verb":"GET","headers":{"X-A":"1"},"from":"https://site.test/watch","q":1},
            {"event":"request","of":"https://cdn.test/a.m3u8","verb":"GET","headers":{},"from":"https://site.test/watch"},
            {"event":"call","call":"bridge","method":"add","args":[4,"four",true],"q":2},
            {"event":"navigate","of":"https://ads.test/","verb":"GET","headers":{},"q":3}]"""
        val answers = List(3) { next("answer") }.associateBy({ it["q"]!!.jsonPrimitive.content }, { it["value"]!! })
        assertEquals("""{"status":200,"type":"application/json","headers":{},"body":"e30="}""", answers["1"].toString())
        assertEquals("""{"value":"sum"}""", answers["2"].toString())
        assertEquals("true", answers["3"].toString())

        news += """[{"event":"finished","url":"https://site.test/watch?a","title":"Watch","cookies":[
            {"name":"cf_clearance","value":"yes","domain":".site.test","path":"/","secure":true,"httpOnly":true,"expires":4102444800000}]}]"""
        val run = next("run")
        assertEquals("1 + 1", run["script"]!!.jsonPrimitive.content)
        news += """[{"event":"ran","n":${run["n"]},"value":"2"}]"""
        val end = System.currentTimeMillis() + 10_000
        while ("ran 2" !in heard && System.currentTimeMillis() < end) Thread.sleep(20)
        assertEquals(
            listOf(
                "request https://site.test/watch {Referer=https://from.test/, User-Agent=Extension/1} true",
                "request https://site.test/data.json {Referer=https://site.test/watch, User-Agent=Extension/1, X-A=1} false",
                "request https://cdn.test/a.m3u8 {Referer=https://site.test/watch, User-Agent=Extension/1} false",
                "4 four true calls",
                "started https://site.test/watch",
                "finished https://site.test/watch?a https://site.test/watch?a Watch",
                "ran 2",
            ).sorted(),
            heard.sorted(),
        )
        // The site's cookies are there for the extension's own requests.
        assertEquals("yes", HostNetwork.cookieJar.loadForRequest("https://site.test/x".toHttpUrl()).single().value)
        assertTrue(CookieManager.getInstance().getCookie("https://site.test/watch").contains("cf_clearance=yes"))

        // A page of the extension's own, then the end.
        onMain { view.loadDataWithBaseURL("https://site.test/", "<p>own</p>", "text/html", "utf-8", null) }
        val own = next("load")
        assertEquals("<p>own</p>", own["html"]!!.jsonPrimitive.content)
        assertTrue(""""name":"cf_clearance"""" in own["cookies"].toString())
        onMain { view.destroy() }
        next("close")
        assertNull(asked.poll(500, TimeUnit.MILLISECONDS))
    }
}
