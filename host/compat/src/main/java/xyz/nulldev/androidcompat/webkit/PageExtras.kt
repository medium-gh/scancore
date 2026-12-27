// SCANCORE: what a web view does beyond android.webkit's own interface.
package xyz.nulldev.androidcompat.webkit

import android.view.MotionEvent
import kotlinx.serialization.json.Json

interface PageExtras {
    // A script run before the page's own in every document whose origin a
    // rule allows ("*", "https://example.com", "https://*.example.com"):
    // androidx.webkit's addDocumentStartJavaScript, which Keiyoushi's
    // runWebView uses. Returns what removes it.
    fun addDocumentStartScript(
        script: String,
        rules: Array<String>,
    ): () -> Unit

    // An extension's touch (in pixels of the default screen) on the page.
    fun dispatchTouch(event: MotionEvent): Boolean

    companion object {
        fun onlyWhere(
            script: String,
            rules: Array<String>,
        ): String =
            "(() => { const rules = ${Json.encodeToString(rules.toList())}; const o = location.origin;\n" +
                "if (!rules.some(r => r === '*' || r === o || (r.includes('://*.') && o.startsWith(r.split('*.')[0]) && " +
                "o.endsWith('.' + r.split('*.')[1])))) return;\n$script\n})();"
    }
}
