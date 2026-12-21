import QtQuick
import Scancore

// Comics and anime have short enough labels for a segmented control.
// Novels use a dropdown in ConnectionsSettings to fit longer names.
Segmented {
    property string media: "comic"
    readonly property string key: media === "anime" ? "catalogAnime" : "catalogComic"

    options: (media === "comic" ? [{ value: "comick", label: qsTr("Comick") }] : [])
        .concat([{ value: "anilist", label: "AniList" }])
        .concat(Trackers.malAvailable ? [{ value: "mal", label: "MyAnimeList" }] : [])
        .concat(media === "anime" ? [] : [{ value: "none", label: qsTr("None") }])
    value: App.settings[key] || (media === "comic" ? "comick" : "anilist")
    onPicked: (v) => App.setSetting(key, v)
}
