/*
 * Copyright (C) Contributors to the Suwayomi project
 *
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at https://mozilla.org/MPL/2.0/. */

package xyz.nulldev.androidcompat.webkit

import android.util.Log
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import org.cef.browser.CefBrowser

// As Android's evaluateJavascript: the value of the script's last expression
// as JSON, whatever its lines and whatever the page's own rules on scripts
// (Content-Security-Policy); "null" when there is none or it failed.
fun CefBrowser.evaluateJavaScript(
    expression: String,
    cb: (String) -> Unit,
) {
    val params =
        buildJsonObject {
            put("expression", expression)
            put("returnByValue", true)
        }
    // No tools before the browser is there, or once it closes.
    val evaluation = runCatching { devToolsClient?.executeDevToolsMethod("Runtime.evaluate", params.toString()) }.getOrNull()
    if (evaluation == null) {
        cb("null")
        return
    }
    evaluation.whenComplete { answer, error ->
        val value =
            runCatching {
                if (error != null) throw error
                val said = Json.parseToJsonElement(answer ?: "{}").jsonObject
                said["exceptionDetails"]?.let { throw IllegalStateException(it.toString()) }
                said["result"]?.jsonObject?.get("value")?.toString()
            }.onFailure { Log.w("KcefHelper", "A page's script failed", it) }.getOrNull()
        cb(value ?: "null")
    }
}

fun CefBrowser.dispose() {
    stopLoad()
    setCloseAllowed()
    close(true)
}
