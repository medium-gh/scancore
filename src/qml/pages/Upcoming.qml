import QtQuick
import QtQuick.Controls.Basic
import Scancore

// What is coming, day by day for two weeks: episodes of the shows followed as
// AniList and TMDB have them, the next chapters of the comics and novels as
// each series' rhythm suggests; or everything that airs.
Item {
    id: page
    property bool everything: false
    readonly property var keeps: ["everything", "media"]
    readonly property Flickable scroller: flick
    property string media: ""
    property string searchText: ""
    property int day: 0
    property int week: 0
    readonly property bool wide: width >= 880
    readonly property string today: isoOf(new Date())
    readonly property var dates: { const from = new Date(today + "T12:00:00"); return Array.from({ length: 14 }, (_, i) => { const d = new Date(from); d.setDate(d.getDate() + i); return d }) }
    function isoOf(d) { return Qt.formatDate(d, "yyyy-MM-dd") }
    function matchesSearch(it, q) {
        if (!q) return true
        if (String(it.title || "").toLowerCase().indexOf(q) >= 0) return true
        if (String(it.unit || "").toLowerCase().indexOf(q) >= 0) return true
        return false
    }

    // ------------------------------------------------ yours
    property var radar: Upkeep.radar(14)
    property var mine: null
    property bool failed: false
    Connections {
        target: page.radar
        function onFinished(result) { page.mine = result }
        function onProgressed(partial) { page.mine = partial }
    }
    property var entriesTask: null
    property var showsTask: null
    property var shows: []
    // Series of the TV catalogue have the day alone.
    function loadShows() {
        if (!Shows.available) return
        entriesTask = Library.entries("anime")
        entriesTask.finished.connect(rows => {
            const wanted = rows.filter(r => r.category !== "paused" && r.category !== "dropped" && r.extra && r.extra.mediaKind === "series" && r.extra.externalIds && r.extra.externalIds.tmdb)
                .map(r => ({ tmdbId: r.extra.externalIds.tmdb, title: r.title, cover: r.cover || "", entry: r }))
            if (!wanted.length) return
            showsTask = Shows.upcoming(wanted)
            showsTask.finished.connect(list => { page.shows = list })
        })
    }
    // ------------------------------------------------ everything
    // By day (its number), as each is looked at.
    property var airing: ({})
    property var airingTask: null
    // (The two days after it as well, one at a time: they are looked at next.)
    property var asking: ({})
    function loadAiring(ahead) {
        const n = ahead === undefined ? day : ahead
        if (!everything || !dates[n] || n > day + 2) return
        if (airing[n]) { if (ahead === undefined) loadAiring(n + 1); return }
        if (asking[n]) { if (ahead === undefined) airingTask = asking[n]; return }
        const start = new Date(dates[n]), end = new Date(dates[n])
        start.setHours(0, 0, 0, 0)
        end.setHours(23, 59, 59, 999)
        const task = Anime.schedule(Math.floor(start.getTime() / 1000), Math.floor(end.getTime() / 1000))
        asking[n] = task
        if (n === day) airingTask = task
        task.finished.connect(rows => {
            if (!page) return
            delete page.asking[n]
            page.airing = Object.assign({}, page.airing, { [n]: rows })
            page.loadAiring(n + 1)
        })
        task.failed.connect(() => { if (page) delete page.asking[n] })
    }
    onDayChanged: loadAiring()
    onEverythingChanged: loadAiring()
    Component.onCompleted: { loadShows(); loadAiring() }

    // {media, id, title, cover, at, exact, late, unit, open}: one thing due.
    readonly property var due: {
        const q = searchText.trim().toLowerCase()
        const out = {}
        for (const d of dates) out[isoOf(d)] = []
        for (const d of mine || []) for (const it of d.items) {
            const anime = it.media === "anime"
            if (!out[d.day] || (media && it.media !== media)) continue
            const row = { media: it.media, id: anime ? Anime.seriesId(it.anilistId) : it.seriesId, title: it.title, cover: it.cover, at: it.at, exact: !it.guess, late: it.late === true,
                unit: anime ? (it.unit > 0 ? qsTr("Episode %1").arg(it.unit) : qsTr("Next episode")) : it.unit > 0 ? qsTr("Chapter %1").arg(it.unit) : qsTr("Next chapter"), entry: it }
            if (matchesSearch(row, q)) out[d.day].push(row)
        }
        if (!media || media === "anime") for (const s of shows) if (out[s.airDate]) {
            const row = { media: "anime", id: s.entry.id, title: s.title, cover: s.cover, at: 0, exact: false, late: false,
                unit: qsTr("S%1 E%2").arg(s.season).arg(s.number) + (s.episodeTitle ? " · " + s.episodeTitle : ""), series: s.entry }
            if (matchesSearch(row, q)) out[s.airDate].push(row)
        }
        return out
    }
    readonly property var aired: {
        const q = searchText.trim().toLowerCase()
        const mapped = (airing[day] || []).map(a => ({ media: "anime", id: "", title: a.title, cover: a.coverSmall || a.cover, at: a.airingAt, exact: true, late: false, series: a,
            unit: !a.airingEpisode ? "" : (a.airingEpisodeLast ? qsTr("Episodes %1–%2").arg(a.airingEpisode).arg(a.airingEpisodeLast) : qsTr("Episode %1").arg(a.airingEpisode)) + (a.episodes ? qsTr(" of ") + a.episodes : "") }))
        return q ? mapped.filter(it => matchesSearch(it, q)) : mapped
    }
    readonly property var rows: everything ? aired : due[isoOf(dates[day])] || []
    readonly property bool waits: everything ? !airing[day] : mine === null
    readonly property bool quiet: !everything && mine !== null && !radar.loading && Object.keys(due).every(k => !due[k].length)
    readonly property var medias: ["comic", "novel", "anime"].filter(m => (mine || []).some(d => d.items.some(i => i.media === m)) || (m === "anime" && shows.length > 0))

    function open(it, cover) {
        if (it.series) Router.openSeries(it.series, cover)
        else if (it.media === "anime") Router.openSeries({ media: "anime", anilistId: it.entry.anilistId, title: it.title, cover: it.cover }, cover)
        else Router.openSeries(Library.seriesRow(it.id), cover)
    }
    property real now: Date.now() / 1000
    Timer { interval: 60000; repeat: true; running: page.visible; onTriggered: page.now = Date.now() / 1000 }
    function past(it) { return it.exact && it.at < now }
    // The time as this device writes it: a longer one ("10:28 PM") a little
    // smaller, in a wider column.
    TextMetrics { id: widest; text: Router.clock(new Date(2026, 0, 1, 22, 28)); font.family: Theme.fontDisplay; font.pixelSize: Math.round(17 * Theme.textScale); font.weight: Font.DemiBold }
    readonly property real timeRoom: Math.min(70 * Math.max(1, Theme.textScale), Math.max(56 * Math.max(1, Theme.textScale), widest.advanceWidth + 2))
    readonly property int timeSize: Math.floor(widest.font.pixelSize * Math.min(1, (timeRoom - 2) / widest.advanceWidth))
    function clock(it) { return it.exact ? Router.clock(new Date(it.at * 1000)) : it.late ? qsTr("due") : it.at ? qsTr("about") : "" }
    // Under the time: how long until then, or which part of the day.
    function until(it, n) {
        if (it.exact) {
            const minutes = Math.round((it.at - now) / 60)
            return minutes <= 0 ? qsTr("out now") : n > 0 ? dayName(n) : minutes < 60 ? qsTr("in %1 min").arg(minutes) : qsTr("in %1 h").arg(Math.round(minutes / 60))
        }
        if (it.late || !it.at) return it.late ? qsTr("any time") : ""
        const h = new Date(it.at * 1000).getHours()
        return h < 5 ? qsTr("night") : h < 11 ? qsTr("morning") : h < 14 ? qsTr("noon") : h < 18 ? qsTr("afternoon") : qsTr("evening")
    }
    function dayName(n) { return n === 0 ? qsTr("Today") : n === 1 ? qsTr("Tomorrow") : Router.weekday(dates[n]) }
    function show(n) {
        if (n === day) return
        arrive.side(n > day ? 1 : -1)
        day = n
    }

    // Whether its chapters and episodes are told of.
    component Bell: IconButton {
        property string series
        readonly property bool saved: !!series && Library.isSaved(series)
        property int turns: 0
        readonly property bool muted: { turns; return saved && Library.seriesSettings(series).muted === true }
        visible: saved
        diameter: 44
        iconSize: 19
        iconName: muted ? "bell-off" : "bell"
        iconColor: muted ? Theme.textFaint : Theme.text
        tip: muted ? qsTr("Unmute notifications") : qsTr("Mute notifications")
        onClicked: { Library.setSeriesSetting(series, "muted", muted ? undefined : true); ++turns }
    }
    // A day of the strip, or at the head of a week's column.
    component Day: AbstractButton {
        id: tile
        property int n
        property bool across: false
        property bool on: false
        readonly property int many: page.everything ? 0 : (page.due[page.isoOf(page.dates[n])] || []).length
        readonly property color ink: on ? Theme.accentInk : Theme.text
        hoverEnabled: !Theme.touch
        focusPolicy: Qt.TabFocus
        Accessible.role: Accessible.PageTab
        Accessible.name: page.dayName(n) + " " + page.dates[n].getDate()
        Accessible.selected: on
        background: Rectangle {
            radius: Math.round((tile.across ? 14 : 16) * Theme.roundness)
            color: tile.on ? Theme.accent : Theme.glass ? "transparent" : tile.hovered || tile.pressed ? Theme.surface2 : tile.across ? Theme.surface : "transparent"
            border.width: tile.visualFocus ? 2 : 0
            border.color: tile.on ? Theme.text : Theme.accent
            GlassCard { visible: Theme.glass && tile.across && !tile.on; radius: parent.radius }
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
        contentItem: Item {
            Text {
                id: name
                x: tile.across ? number.x + number.width + 8 : 0
                y: tile.across ? (parent.height - height) / 2 : 11
                width: tile.across ? parent.width - x - 8 : parent.width
                horizontalAlignment: tile.across ? Text.AlignLeft : Text.AlignHCenter
                text: tile.n === 0 ? qsTr("Today") : Router.weekday(page.dates[tile.n], true)
                elide: Text.ElideRight
                color: Theme.alpha(tile.ink, 0.72)
                font.family: Theme.fontSans
                font.pixelSize: tile.across ? 13 : 12
            }
            Text {
                id: number
                x: tile.across ? 12 : 0
                y: tile.across ? (parent.height - height) / 2 : 27
                width: tile.across ? implicitWidth : parent.width
                horizontalAlignment: Text.AlignHCenter
                text: page.dates[tile.n].getDate()
                color: tile.ink
                font.family: Theme.fontDisplay
                font.pixelSize: tile.across ? 20 : 19
                font.weight: Font.DemiBold
            }
            Row {
                visible: !tile.across
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height - 11
                spacing: 3
                Repeater { model: Math.min(3, tile.many); Rectangle { width: 4; height: 4; radius: 2; color: tile.ink } }
            }
        }
    }

    ActionMenu { id: menu }
    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 40

        Column {
            id: column
            y: Theme.compact ? 0 : 20
            width: parent.width
            TabHead {
                title: qsTr("Coming up")
                showBack: true
                note: page.everything || !page.media ? "" : ({ comic: qsTr("Comics"), novel: qsTr("Novels"), anime: qsTranslate("ShowsPage", "Shows") })[page.media]
                moreFor: page.everything || page.medias.length < 2 ? null : () => [{ value: "", label: qsTr("All") }, { value: "comic", label: qsTr("Comics") },
                    { value: "novel", label: qsTr("Novels") }, { value: "anime", label: qsTranslate("ShowsPage", "Shows") }]
                    .filter(o => !o.value || page.medias.indexOf(o.value) >= 0).map(o => ({ text: o.label, checked: page.media === o.value, run: () => page.media = o.value }))
                RoundButton { visible: page.wide; enabled: page.week > 0; opacity: enabled ? 1 : 0.4; iconName: "chevron-left"; tip: qsTr("Week before"); onClicked: { arrive.side(-1); page.week = 0; if (page.day > 6) page.day -= 7 } }
                RoundButton { visible: page.wide; enabled: page.week < 1; opacity: enabled ? 1 : 0.4; iconName: "chevron-right"; tip: qsTr("Week after"); onClicked: { arrive.side(1); page.week = 1; if (page.day < 7) page.day += 7 } }
            }
            Item { width: 1; height: 6 }
            PageWords {
                arrive: arrive
                options: [{ value: "", label: qsTr("Yours") }, { value: "all", label: qsTr("Everything") }]
                value: page.everything ? "all" : ""
                onPicked: value => page.everything = value === "all"
            }
            Item { width: 1; height: 8 }
            ScTextField {
                id: upcomingSearch
                x: Theme.gutter
                width: Math.min(320, Math.max(160, parent.width - 2 * Theme.gutter))
                height: 36
                leftPadding: 34
                rightPadding: text.length > 0 ? 30 : 12
                placeholderText: qsTr("Filter upcoming titles…")
                placeholderTextColor: Theme.textFaint
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                text: page.searchText
                onTextChanged: page.searchText = text
                background: Rectangle {
                    radius: Theme.radiusMd
                    color: Theme.surface2
                    border.width: 1
                    border.color: upcomingSearch.activeFocus ? Theme.accent : Theme.border
                }
                Icon {
                    x: 11
                    anchors.verticalCenter: parent.verticalCenter
                    name: "search"
                    size: 14
                    color: Theme.textFaint
                }
                IconButton {
                    visible: upcomingSearch.text.length > 0
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    diameter: 28
                    iconSize: 13
                    iconName: "x"
                    tip: qsTr("Clear")
                    onClicked: upcomingSearch.text = ""
                }
            }
            Item { width: 1; height: page.wide ? 12 : 10 }

            // A phone's days: a week at a time, the next behind it.
            ListView {
                id: strip
                visible: !page.wide
                width: parent.width
                height: 68
                readonly property real each: (width - 2 * Theme.gutter) / 7
                orientation: ListView.Horizontal
                leftMargin: Theme.gutter
                rightMargin: Theme.gutter
                boundsBehavior: Flickable.StopAtBounds
                maximumFlickVelocity: 1
                model: visible ? 14 : 0
                SnapRow { flick: strip; stride: strip.each * 7 }
                delegate: Item {
                    id: slot
                    required property int index
                    width: strip.each
                    height: strip.height
                    Day { anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(64, strip.each - 4); height: parent.height; n: slot.index; on: page.day === slot.index; onClicked: page.show(slot.index) }
                }
            }
            // A computer's: the week, each with what is due under it.
            Row {
                id: weekRow
                visible: page.wide
                x: Theme.gutter
                width: parent.width - 2 * x
                spacing: 14
                Repeater {
                    model: page.wide ? 7 : 0
                    Column {
                        id: dayColumn
                        required property int index
                        readonly property int n: page.week * 7 + index
                        width: (weekRow.width - 6 * weekRow.spacing) / 7
                        spacing: 18
                        Day { width: parent.width; height: 52; n: dayColumn.n; across: true; on: page.everything ? page.day === dayColumn.n : dayColumn.n === 0; enabled: page.everything; opacity: 1; onClicked: page.show(dayColumn.n) }
                        Repeater {
                            id: spots
                            readonly property var list: page.everything ? [] : page.due[page.isoOf(page.dates[dayColumn.n])] || []
                            property bool all: false
                            model: all ? list : list.slice(0, 6)
                            TitleButton {
                                id: spot
                                required property var modelData
                                width: dayColumn.width
                                height: art.height + words.height + 8
                                item: ({ id: modelData.id, media: modelData.media, title: modelData.title, cover: modelData.cover })
                                radius: Theme.radiusCover
                                picture: art
                                hasMenu: !!modelData.id
                                Accessible.name: [modelData.title, modelData.unit, page.clock(modelData)].filter(Boolean).join(", ")
                                opacity: (page.past(modelData) ? 0.5 : 1) * arrive.shown
                                transform: Translate { x: arrive.dx }
                                background: null
                                onOpened: (item, cover) => page.open(modelData, cover)
                                contentItem: Item {
                                    Cover {
                                        id: art
                                        width: parent.width
                                        height: 176
                                        radius: Theme.radiusCover
                                        source: spot.modelData.cover || ""
                                        title: spot.modelData.title
                                        scale: spot.pressed ? 0.98 : 1
                                        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                                    }
                                    Column {
                                        id: words
                                        y: art.height + 8
                                        width: parent.width
                                        spacing: 1
                                        Text {
                                            readonly property string part: page.until(spot.modelData, dayColumn.n)
                                            visible: text.length > 0
                                            width: parent.width
                                            text: spot.modelData.exact ? page.clock(spot.modelData) : part ? part.charAt(0).toUpperCase() + part.slice(1) : ""
                                            elide: Text.ElideRight
                                            color: Theme.text
                                            font.family: Theme.fontDisplay
                                            font.pixelSize: Theme.textMd
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            width: parent.width
                                            text: spot.modelData.title
                                            textFormat: Text.PlainText
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 2
                                            elide: Text.ElideRight
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.textMd
                                            font.weight: Font.DemiBold
                                        }
                                        Text {
                                            width: parent.width
                                            text: spot.modelData.unit
                                            textFormat: Text.PlainText
                                            elide: Text.ElideRight
                                            color: Theme.textMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.textSm
                                        }
                                    }
                                }
                            }
                        }
                        ScButton { visible: spots.list.length > 6 && !spots.all; variant: "ghost"; text: qsTr("Show all %1").arg(spots.list.length); onClicked: spots.all = true }
                    }
                }
            }
            Item { width: 1; height: 14 }
            Arrive { id: arrive }

            Grid {
                id: list
                visible: !page.wide || page.everything
                x: Theme.gutter
                width: parent.width - 2 * x
                columns: page.wide ? (width >= 1100 ? 3 : 2) : 1
                columnSpacing: 32
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }
                Repeater {
                    model: list.visible ? page.rows : []
                    TitleButton {
                        id: row
                        required property var modelData
                        width: (list.width - (list.columns - 1) * list.columnSpacing) / list.columns
                        height: Math.round(92 * Math.max(1, Theme.textScale))
                        item: ({ id: modelData.id, media: modelData.media, title: modelData.title, cover: modelData.cover, anilistId: modelData.series?.anilistId || 0 })
                        picture: cover
                        opacity: page.past(modelData) ? 0.55 : 1
                        Accessible.name: [page.clock(modelData), modelData.title, modelData.unit].filter(Boolean).join(", ")
                        onOpened: (item, cover) => page.open(modelData, cover)
                        background: Rectangle {
                            anchors.fill: parent
                            anchors.leftMargin: -10
                            anchors.rightMargin: -10
                            radius: row.radius
                            color: row.pressed || row.hovered ? Theme.surface2 : "transparent"
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                        }
                        contentItem: Item {
                            Column {
                                id: time
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.round(page.timeRoom)
                                spacing: 1
                                Text {
                                    width: parent.width
                                    visible: text.length > 0
                                    text: page.clock(row.modelData)
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: 11
                                    color: Theme.text
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: page.timeSize
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    width: parent.width
                                    visible: text.length > 0
                                    text: page.until(row.modelData, page.day)
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: 9
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Math.round(12 * Theme.textScale)
                                }
                            }
                            Cover {
                                id: cover
                                x: time.width + 14
                                anchors.verticalCenter: parent.verticalCenter
                                width: 54
                                height: 76
                                radius: Math.round(10 * Theme.roundness)
                                source: row.modelData.cover || ""
                                title: row.modelData.title
                                titleSize: 10
                                titleMargin: 5
                            }
                            Column {
                                anchors.left: cover.right
                                anchors.leftMargin: 14
                                anchors.right: bell.visible ? bell.left : parent.right
                                anchors.rightMargin: bell.visible ? 4 : 0
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                Text {
                                    width: parent.width
                                    text: row.modelData.title
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Math.round(15 * Theme.textScale)
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    width: parent.width
                                    visible: text.length > 0
                                    text: row.modelData.unit
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textSm
                                }
                            }
                            Bell { id: bell; anchors.right: parent.right; anchors.rightMargin: -10; anchors.verticalCenter: parent.verticalCenter; series: row.modelData.id }
                        }
                    }
                }
            }
            StateView {
                readonly property var asked: page.everything ? page.airingTask : page.radar
                width: parent.width
                within: flick
                end: 40
                task: page.waits ? asked : null
                empty: !page.waits && (page.wide && !page.everything ? page.quiet : page.rows.length === 0)
                emptyTitle: page.searchText.trim().length > 0 ? qsTr("Nothing matches") : page.quiet ? qsTr("Nothing expected soon") : qsTr("Nothing on this day")
                emptyIcon: "calendar"
                onRetry: { if (page.everything) { page.airingTask = null; page.loadAiring() } else page.radar = Upkeep.radar(14) }
            }
        }
    }
    BackToTop { flick: flick }
}
