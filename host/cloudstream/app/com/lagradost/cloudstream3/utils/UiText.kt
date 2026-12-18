package com.lagradost.cloudstream3.utils

import android.content.Context

// SCANCORE: CloudStream's UI string (app/src/main/java). Plugins only read
// it; SCANCORE has no Android string resources to look up.
sealed class UiText {
    data class DynamicString(val value: String) : UiText()

    fun asString(context: Context?): String =
        when (this) {
            is DynamicString -> value
        }

    override fun toString(): String = asString(null)
}
