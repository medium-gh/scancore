import QtQuick
import Scancore

Item {
    id: page
    signal animePicked()
    property string category: ""
    property string sourceKey: ""
    readonly property var sources: {
        App.dependOn(Extensions.revision, App.settings.showNsfwSources)
        return Anime.sources().filter(s => s.enabled && Router.extensionAnime(s.key)
            && (!s.nsfw || App.settings.showNsfwSources === true))
    }
    readonly property var compatible: sources.filter(s => {
        const types = Array.from(s.mediaTypes || [])
        if (!category || !types.length) return true
        return category === "movie" ? types.includes("Movie") || types.includes("AnimeMovie")
            : types.some(t => ["TvSeries", "Cartoon", "AsianDrama", "Documentary"].includes(t))
    })
    readonly property string selectedSource: compatible.some(s => s.key === sourceKey)
        ? sourceKey : compatible.length ? compatible[0].key : ""

    function search(text) {
        if (selectedSource) Router.openSource(selectedSource, "popular", text, category)
    }

    SmoothFlickable {
        anchors.fill: parent
        contentHeight: body.height + 40
        Column {
            id: body
            width: parent.width
            spacing: Theme.sectionGap

            PageHeader { title: qsTr("Shows") }

            ChipRow {
                width: parent.width
                Chip {
                    text: qsTranslate("ExtensionsPage", "All kinds")
                    selected: page.category === ""
                    onClicked: page.category = ""
                }
                Chip {
                    text: qsTr("Movies")
                    selected: page.category === "movie"
                    onClicked: page.category = "movie"
                }
                Chip {
                    text: qsTr("TV series")
                    selected: page.category === "series"
                    onClicked: page.category = "series"
                }
                Chip { text: qsTranslate("AnimeSettings", "Anime"); onClicked: page.animePicked() }
            }

            Flow {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 10
                visible: page.compatible.length > 0
                Select {
                    width: Math.min(280, parent.width)
                    model: page.compatible.map(s => ({ value: s.key, label: s.label }))
                    value: page.selectedSource
                    onPicked: (key) => page.sourceKey = key
                }
                SearchField {
                    id: field
                    width: Math.min(360, parent.width)
                    placeholderText: qsTr("Search shows")
                    onSubmitted: (text) => page.search(text)
                }
                ScButton {
                    text: qsTranslate("AnimePage", "Browse")
                    iconName: "compass"
                    onClicked: page.search(field.text.trim())
                }
            }

            StateView {
                width: parent.width
                visible: page.compatible.length === 0
                empty: visible
                emptyIcon: "tv"
                emptyTitle: qsTr("No compatible video sources")
            }
            ScButton {
                x: Theme.gutter
                text: qsTranslate("AnimePage", "Extensions")
                iconName: "puzzle"
                onClicked: Router.openExtensions()
            }
        }
    }
}
