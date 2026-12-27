package com.mediumdev.scancore.host.desktop

import android.net.Uri
import android.os.Handler
import android.view.MotionEvent
import android.webkit.ConsoleMessage
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.webkit.WebViewProvider
import com.mediumdev.scancore.host.RpcServer
import eu.kanade.tachiyomi.network.HostNetwork
import eu.kanade.tachiyomi.network.MemoryCookieJar

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import okhttp3.Cookie
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import xyz.nulldev.androidcompat.webkit.KcefWebSettings
import xyz.nulldev.androidcompat.webkit.PageExtras
import java.lang.reflect.InvocationHandler
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Method
import java.lang.reflect.Proxy
import java.util.Base64
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

// The web view extensions open on iPhone and iPad: a page of the system's
// browser that nobody sees, which the app has (tools/ios/extensions/Runner/
// Pages.m) and this class steers with ask("page", …). What happens in it
// comes back as the answer to "next", which waits until there is something.
//
// Android's web view asks the extension before each request. The system's
// here does not let anyone do that, so a script in the page (app-page.js)
// does it for what scripts request and tells of everything else.
class AppPage(
    private val view: WebView,
    private val ask: (params: JsonObject, timeoutMs: Long) -> JsonElement?,
) : InvocationHandler,
    PageExtras {
    companion object {
        private val numbers = AtomicInteger()
        private val script by lazy { AppPage::class.java.getResource("/app-page.js")!!.readText() }

        fun providerFor(
            view: WebView,
            server: RpcServer,
        ): WebViewProvider = providerFor(view) { params, timeoutMs -> server.ask("page", params, timeoutMs) }

        fun providerFor(
            view: WebView,
            ask: (JsonObject, Long) -> JsonElement?,
        ): WebViewProvider =
            Proxy.newProxyInstance(
                AppPage::class.java.classLoader,
                arrayOf(WebViewProvider::class.java, PageExtras::class.java),
                AppPage(view, ask),
            ) as WebViewProvider

        private const val COMMAND_MS = 30_000L

        // The app answers "next" after half a minute at the latest.
        private const val NEXT_MS = 60_000L
        private const val ERROR_UNKNOWN = -1
    }

    private val number = numbers.incrementAndGet()
    private val settings = KcefWebSettings()
    private val handler = Handler(view.webViewLooper)

    @Volatile private var client = WebViewClient()

    @Volatile private var chrome = WebChromeClient()

    @Volatile private var url: String? = null

    @Volatile private var title: String? = null

    @Volatile private var progress = 0

    @Volatile private var canBack = false

    @Volatile private var canForward = false

    @Volatile private var open = false

    @Volatile private var gone = false

    private val faces = ConcurrentHashMap<String, Any>()
    private val startScripts = java.util.concurrent.CopyOnWriteArrayList<String>()
    private val results = ConcurrentHashMap<Int, ValueCallback<String>>()
    private val nextResult = AtomicInteger()

    // In order each: what the app is told, what pages ask for (an extension
    // may ask the site itself meanwhile), and calls of its interfaces, which
    // on Android too come on a thread of their own.
    private val commands = one("commands")
    private val requests = one("requests")
    private val calls = one("calls")

    private fun one(name: String): ExecutorService =
        Executors.newSingleThreadExecutor { Thread(it, "page-$number-$name").apply { isDaemon = true } }

    // ---- What extensions call ------------------------------------------

    override fun invoke(
        proxy: Any,
        method: Method,
        args: Array<out Any?>?,
    ): Any? {
        val a = args.orEmpty()
        if (method.declaringClass == PageExtras::class.java) {
            return try {
                method.invoke(this, *a)
            } catch (e: InvocationTargetException) {
                throw e.targetException
            }
        }
        @Suppress("UNCHECKED_CAST")
        when (method.name) {
            "loadUrl" -> {
                val address = a[0] as String
                if (address.startsWith("javascript:")) run(address, null) else load(address, a.getOrNull(1) as? Map<String, String> ?: emptyMap())
            }
            "postUrl" -> load(a[0] as String, mapOf("Content-Type" to "application/x-www-form-urlencoded"), a[1] as ByteArray?)
            "loadData" -> {
                val data = a[0] as String
                show(null, if (a[2] == "base64") String(Base64.getMimeDecoder().decode(data)) else data)
            }
            "loadDataWithBaseURL" -> show(a[0] as String?, a[1] as String)
            "evaluateJavaScript" -> run(a[0] as String, a[1] as ValueCallback<String>?)
            "stopLoading", "reload", "goBack", "goForward" -> command(method.name)
            "destroy" -> close()
            "getUrl", "getOriginalUrl" -> return url
            "getTitle" -> return title ?: ""
            "getProgress" -> return progress
            "canGoBack" -> return canBack
            "canGoForward" -> return canForward
            "getSettings" -> return settings
            "setWebViewClient" -> client = a[0] as WebViewClient? ?: WebViewClient()
            "getWebViewClient" -> return client
            "setWebChromeClient" -> chrome = a[0] as WebChromeClient? ?: WebChromeClient()
            "getWebChromeClient" -> return chrome
            "addJavascriptInterface" -> faces[a[1] as String] = a[0]!!
            "removeJavascriptInterface" -> faces.remove(a[0] as String)
            // Nothing is drawn: "drawn" a frame later.
            "insertVisualStateCallback" -> {
                val callback = a[1] as WebView.VisualStateCallback
                handler.postDelayed({ callback.onComplete(a[0] as Long) }, 32)
            }
            "toString" -> return "AppPage $number"
            "hashCode" -> return System.identityHashCode(this)
            "equals" -> return proxy === a[0]
        }
        return nothing(method.returnType)
    }

    private fun nothing(type: Class<*>): Any? =
        when (type) {
            Boolean::class.javaPrimitiveType -> false
            Int::class.javaPrimitiveType -> 0
            Long::class.javaPrimitiveType -> 0L
            Float::class.javaPrimitiveType -> 0f
            else -> null
        }

    override fun addDocumentStartScript(
        script: String,
        rules: Array<String>,
    ): () -> Unit {
        val wrapped = PageExtras.onlyWhere(script, rules)
        startScripts += wrapped
        return { startScripts.remove(wrapped) }
    }

    // As close as a script gets to a finger: the page sees that it was none.
    override fun dispatchTouch(event: MotionEvent): Boolean {
        val density =
            android.content.res.Resources
                .getSystem()
                .displayMetrics.density
                .takeIf { it > 0f } ?: 1f
        val type =
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> "touchstart"
                MotionEvent.ACTION_MOVE -> "touchmove"
                MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> "touchend"
                else -> "touchcancel"
            }
        run(
            "(() => { const x = ${event.x / density}, y = ${event.y / density}, at = document.elementFromPoint(x, y); if (!at) return; " +
                "const t = new Touch({ identifier: 1, target: at, clientX: x, clientY: y }), on = '$type' === 'touchend' || '$type' === 'touchcancel' ? [] : [t]; " +
                "const went = at.dispatchEvent(new TouchEvent('$type', { bubbles: true, cancelable: true, composed: true, touches: on, targetTouches: on, changedTouches: [t] })); " +
                "if ('$type' === 'touchend' && went) at.click(); })()",
            null,
        )
        return true
    }

    // ---- To the app ----------------------------------------------------

    private fun params(
        what: String,
        more: JsonObjectBuilder.() -> Unit = {},
    ) = buildJsonObject {
        put("page", number)
        put("do", what)
        more()
    }

    // Once the extension is done with what it does now (it may set its
    // client after loadUrl), and in the order it asked.
    private fun later(what: () -> Unit) {
        handler.post {
            if (!gone) {
                runCatching {
                    commands.execute {
                        try {
                            what()
                        } catch (e: Throwable) {
                            e.printStackTrace()
                        }
                    }
                }
            }
        }
    }

    private fun command(
        what: String,
        more: JsonObjectBuilder.() -> Unit = {},
    ) = later { ask(params(what, more), COMMAND_MS) }

    private fun run(
        script: String,
        callback: ValueCallback<String>?,
    ) {
        val n = nextResult.incrementAndGet()
        if (callback != null) results[n] = callback
        command("run") {
            put("n", n)
            put("script", script.removePrefix("javascript:"))
        }
    }

    private fun load(
        address: String,
        headers: Map<String, String>,
        body: ByteArray? = null,
    ) {
        url = address
        later {
            // The page itself goes past the extension too, as on Android.
            val other = if (watched()) client.shouldInterceptRequest(view, Request(address, if (body == null) "GET" else "POST", sent(headers, null), true)) else null
            val page = other?.data?.use { it.readBytes() }?.toString(charsetOf(other.encoding))
            sendPage(headers) {
                put("url", address)
                if (page != null) {
                    put("html", page)
                } else if (body != null) {
                    put("body", Base64.getEncoder().encodeToString(body))
                }
            }
        }
    }

    private fun show(
        base: String?,
        page: String,
    ) {
        url = base ?: "about:blank"
        later {
            sendPage(emptyMap()) {
                put("url", base?.takeIf { it.startsWith("http") } ?: "about:blank")
                put("html", page)
            }
        }
    }

    private fun charsetOf(name: String?) = runCatching { charset(name!!.trim()) }.getOrDefault(Charsets.UTF_8)

    private fun sendPage(
        headers: Map<String, String>,
        more: JsonObjectBuilder.() -> Unit,
    ) {
        progress = 0
        ask(
            params("load") {
                more()
                settings.userAgentString?.let { put("agent", it) }
                putJsonObject("headers") { headers.forEach { (name, value) -> put(name, value) } }
                put("scripts", buildJsonArray { (listOf(script.replaceFirst("GIVEN;", "${given()};")) + startScripts).forEach { add(JsonPrimitive(it)) } })
                // Browser checks passed in SCANCORE, and sign-ins.
                put("cookies", buildJsonArray { (HostNetwork.cookieJar as? MemoryCookieJar)?.all().orEmpty().forEach { add(told(it)) } })
            },
            COMMAND_MS,
        )
        if (!open) {
            open = true
            thread(name = "page-$number", isDaemon = true) { listen() }
        }
    }

    private fun given() =
        buildJsonObject {
            putJsonObject("calls") {
                for ((name, face) in faces) put(name, buildJsonArray { methodsOf(face).map { it.name }.distinct().forEach { add(JsonPrimitive(it)) } })
            }
            put("watch", watched())
            put("log", overridden(chrome, WebChromeClient::class.java, "onConsoleMessage"))
        }

    // Only an extension that looks at requests needs them told.
    private fun watched() = overridden(client, WebViewClient::class.java, "shouldInterceptRequest") || overridden(client, WebViewClient::class.java, "onLoadResource")

    private fun overridden(
        what: Any,
        base: Class<*>,
        name: String,
    ) = what.javaClass.methods.any { it.name == name && it.declaringClass != base }

    private fun methodsOf(face: Any): List<Method> {
        val all = face.javaClass.methods.filter { it.declaringClass != Any::class.java }
        return all.filter { it.isAnnotationPresent(JavascriptInterface::class.java) }.ifEmpty { all }
    }

    private fun answer(
        question: Int,
        value: JsonElement,
    ) {
        ask(
            params("answer") {
                put("q", question)
                put("value", value)
            },
            COMMAND_MS,
        )
    }

    private fun close() {
        if (gone) return
        gone = true
        results.clear()
        // After what was asked before.
        runCatching { commands.execute { if (open) ask(params("close"), COMMAND_MS) } }
        listOf(commands, requests, calls).forEach { it.shutdown() }
    }

    // ---- From the app --------------------------------------------------

    private fun listen() {
        while (!gone) {
            // Null: the page is over (or the app itself is).
            val news = ask(params("next"), NEXT_MS) as? JsonArray ?: break
            for (one in news) {
                try {
                    heard(one.jsonObject)
                } catch (e: Throwable) {
                    e.printStackTrace()
                }
            }
        }
        if (!gone) close()
    }

    private fun JsonObject.text(name: String) = (this[name] as? JsonPrimitive)?.contentOrNull

    private fun JsonObject.number(name: String) = (this[name] as? JsonPrimitive)?.intOrNull ?: 0

    private fun JsonObject.flag(name: String) = (this[name] as? JsonPrimitive)?.booleanOrNull == true

    private fun JsonObject.headers() = (this["headers"] as? JsonObject).orEmpty().mapValues { it.value.jsonPrimitive.content }

    @Suppress("DEPRECATION")
    private fun heard(event: JsonObject) {
        event.text("url")?.let { url = it }
        event.text("title")?.let { title = it }
        event["back"]?.let { canBack = event.flag("back") }
        event["forward"]?.let { canForward = event.flag("forward") }
        val at = url.orEmpty()
        when (event.text("event")) {
            "started" -> {
                progress = 10
                handler.post {
                    chrome.onProgressChanged(view, 10)
                    client.onPageStarted(view, at, null)
                }
            }
            "finished" -> {
                keep(at, event["cookies"])
                progress = 100
                handler.post {
                    title?.let { chrome.onReceivedTitle(view, it) }
                    chrome.onProgressChanged(view, 100)
                    client.onPageFinished(view, at)
                }
            }
            "cookies" -> keep(at, event["cookies"])
            "status" -> {
                val request = Request(event.text("of") ?: at, "GET", emptyMap(), true)
                val response = WebResourceResponse(event.text("type") ?: "text/html", "utf-8", event.number("status"), "Error", emptyMap(), java.io.ByteArrayInputStream(ByteArray(0)))
                handler.post { client.onReceivedHttpError(view, request, response) }
            }
            "failed" -> {
                val failed = event.text("of") ?: at
                handler.post {
                    client.onReceivedError(view, ERROR_UNKNOWN, event.text("text").orEmpty(), failed)
                    client.onPageFinished(view, failed)
                }
            }
            "ran" -> results.remove(event.number("n"))?.let { callback -> handler.post { callback.onReceiveValue(event.text("value") ?: "null") } }
            "log" -> {
                val level = runCatching { ConsoleMessage.MessageLevel.valueOf(event.text("level").orEmpty().uppercase()) }.getOrDefault(ConsoleMessage.MessageLevel.LOG)
                handler.post { chrome.onConsoleMessage(ConsoleMessage(event.text("text").orEmpty(), at, 0, level)) }
            }
            "request" -> requested(event)
            "navigate" -> {
                val request = Request(event.text("of").orEmpty(), event.text("verb") ?: "GET", sent(event.headers(), at), true, event.flag("redirect"))
                handler.post {
                    val taken = runCatching { client.shouldOverrideUrlLoading(view, request) }.onFailure { it.printStackTrace() }.getOrDefault(false)
                    calls.execute { answer(event.number("q"), JsonPrimitive(taken)) }
                }
            }
            "call" -> calls.execute { answer(event.number("q"), called(event.text("call").orEmpty(), event.text("method").orEmpty(), event["args"] as? JsonArray)) }
        }
    }

    // The page's own words may hide who asked and from where; servers of
    // videos want to know both.
    private fun sent(
        headers: Map<String, String>,
        from: String?,
    ) = buildMap {
        settings.userAgentString?.let { put("User-Agent", it) }
        if (from != null && from.startsWith("http")) put("Referer", from)
        for ((name, value) in headers) {
            keys.firstOrNull { it.equals(name, true) }?.let(::remove)
            put(name, value)
        }
    }

    private fun requested(event: JsonObject) {
        val request = Request(event.text("of").orEmpty(), event.text("verb") ?: "GET", sent(event.headers(), event.text("from")), false)
        val question = event["q"]
        requests.execute {
            val other =
                try {
                    handler.post { client.onLoadResource(view, request.address) }
                    client.shouldInterceptRequest(view, request)
                } catch (e: Throwable) {
                    e.printStackTrace()
                    null
                }
            if (question != null) answer(event.number("q"), other?.let(::told) ?: JsonNull)
        }
    }

    private fun told(response: WebResourceResponse) =
        buildJsonObject {
            put("status", response.statusCode.takeIf { it in 200..599 } ?: 200)
            put("type", response.mimeType ?: "text/plain")
            putJsonObject("headers") { response.responseHeaders.orEmpty().forEach { (name, value) -> put(name, value) } }
            put("body", Base64.getEncoder().encodeToString(response.data?.use { it.readBytes() } ?: ByteArray(0)))
        }

    // A method of an extension's interface, with what the page gave it.
    private fun called(
        name: String,
        method: String,
        args: JsonArray?,
    ): JsonElement {
        val face = faces[name] ?: return JsonNull
        val given = args.orEmpty()
        val named = methodsOf(face).filter { it.name == method }
        val found = named.firstOrNull { it.parameterCount == given.size } ?: named.firstOrNull() ?: return JsonNull
        val value =
            try {
                found.isAccessible = true
                found.invoke(face, *Array(found.parameterCount) { i -> converted(given.getOrNull(i) ?: JsonNull, found.parameterTypes[i]) })
            } catch (e: InvocationTargetException) {
                e.targetException.printStackTrace()
                null
            }
        return buildJsonObject {
            when (value) {
                null, is Unit -> {}
                is Boolean -> put("value", value)
                is Number -> put("value", value)
                else -> put("value", value.toString())
            }
        }
    }

    private fun converted(
        value: JsonElement,
        type: Class<*>,
    ): Any? {
        val plain = value as? JsonPrimitive
        return when (type) {
            String::class.java -> if (value is JsonNull) null else plain?.content ?: value.toString()
            Boolean::class.javaPrimitiveType -> plain?.booleanOrNull ?: false
            Int::class.javaPrimitiveType -> plain?.doubleOrNull?.toInt() ?: 0
            Long::class.javaPrimitiveType -> plain?.longOrNull ?: plain?.doubleOrNull?.toLong() ?: 0L
            Float::class.javaPrimitiveType -> plain?.doubleOrNull?.toFloat() ?: 0f
            Double::class.javaPrimitiveType -> plain?.doubleOrNull ?: 0.0
            Array<String>::class.java -> (value as? JsonArray)?.map { (it as? JsonPrimitive)?.contentOrNull }?.toTypedArray()
            else -> null
        }
    }

    private fun told(cookie: Cookie) =
        buildJsonObject {
            put("name", cookie.name)
            put("value", cookie.value)
            put("domain", if (cookie.hostOnly) cookie.domain else "." + cookie.domain)
            put("path", cookie.path)
            put("secure", cookie.secure)
            put("httpOnly", cookie.httpOnly)
            if (cookie.persistent) put("expires", cookie.expiresAt)
        }

    // The page's cookies, for the extension's own requests to its site.
    private val kept = ConcurrentHashMap<String, String>()

    private fun keep(
        address: String,
        cookies: JsonElement?,
    ) {
        val site = address.toHttpUrlOrNull() ?: return
        val new =
            (cookies as? JsonArray).orEmpty().map { it.jsonObject }.mapNotNull { c ->
                val name = c.text("name") ?: return@mapNotNull null
                val value = c.text("value").orEmpty()
                val domain = c.text("domain").orEmpty()
                if (kept.put("$domain $name", value) == value) return@mapNotNull null
                runCatching {
                    Cookie
                        .Builder()
                        .name(name)
                        .value(value)
                        .path(c.text("path")?.takeIf { it.startsWith("/") } ?: "/")
                        .apply {
                            if (domain.startsWith(".")) domain(domain.drop(1)) else hostOnlyDomain(domain.ifEmpty { site.host })
                            if (c.flag("secure")) secure()
                            if (c.flag("httpOnly")) httpOnly()
                            c.text("expires")?.toDoubleOrNull()?.let { expiresAt(it.toLong()) }
                        }.build()
                }.getOrNull()
            }
        if (new.isEmpty()) return
        HostNetwork.cookieJar.saveFromResponse(site, new)
        // Extensions ask Android's own store too.
        runCatching { for (cookie in new) CookieManager.getInstance().setCookie(address, "${cookie.name}=${cookie.value}") }
    }

    private class Request(
        val address: String,
        private val verb: String,
        private val headers: Map<String, String>,
        private val main: Boolean,
        private val redirected: Boolean = false,
    ) : WebResourceRequest {
        override fun getUrl(): Uri = Uri.parse(address)

        override fun isForMainFrame() = main

        override fun isRedirect() = redirected

        override fun hasGesture() = false

        override fun getMethod() = verb

        override fun getRequestHeaders() = headers
    }
}
