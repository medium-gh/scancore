import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A TV show or movie from the TV catalogue (Shows.qml): what it is, its
// seasons, and "Watch from" to find it on the installed show sources. The
// series opened from there carries the catalogue's ids and season, so
// trackers for TV and movies find it without a search.
Item {
    id: page
    property string kind: "tv"          // "tv" or "movie"
    property var summary: ({})
    readonly property int tmdbId: summary.tmdbId || 0
    property var task: Shows.details(kind, tmdbId)
    readonly property var show: task && task.ok ? task.result : summary
    readonly property bool movie: kind === "movie"
    readonly property var seasons: (show.seasons || []).filter(s => s.number > 0)
    // The season "Watch from" looks for.
    property int season: 1

    function watch(number) {
        season = number
        const ids = { tmdb: tmdbId, imdb: show.imdbId || "", tvdb: show.tvdbId || 0 }
        const names = [show.originalTitle].concat(movie || number <= 1 ? [] : [show.title + " Season " + number])
        watchFrom.start({ title: movie || number <= 1 ? show.title : show.title + " Season " + number,
                          titles: names.filter(Boolean), anilistId: 0, kind: movie ? "movie" : "series",
                          season: movie ? 0 : number, externalIds: ids }, false)
    }

    WatchFromDialog {
        id: watchFrom
        onChosen: (picked) => {
            if (!picked.source) return
            Router.openSeries({
                media: "anime", source: picked.source, url: picked.url, sourceUrl: picked.url,
                title: picked.title, cover: page.show.cover || "",
                mediaKind: page.movie ? "movie" : "series",
                externalIds: { tmdb: page.tmdbId, imdb: page.show.imdbId || "", tvdb: page.show.tvdbId || 0 },
                season: page.movie ? 0 : page.season,
                catalogTitle: page.show.title || ""
            })
        }
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height
        bottomMargin: 40 + GlassScene.clearance

        Column {
            id: column
            width: parent.width
            spacing: 20

            PageHeader {
                title: page.show.title || ""
                subtitle: [page.movie ? qsTr("Movie") : qsTr("TV show"), page.show.year, page.show.runtime ? qsTr("%1 min").arg(page.show.runtime) : ""]
                    .filter(Boolean).join(" · ")
                showBack: true
            }

            Row {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 18
                Cover {
                    id: poster
                    width: Math.min(160, parent.width * 0.36)
                    height: width * 1.5
                    radius: Theme.radiusLg
                    source: page.show.cover || ""
                    title: page.show.title || ""
                }
                Column {
                    width: parent.width - poster.width - parent.spacing
                    spacing: 10
                    Text {
                        width: parent.width
                        visible: text !== ""
                        text: (page.show.genres || []).join(" · ")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        wrapMode: Text.Wrap
                    }
                    Text {
                        visible: !!page.show.score
                        text: qsTr("%1% liked").arg(Math.round(page.show.score || 0))
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                    Flow {
                        width: parent.width
                        spacing: 8
                        ScButton {
                            variant: "primary"
                            iconName: "play"
                            text: qsTr("Watch from")
                            onClicked: page.watch(page.movie ? 0 : page.season)
                        }
                        IconButton {
                            iconName: "external-link"
                            filled: true
                            tip: qsTr("Open on TMDB")
                            onClicked: App.openUrl(Shows.pageUrl(page.kind, page.tmdbId))
                        }
                    }
                }
            }

            Text {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                visible: text !== ""
                text: page.show.overview || ""
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                lineHeight: 1.35
                wrapMode: Text.Wrap
            }

            // TV: each season, to watch from that one.
            Column {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                visible: page.seasons.length > 0
                spacing: 4
                Text {
                    text: qsTr("Seasons")
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textLg
                    font.weight: Font.DemiBold
                    bottomPadding: 6
                }
                Repeater {
                    model: page.seasons
                    delegate: AbstractButton {
                        id: row
                        required property var modelData
                        width: parent.width
                        height: 64
                        onClicked: page.watch(modelData.number)
                        Accessible.name: modelData.name
                        background: Rectangle {
                            radius: Theme.radiusMd
                            color: row.hovered || row.pressed ? Theme.surface2 : "transparent"
                        }
                        contentItem: Row {
                            spacing: 12
                            leftPadding: 6
                            Cover {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 36
                                height: 52
                                radius: Theme.radiusSm
                                source: row.modelData.cover || page.show.cover || ""
                                title: row.modelData.name || ""
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                Text {
                                    text: row.modelData.name || qsTr("Season %1").arg(row.modelData.number)
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textMd
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    text: [row.modelData.episodes === 1 ? qsTr("1 episode") : row.modelData.episodes ? qsTr("%1 episodes").arg(row.modelData.episodes) : "", row.modelData.year].filter(Boolean).join(" · ")
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textSm
                                }
                            }
                        }
                    }
                }
            }

            StateView {
                width: parent.width
                height: visible ? 200 : 0
                visible: !!page.task && !page.task.loading && !page.task.ok && !page.summary.overview
                task: page.task
                onRetry: page.task = Shows.details(page.kind, page.tmdbId)
            }

            // TMDB's terms ask for this wherever its data shows.
            Text {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                text: qsTr("Data from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB.")
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                wrapMode: Text.Wrap
            }
        }
    }
}
