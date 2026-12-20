package com.mediumdev.scancore.host.desktop

import com.mediumdev.scancore.host.Codec
import eu.kanade.tachiyomi.source.model.*
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

class SourceApiTest {
    @Test fun lazyUpdateAndLegacyModels() = runBlocking {
        val manga = SManga.create().apply {
            title = "Test"
            url = "/book"
            genre = "Action, Mystery"
            contentRating = SManga.ContentRating.Teen
        }
        val chapter = SChapter.create().apply {
            name = "Extra"
            url = "/chapter"
            number = "2a"
            scanlators = listOf("A", "B")
            thumbnail = SChapter.Thumbnail("/preview.jpg")
        }
        var reads = 0
        val update = SMangaUpdate({ manga }, { reads++; listOf(chapter) })
        assertEquals("Teen", Codec.details(update.manga())["rating"]?.jsonPrimitive?.content)
        assertEquals(0, reads)
        val json = Codec.chapters(update.chapters(), "https://example.org").single().jsonObject
        assertEquals("https://example.org/preview.jpg", json["thumbnail"]?.jsonPrimitive?.content)
        assertEquals("2a", json["label"]?.jsonPrimitive?.content)
        assertEquals(1, reads)
        assertEquals(listOf("Action", "Mystery"), manga.genres)
        val legacy = SMangaUpdate(manga, emptyList())
        assertEquals(manga, legacy.javaClass.declaredMethods.single { it.name == "getManga" && it.returnType == SManga::class.java }.invoke(legacy))
        assertEquals(4, Page(4, "/old").index)
        assertEquals("/new", Page("/new").url)
    }
}
