import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Airing schedule for the next seven days in local time; saved TV shows'
// episodes from TMDB air dates.
Item {
    id: page
    property int day: 0
    property bool tv: false
    property var libraryTask: null
    property var showsTask: null
    function loadShows() {
        showsTask = null
        libraryTask = Library.entries("anime")
        libraryTask.finished.connect(rows => {
            const shows = rows.filter(r => r.extra && r.extra.mediaKind === "series" && r.extra.externalIds && r.extra.externalIds.tmdb)
                .map(r => ({ tmdbId: r.extra.externalIds.tmdb, title: r.title, cover: r.cover || "", entry: r }))
            showsTask = Shows.upcoming(shows)
        })
    }
    onTvChanged: if (tv && !showsTask) loadShows()
    readonly property var shownTask: tv ? (showsTask || libraryTask) : task
    readonly property var rows: shownTask && shownTask.ok && (!tv || showsTask) ? shownTask.result : []
    function dayName(iso) {
        const d = new Date(iso + "T00:00:00")
        const today = new Date(); today.setHours(0, 0, 0, 0)
        const diff = Math.round((d - today) / 86400000)
        return diff === 0 ? qsTr("Today") : diff === 1 ? qsTr("Tomorrow") : diff === -1 ? qsTr("Yesterday") : Qt.formatDate(d, "ddd d")
    }
    readonly property var days: Array.from({ length: 7 }, (_, i) => {
        const d = new Date()
        d.setHours(0, 0, 0, 0)
        d.setDate(d.getDate() + i)
        return d
    })
    property var task: load()

    function load() {
        const start = new Date(days[day])
        const end = new Date(days[day])
        end.setHours(23, 59, 59, 999)
        return Anime.schedule(Math.floor(start.getTime() / 1000), Math.floor(end.getTime() / 1000))
    }
    onDayChanged: task = load()

    SmoothFlickable {
        anchors.fill: parent
        contentHeight: column.height + 60

        Column {
            id: column
            width: parent.width
            spacing: 22

            PageHeader {
                title: qsTr("Schedule")
                subtitle: qsTr("Episodes airing this week, in your time zone")
                showBack: true
            }

            Segmented {
                x: Theme.gutter
                visible: Shows.available
                options: [{ value: "anime", label: qsTr("Anime") }, { value: "tv", label: qsTr("TV shows") }]
                value: page.tv ? "tv" : "anime"
                onPicked: (v) => page.tv = v === "tv"
            }

            ChipRow {
                visible: !page.tv
                Repeater {
                    model: page.days
                    Chip {
                        required property var modelData
                        required property int index
                        text: index === 0 ? qsTr("Today") : index === 1 ? qsTr("Tomorrow") : Qt.formatDate(modelData, "ddd d")
                        selected: page.day === index
                        onClicked: page.day = index
                    }
                }
            }

            Column {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 6
                Repeater {
                    model: page.rows
                    delegate: AbstractButton {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool aired: page.tv ? modelData.aired : modelData.airingAt * 1000 < Date.now()
                        width: parent.width
                        height: 86
                        hoverEnabled: true
                        onClicked: Router.openSeries(page.tv ? modelData.entry : modelData, cover)
                        opacity: 0
                        Component.onCompleted: appear.start()
                        SequentialAnimation {
                            id: appear
                            PauseAnimation { duration: Motion.stagger(row.index) }
                            NumberAnimation { target: row; property: "opacity"; to: row.aired ? 0.6 : 1; duration: Motion.slow }
                        }
                        background: Rectangle {
                            radius: Theme.radiusLg
                            color: row.hovered ? Theme.surface2 : "transparent"
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                        }
                        contentItem: Row {
                            spacing: 18
                            leftPadding: 10
                            Text {
                                width: 64
                                anchors.verticalCenter: parent.verticalCenter
                                text: page.tv ? page.dayName(row.modelData.airDate) : Qt.formatTime(new Date(row.modelData.airingAt * 1000), "hh:mm")
                                fontSizeMode: Text.HorizontalFit
                                minimumPixelSize: Theme.textMd
                                color: row.aired ? Theme.textFaint : Theme.text
                                font.family: Theme.fontDisplay
                                font.pixelSize: Theme.textXl
                                font.weight: Font.DemiBold
                            }
                            Cover {
                                id: cover
                                width: 46
                                height: 66
                                anchors.verticalCenter: parent.verticalCenter
                                radius: 8
                                source: row.modelData.coverSmall || row.modelData.cover
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: row.width - 10 - 64 - 46 - 2 * 18 - 10
                                spacing: 4
                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: row.modelData.title
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textMd
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    // No episode number when it is not known (AniList down).
                                    text: page.tv ? qsTr("S%1 E%2").arg(row.modelData.season).arg(row.modelData.number)
                                                    + (row.modelData.episodeTitle ? " · " + row.modelData.episodeTitle : "")
                                        : (!row.modelData.airingEpisode ? ""
                                          : (row.modelData.airingEpisodeLast
                                             ? qsTr("Episodes ") + row.modelData.airingEpisode + "–" + row.modelData.airingEpisodeLast
                                             : qsTr("Episode ") + row.modelData.airingEpisode)
                                            + (row.modelData.episodes ? qsTr(" of ") + row.modelData.episodes : "") + " · ")
                                        + (row.aired ? qsTr("aired ") : qsTr("airs ")) + App.relativeTime(row.modelData.airingAt)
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
                task: page.shownTask
                empty: page.shownTask && page.shownTask.ok && (!page.tv || page.showsTask) && page.rows.length === 0
                emptyTitle: page.tv ? qsTr("Nothing coming up") : qsTr("Nothing airs this day")
                emptyIcon: "calendar"
                onRetry: { if (page.tv) page.loadShows(); else page.task = page.load() }
            }
        }
    }
}
