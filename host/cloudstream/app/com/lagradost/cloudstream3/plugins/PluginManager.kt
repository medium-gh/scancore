package com.lagradost.cloudstream3.plugins

import com.fasterxml.jackson.annotation.JsonProperty

// SCANCORE: the parts of CloudStream's plugin manager (app/src/main/java)
// that plugins call. SCANCORE loads and unloads plugins itself, so a plugin
// sees no others and cannot unload one.
data class PluginData(
    @JsonProperty("internalName") val internalName: String,
    @JsonProperty("url") val url: String?,
    @JsonProperty("isOnline") val isOnline: Boolean,
    @JsonProperty("filePath") val filePath: String,
    @JsonProperty("version") val version: Int,
)

object PluginManager {
    fun getPluginsOnline(): Array<PluginData> = emptyArray()

    fun getPluginsLocal(): Array<PluginData> = emptyArray()

    fun unloadPlugin(absolutePath: String) {}
}
