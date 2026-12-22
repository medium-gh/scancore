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
    // Opened with Watch: "Watch from" as soon as the title is in.
    property bool autoWatch: false
    readonly property Flickable scroller: flick
    function watchNow() {
        if (!autoWatch || !task || !task.done) return
        autoWatch = false
        if (task.ok) watch(movie ? 0 : 1)
    }
    Connections { target: page.task; function onFinished() { page.watchNow() } }
    Component.onCompleted: Qt.callLater(watchNow)
    // A season opened to its episodes.
    property int openSeason: -1
    property var seasonTask: null
    function toggleSeason(number) {
        openSeason = openSeason === number ? -1 : number
        seasonTask = openSeason >= 0 ? Shows.season(tmdbId, openSeason) : null
    }
    readonly property var collectionTask: show.collection ? Shows.collection(show.collection.id) : null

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
                title: art.ready ? "" : page.show.title || ""
                subtitle: [page.movie ? qsTr("Movie") : qsTr("TV show"), page.show.year, page.show.runtime ? qsTr("%1 min").arg(page.show.runtime) : "", page.show.rating || ""]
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
                    TitleLogo {
                        id: art
                        of: page.tmdbId ? { kind: page.kind, tmdbId: page.tmdbId, title: page.show.title || "" } : null
                        visible: ready
                        overLight: !Theme.dark
                        mostWidth: parent.width
                        mostHeight: Theme.compact ? 84 : 110
                        area: Theme.compact ? 18000 : 30000
                    }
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
                        width: parent.width
                        visible: text !== ""
                        text: (page.show.makers || []).join(" · ")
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
                            visible: !!page.show.trailer
                            iconName: "social-youtube"
                            filled: true
                            tip: qsTr("Trailer")
                            onClicked: App.openUrl(page.show.trailer)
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
                    delegate: Column {
                    id: seasonBlock
                    required property var modelData
                    readonly property bool open: page.openSeason === modelData.number
                    width: parent.width
                    AbstractButton {
                        id: row
                        readonly property var modelData: seasonBlock.modelData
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
                        IconButton {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: seasonBlock.open ? "chevron-up" : "chevron-down"
                            tip: qsTr("Episodes")
                            onClicked: page.toggleSeason(seasonBlock.modelData.number)
                        }
                    }
                    Column {
                        width: parent.width
                        visible: seasonBlock.open
                        spacing: 2
                        Spinner {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: seasonBlock.open && !!page.seasonTask && page.seasonTask.loading
                        }
                        Repeater {
                            model: seasonBlock.open && page.seasonTask && page.seasonTask.ok ? page.seasonTask.result.episodes : []
                            delegate: AbstractButton {
                                id: ep
                                required property var modelData
                                readonly property bool upcoming: !modelData.airDate || new Date(modelData.airDate) > new Date()
                                width: parent.width
                                height: 76
                                opacity: upcoming ? 0.55 : 1
                                onClicked: page.watch(seasonBlock.modelData.number)
                                background: Rectangle {
                                    radius: Theme.radiusMd
                                    color: ep.hovered || ep.pressed ? Theme.surface2 : "transparent"
                                }
                                contentItem: Row {
                                    spacing: 12
                                    leftPadding: 6
                                    Cover {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 106
                                        height: 60
                                        radius: Theme.radiusSm
                                        source: ep.modelData.still || ""
                                        title: ep.modelData.title || ""
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: ep.width - 106 - 12 - 12
                                        spacing: 3
                                        Text {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: ep.modelData.number + ". " + (ep.modelData.title || "")
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.textMd
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: [ep.modelData.airDate ? Qt.formatDate(new Date(ep.modelData.airDate + "T00:00:00"), "d MMM yyyy") : "",
                                                   ep.modelData.runtime ? qsTr("%1 min").arg(ep.modelData.runtime) : ""].filter(Boolean).join(" · ")
                                            color: Theme.textMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.textSm
                                        }
                                    }
                                }
                            }
                        }
                    }
                    }
                }
            }

            Shelf {
                title: qsTr("Cast")
                items: page.show.cast || []
                cardWidth: Math.round((Theme.compact ? 92 : 112) * Theme.coverScale)
                subtitleFor: (it) => it.role || ""
                onOpened: (it) => App.openUrl("https://www.themoviedb.org/person/" + it.personId)
            }
            Shelf {
                title: page.show.collection ? page.show.collection.name : ""
                items: page.collectionTask && page.collectionTask.ok ? page.collectionTask.result.parts : []
                subtitleFor: (it) => it.year ? String(it.year) : ""
                onOpened: (it, cover) => Router.openShow("movie", it, cover)
            }
            Shelf {
                title: qsTr("More like this")
                items: page.show.recommendations || []
                subtitleFor: (it) => it.year ? String(it.year) : ""
                onOpened: (it, cover) => Router.openShow(page.kind, it, cover)
            }

            StateView {
                width: parent.width
                height: visible ? 200 : 0
                visible: !!page.task && !page.task.loading && !page.task.ok && !page.summary.overview
                task: page.task
                onRetry: page.task = Shows.details(page.kind, page.tmdbId)
            }

        }
    }
}
