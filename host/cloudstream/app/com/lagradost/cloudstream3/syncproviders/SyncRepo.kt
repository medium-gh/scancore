package com.lagradost.cloudstream3.syncproviders

import com.fasterxml.jackson.annotation.JsonProperty
import com.lagradost.cloudstream3.SearchResponse
import com.lagradost.cloudstream3.utils.UiText

// SCANCORE: the parts of CloudStream's account sync (app/src/main/java,
// syncproviders) that plugins touch, with the shapes they have upstream.
// SCANCORE signs in to no account for a plugin, so every account here is
// signed out: authUser() is null and library() has nothing.

data class AuthUser(
    @JsonProperty("name") val name: String?,
    @JsonProperty("id") val id: Int,
    @JsonProperty("profilePicture") val profilePicture: String? = null,
    @JsonProperty("profilePictureHeaders") val profilePictureHeaders: Map<String, String>? = null,
)

abstract class SyncAPI {
    open val name: String = ""
    open val idPrefix: String = ""
    open val mainUrl: String = ""
    open val syncIdName: SyncIdName? = null
    var requireLibraryRefresh: Boolean = true

    enum class ListSorting {
        Query,
        RatingHigh,
        RatingLow,
        AlphabeticalA,
        AlphabeticalZ,
        UpdatedNew,
        UpdatedOld,
        ReleaseDateNew,
        ReleaseDateOld,
    }

    data class LibraryMetadata(
        val allLibraryLists: List<LibraryList>,
        val supportedListSorting: Set<ListSorting>,
    )

    data class LibraryList(
        val name: UiText,
        val items: List<SearchResponse>,
    )
}

/** Stateless safe abstraction of SyncAPI */
class SyncRepo(val api: SyncAPI) {
    val syncIdName = api.syncIdName
    val name get() = api.name
    val idPrefix get() = api.idPrefix
    var requireLibraryRefresh: Boolean
        get() = api.requireLibraryRefresh
        set(value) {
            api.requireLibraryRefresh = value
        }

    fun authUser(): AuthUser? = null

    fun isAvailable(): Boolean = false

    suspend fun library(): Result<SyncAPI.LibraryMetadata?> = Result.success(null)
}

abstract class AccountManager {
    companion object {
        val aniListApi = com.lagradost.cloudstream3.syncproviders.providers.AniListApi()
    }
}
