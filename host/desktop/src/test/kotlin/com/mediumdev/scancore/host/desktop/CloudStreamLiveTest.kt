package com.mediumdev.scancore.host.desktop

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

// Real CloudStream plugins against their real sites, by hand only:
//   ./gradlew :desktop:test --tests '*CloudStreamLiveTest*' -Pcloudstream.live=<folder of .cs3 files>
// Use only a directory of trusted packages in an isolated test environment.
class CloudStreamLiveTest {
    @get:Rule
    val temporary = TemporaryFolder()

    @Test
    fun plugins() {
        val dir = System.getProperty("scancore.cloudstream.live")?.let(::File)
        assumeTrue("No live plugin folder", dir != null)
        val files = requireNotNull(dir).listFiles { f -> f.isFile && f.extension == "cs3" }.orEmpty().sortedBy { it.name }
        assertTrue("The live fixture folder has no plugin packages", files.isNotEmpty())
        val (host, _) = setUp(temporary.newFolder(), null, "test")
        val failures = mutableListOf<String>()
        for ((index, file) in files.withIndex()) {
            val pkg = file.nameWithoutExtension
            val base = buildJsonObject { put("pkg", pkg); put("apk", file.path) }
            var step = "load"
            fun call(method: String, vararg fields: Pair<String, JsonPrimitive>) = runBlocking {
                step = method
                host.handle(method, JsonObject(base + fields))
            }
            try {
                val sources = call("load").jsonArray
                val source = "source" to sources.first().jsonObject.getValue("id").jsonPrimitive
                check(source.second.content.isNotBlank())
                val popular = call("popular", source, "page" to JsonPrimitive(1)).jsonObject
                val first = popular.getValue("items").jsonArray.first().jsonObject
                val url = "url" to first.getValue("url").jsonPrimitive
                val details = call("details", source, url).jsonObject
                val title = details.getValue("title").jsonPrimitive
                check(title.content.isNotBlank())
                val search = call("search", source, "query" to title, "page" to JsonPrimitive(1)).jsonObject
                check(search.getValue("items").jsonArray.isNotEmpty())
                val episode = call("episodes", source, url).jsonArray.last().jsonObject
                val hosters = call("hosters", source, "url" to episode.getValue("url").jsonPrimitive,
                    "name" to episode.getValue("name").jsonPrimitive).jsonArray
                check(hosters.any { hoster ->
                    (hoster.jsonObject["videos"] as? JsonArray)?.any { video ->
                        val address = video.jsonObject["url"]?.jsonPrimitive?.content.orEmpty()
                        address.startsWith("https://") || address.startsWith("http://")
                    } == true
                })
            } catch (e: Exception) {
                failures.add("Package ${index + 1} at $step: ${e.javaClass.simpleName}")
            } catch (e: LinkageError) {
                failures.add("Package ${index + 1} at $step: ${e.javaClass.simpleName}")
            }
        }
        assertTrue(failures.joinToString("\n"), failures.isEmpty())
    }
}
