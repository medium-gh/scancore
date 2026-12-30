import QtQuick
import QtQuick.Controls.Basic
import Scancore

// What is kept on this device: how much room it takes, what is on its way,
// and each series with its chapters or episodes under it.
Item {
    id: page
    readonly property bool inUse: false
    readonly property Flickable scroller: list
    readonly property var keeps: ["expanded", "media"]
    readonly property bool wide: width >= 880
    property string media: ""
    property var task: Downloads.items()

    // Measured in the background (a big folder takes seconds); what was
    // known stays while it is measured again.
    property var space: null
    property var spaceTask: Downloads.space()
    property string diskSizeText: ""
    property var sizeOnDiskTask: Downloads.sizeOnDisk()
    Connections {
        target: page.spaceTask
        function onFinished(result) { page.space = result; page.measured = true }
        function onFailed() { page.measured = true }
    }
    Connections {
        target: page.sizeOnDiskTask
        function onFinished(result) { page.diskSizeText = String(result || "") }
    }
    // The list goes by size: it waits for that a moment, not longer.
    property bool measured: false
    Timer { interval: 700; running: !page.measured; onTriggered: page.measured = true }

    Connections {
        target: Downloads
        function onChanged() { refresh.restart() }
    }
    // (What was watched or read meanwhile.)
    Connections {
        target: Library
        function onChanged() { if (page.visible) refresh.restart() }
    }
    onVisibleChanged: if (visible) refresh.restart()
    Timer { id: refresh; interval: 250; onTriggered: page.task = Downloads.items() }

    // Running downloads refresh this list several times a second. The rows
    // are replaced only when downloads come, go or change state; page counts
    // are read from `progress`, so rows (and the scroll position) stay put.
    property var items: []
    property var progress: ({})
    property string shape: ""
    Connections {
        target: page.task
        function onFinished(result) {
            const counts = {}
            for (const i of result) counts[i.id] = { done: i.done, total: i.total, estimate: i.estimatedSize || "" }
            page.progress = counts
            const shape = JSON.stringify(result.map(i => [i.id, i.status, i.error, i.still, i.completed, Math.round((i.percent || 0) * 50)]))
            if (shape !== page.shape) {
                page.shape = shape
                page.items = result
            }
        }
    }
    // Measuring walks the whole downloads folder, so only when what is saved
    // changes, not on every page of a running download.
    readonly property int savedCount: items.reduce((n, i) => n + (i.status === "done" ? (i.linked || 1) : 0), 0)
    onSavedCountChanged: if (measured) again.restart()
    readonly property int songCount: songs.length
    onSongCountChanged: if (measured) again.restart()
    Timer { id: again; interval: 1500; onTriggered: { page.spaceTask = Downloads.space(); page.sizeOnDiskTask = Downloads.sizeOnDisk() } }
    readonly property int failedCount: items.filter(i => i.status === "failed").length
    readonly property int queueRemainingCount: items.filter(i => i.status !== "done" && i.status !== "failed").length
    readonly property int linkedDownloadsCount: {
        App.dependOn(Downloads.revision)
        return Downloads.linkedCount()
    }
    property string searchFilter: ""
    property string sortBy: "size" // "size" | "title" | "chapters" | "recent"
    property var epubTask: null

    function exportNovel(g) {
        const task = Downloads.exportEpub(g.seriesId)
        epubTask = task
        task.finished.connect(r => {
            if (r && r.shared) Router.toast(qsTr("EPUB ready to share"), "success")
            else if (r && r.path) Router.toast(qsTr("EPUB exported to %1").arg(r.path), "success")
            else Router.toast(qsTr("EPUB exported"), "success")
        })
        task.failed.connect(e => Router.toast(e, "error"))
    }

    // One per series. (Those of Mihon's folder are one row each already.)
    function grouped(list) {
        const out = [], by = {}
        for (const i of list) {
            const key = i.linked ? "linked:" + i.seriesId : i.seriesId
            let g = by[key]
            if (!g) { g = by[key] = { key: key, seriesId: i.seriesId, first: i, items: [] }; out.push(g) }
            g.items.push(i)
        }
        return out
    }
    readonly property var coming: grouped(items.filter(i => i.status !== "done"))
    readonly property var kept: grouped(items.filter(i => i.status === "done"))
    readonly property var songs: { App.dependOn(KeptSongs.revision); return KeptSongs.songs() }
    readonly property var medias: ["comic", "novel", "anime"].filter(m => kept.some(g => (g.first.media || "comic") === m)).concat(songs.length ? ["music"] : [])
    readonly property bool any: items.length > 0 || songs.length > 0 || KeptSongs.pending > 0
    readonly property string shown: medias.indexOf(media) >= 0 ? media : medias[0] || ""
    function sizeOf(g) { return space && !g.first.linked ? Number(space.series[g.seriesId] || 0) : 0 }
    function newestOf(g) {
        let max = 0
        for (const it of g.items) {
            const t = it.createdAt ? new Date(it.createdAt).getTime() : 0
            if (!isNaN(t) && t > max) max = t
        }
        return max
    }
    readonly property var series: {
        const q = searchFilter.trim().toLowerCase()
        const rows = kept
            .filter(g => (g.first.media || "comic") === shown)
            .filter(g => !q || String(g.first.seriesTitle || "").toLowerCase().includes(q) || String(g.first.source || "").toLowerCase().includes(q))
            .map(g => ({ g: g, size: sizeOf(g), count: g.first.linked || g.items.length, recent: newestOf(g) }))
        rows.sort(function(a, b) {
            if (sortBy === "title") return String(a.g.first.seriesTitle || "").localeCompare(String(b.g.first.seriesTitle || ""))
            if (sortBy === "chapters") return (b.count - a.count) || (b.size - a.size)
            if (sortBy === "recent") return (b.recent - a.recent) || (b.size - a.size)
            return b.size - a.size
        })
        return rows
    }

    property var expanded: ({})
    // The one opened last: what is in it comes in softly.
    property string opening: ""
    Timer { id: opened; interval: Motion.slow; onTriggered: page.opening = "" }
    function toggle(key) {
        const next = Object.assign({}, expanded)
        opening = next[key] ? "" : key
        opened.restart()
        if (next[key]) delete next[key]
        else {
            next[key] = true
            // The pictures of its episodes, where some are not here yet.
            const show = kept.find(g => g.key === key && g.first.media === "anime")
            if (show && show.items.some(i => !i.still)) stills = Downloads.fetchStills(show.seriesId)
        }
        expanded = next
    }
    property var stills: null
    Connections {
        target: page.stills
        function onFinished(came) { if (came > 0) refresh.restart() }
    }
    // The chapter or episode itself, where it was left.
    function openUnit(i) {
        Router.resume({ id: i.seriesId, media: i.media, sourceUrl: i.sourceUrl, title: i.seriesTitle, cover: i.cover, source: i.source, extra: i.extra || {} }, i.unitKey)
    }
    // Chapter and episode order, by the first number in their titles.
    function unitOrder(a, b) {
        const na = parseFloat(((a.unitTitle || "").match(/\d+(\.\d+)?/) || ["NaN"])[0])
        const nb = parseFloat(((b.unitTitle || "").match(/\d+(\.\d+)?/) || ["NaN"])[0])
        if (!isNaN(na) && !isNaN(nb) && na !== nb) return na - nb
        return (a.unitTitle || "") < (b.unitTitle || "") ? -1 : (a.unitTitle || "") > (b.unitTitle || "") ? 1 : 0
    }
    // Series side by side; one opened out has its chapters under its row.
    readonly property int columns: width >= 960 ? 3 : width >= 720 ? 2 : 1
    readonly property real cell: Math.floor((width - 2 * Theme.gutter - (columns - 1) * 32) / columns)
    readonly property var lines: {
        const out = [], n = columns
        if (!measured) return out
        if (shown === "music") {
            for (let i = 0; i < songs.length; i += n) out.push({ kind: "songs", at: i, cells: songs.slice(i, i + n) })
            return out
        }
        for (let i = 0; i < series.length; i += n) {
            const row = series.slice(i, i + n)
            out.push({ kind: "series", cells: row })
            for (const s of row) {
                if (!expanded[s.g.key]) continue
                out.push({ kind: "tools", g: s.g })
                if (s.g.first.linked) continue
                const units = s.g.items.slice().sort(unitOrder)
                for (let k = 0; k < units.length; k += n) out.push({ kind: "units", cells: units.slice(k, k + n) })
            }
        }
        return out
    }
    function countText(g) {
        const n = g.first.linked || g.items.length
        return g.first.media === "anime" ? (n === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(n)) : n === 1 ? qsTr("1 chapter") : qsTr("%1 chapters").arg(n)
    }
    function openSeries(g, cover) {
        const i = g.first
        Router.openSeries({ media: i.media, sourceUrl: i.sourceUrl, title: i.seriesTitle, cover: i.cover, source: i.source, extra: i.extra || {} }, cover)
    }
    // How a download is getting on: "18 of 42 pages".
    function stateOf(i) {
        const c = progress[i.id] || { done: i.done, total: i.total, estimate: "" }
        if (i.status === "failed") return i.error || qsTr("Failed")
        if (i.status === "queued") return qsTr("Waiting")
        return !c.total ? qsTr("Starting…") : i.media === "anime" && c.done === c.total ? qsTr("Merging")
            : i.media === "anime" ? Math.floor(c.done / c.total * 100) + "%" + (c.estimate ? " · ~" + c.estimate : "")
            : c.done + qsTr(" of ") + c.total + qsTr(" pages")
    }

    RemoveDownloadsDialog { id: removeOne }
    property var removing: null
    ConfirmDialog {
        id: removeAll
        heading: page.removing ? qsTr("Delete %1 downloads?").arg(page.removing.items.length) : ""
        message: !page.removing ? ""
            : page.removing.first.media === "anime" ? qsTr("Every downloaded episode of %1 is deleted from this device.").arg(page.removing.first.seriesTitle || "")
            : qsTr("Every downloaded chapter of %1 is deleted from this device.").arg(page.removing.first.seriesTitle || "")
        confirmText: qsTr("Delete")
        destructive: true
        onConfirmed: {
            for (const i of page.removing.items) Downloads.remove(i.id)
            page.removing = null
        }
        onDeclined: page.removing = null
    }
    function drop(g) {
        if (g.first.linked) Downloads.unlinkSeries(g.seriesId)
        else { removing = g; removeAll.open() }
    }
    function turnUnmetered() {
        Downloads.unmetered = !Downloads.unmetered
        Router.toast(Downloads.unmetered ? qsTr("Wi-Fi or Ethernet") : qsTr("Any network"))
    }
    ActionMenu { id: menu }
    LazyPanel { id: tripPanel; TripSheet {} }
    function trip() { tripPanel.get().start() }

    // ------------------------------------------------ the room it takes
    component Room: Column {
        id: room
        readonly property var parts: [["comic", qsTr("Comics")], ["novel", qsTr("Novels")], ["anime", qsTranslate("ShowsPage", "Shows")], ["music", qsTr("Music")], ["other", qsTr("Other")]]
            .map(p => ({ name: p[1], bytes: Number(page.space?.[p[0]] || 0) })).filter(p => p.bytes > 0).sort((a, b) => b.bytes - a.bytes)
        readonly property var tints: [0, 0.34, 0.54, 0.7, 0.82].map(t => Theme.mix(Theme.accent, Theme.base, t))
        spacing: 10
        Row {
            visible: page.series.length > 0 || Number(page.space?.total) > 0 || page.diskSizeText.length > 0
            spacing: 10
            Text {
                id: sum
                text: page.space ? App.formatBytes(page.space.total) : (page.diskSizeText || " ")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Math.round(40 * Theme.textScale)
                font.weight: Font.DemiBold
                font.letterSpacing: -0.8
            }
            Text {
                visible: Number(page.space?.free ?? -1) >= 0
                anchors.baseline: sum.baseline
                text: page.space ? qsTr("%1 free").arg(App.formatBytes(page.space.free)) : ""
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
            }
        }
        Row {
            id: bar
            visible: room.parts.length > 0
            width: parent.width
            height: 8
            spacing: 2
            readonly property real spare: width - (room.parts.length - 1) * 2 - room.parts.length * 4
            Repeater {
                model: room.parts
                Rectangle {
                    required property var modelData
                    required property int index
                    width: 4 + bar.spare * modelData.bytes / Math.max(1, room.parts.reduce((n, p) => n + p.bytes, 0))
                    height: 8
                    color: room.tints[index]
                    topLeftRadius: index === 0 ? 4 : 0
                    bottomLeftRadius: topLeftRadius
                    topRightRadius: index === room.parts.length - 1 ? 4 : 0
                    bottomRightRadius: topRightRadius
                }
            }
        }
        Flow {
            width: parent.width
            spacing: 12
            Repeater {
                model: room.parts
                Row {
                    id: part
                    required property var modelData
                    required property int index
                    spacing: 6
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 3; color: room.tints[part.index] }
                    Text { text: part.modelData.name + " " + App.formatBytes(part.modelData.bytes); color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
                }
            }
        }
        Column {
            id: diskGuard
            visible: !!page.space && Number(page.space.free ?? -1) >= 0
            width: parent.width
            spacing: 5
            readonly property real usedBytes: Number(page.space?.total || 0)
            readonly property real freeBytes: Number(page.space?.free || 0)
            readonly property real ratio: Math.max(0, Math.min(1, usedBytes / Math.max(1, usedBytes + freeBytes)))
            readonly property bool lowSpace: freeBytes < 512 * 1024 * 1024
            readonly property bool criticalSpace: freeBytes < 128 * 1024 * 1024
            readonly property color guardColor: criticalSpace ? Theme.danger : lowSpace ? Theme.warning : Theme.accent
            Rectangle {
                width: parent.width
                height: 6
                radius: 3
                color: Theme.alpha(Theme.text, 0.08)
                Rectangle {
                    width: Math.max(diskGuard.usedBytes > 0 ? 6 : 0, parent.width * diskGuard.ratio)
                    height: parent.height
                    radius: 3
                    color: diskGuard.guardColor
                }
            }
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: diskGuard.criticalSpace ? qsTr("Very low free space · %1 free").arg(App.formatBytes(diskGuard.freeBytes))
                    : diskGuard.lowSpace ? qsTr("Low free space · %1 free").arg(App.formatBytes(diskGuard.freeBytes))
                    : qsTr("%1 on disk · %2 free").arg(page.diskSizeText || App.formatBytes(diskGuard.usedBytes)).arg(App.formatBytes(diskGuard.freeBytes))
                color: diskGuard.lowSpace ? diskGuard.guardColor : Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                font.features: { "tnum": 1 }
            }
        }
        Rectangle {
            visible: page.linkedDownloadsCount > 0
            height: 26
            width: linkedLabel.implicitWidth + 20
            radius: 13
            color: Theme.surface2
            border.width: 1
            border.color: Theme.border
            Text {
                id: linkedLabel
                anchors.centerIn: parent
                text: page.linkedDownloadsCount === 1 ? qsTr("1 linked from Mihon") : qsTr("%1 linked from Mihon").arg(page.linkedDownloadsCount)
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                font.features: { "tnum": 1 }
            }
        }
    }
    // ------------------------------------------------ what is on its way
    component Coming: Column {
        id: queue
        property bool all: false
        readonly property int most: page.wide ? 3 : 4
        spacing: 8
        Rectangle {
            visible: Downloads.waiting && !Downloads.paused && page.coming.length > 0
            width: parent.width
            height: visible ? netWaitRow.implicitHeight + 16 : 0
            radius: Theme.radiusLg
            color: Theme.alpha(Theme.warning, 0.12)
            border.width: 1
            border.color: Theme.alpha(Theme.warning, 0.35)
            Flow {
                id: netWaitRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: 10
                spacing: 8
                Icon {
                    name: Downloads.unmetered ? "wifi" : "wifi-off"
                    size: 16
                    color: Theme.warning
                }
                Text {
                    text: Downloads.forCharger ? qsTr("Waiting for the charger") : Downloads.unmetered ? qsTr("Waiting for unmetered Wi-Fi or Ethernet") : qsTr("Waiting for network")
                    color: Theme.warning
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                }
                ScButton {
                    visible: !Downloads.forCharger
                    compact: true
                    variant: "ghost"
                    text: Downloads.unmetered ? qsTr("Use any network") : qsTr("Wi-Fi only")
                    onClicked: page.turnUnmetered()
                }
            }
        }
        Repeater {
            model: queue.all ? page.coming : page.coming.slice(0, queue.most)
            Column {
                id: one
                required property var modelData
                readonly property var g: modelData
                readonly property var running: g.items.find(i => i.status === "running") || null
                readonly property var failed: g.items.filter(i => i.status === "failed")
                readonly property int waiting: g.items.filter(i => i.status === "queued").length
                readonly property var at: running || g.items.find(i => i.status === "queued") || g.items[0]
                readonly property var count: page.progress[at.id] || { done: at.done, total: at.total }
                readonly property bool open: page.expanded["coming:" + g.key] === true
                width: queue.width
                AbstractButton {
                    id: card
                    width: parent.width
                    height: Math.round(72 * Math.max(1, Theme.textScale))
                    hoverEnabled: !Theme.touch
                    focusPolicy: Qt.TabFocus
                    Accessible.name: [one.g.first.seriesTitle, Router.unitText(one.at.unitTitle), page.stateOf(one.at)].filter(Boolean).join(", ")
                    onClicked: page.toggle("coming:" + one.g.key)
                    background: Rectangle {
                        radius: Math.round(16 * Theme.roundness)
                        color: Theme.glass ? "transparent" : card.hovered || card.pressed ? Theme.surface2 : Theme.surface
                        border.width: card.visualFocus ? 2 : 0
                        border.color: Theme.accent
                        GlassCard { radius: parent.radius; hovered: card.hovered }
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                    }
                    contentItem: Item {
                        Cover {
                            id: face
                            x: 10
                            anchors.verticalCenter: parent.verticalCenter
                            width: 38
                            height: 52
                            radius: Math.round(8 * Theme.roundness)
                            source: one.g.first.cover || ""
                            title: one.g.first.seriesTitle || ""
                            titleSize: 8
                            titleMargin: 4
                        }
                        Column {
                            anchors.left: face.right
                            anchors.leftMargin: 13
                            anchors.right: doings.left
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text {
                                width: parent.width
                                text: one.g.first.seriesTitle || ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Math.round(15 * Theme.textScale)
                                font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width
                                readonly property bool bad: !one.running && !one.waiting && one.failed.length > 0
                                text: bad ? (one.failed.length > 1 ? qsTr("%1 failed").arg(one.failed.length) + " · " : "") + page.stateOf(one.failed[0])
                                    : [Router.unitText(one.at.unitTitle), page.stateOf(one.at), one.waiting > (one.running ? 0 : 1) ? qsTr("%1 more").arg(one.waiting - (one.running ? 0 : 1)) : "",
                                       one.failed.length ? qsTr("%1 failed").arg(one.failed.length) : ""].filter(Boolean).join(" · ")
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: bad ? Theme.danger : Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                        }
                        Row {
                            id: doings
                            anchors.right: parent.right
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            IconButton {
                                visible: one.failed.length > 0
                                diameter: 44
                                iconSize: 18
                                iconName: "refresh-cw"
                                tip: qsTr("Retry failed")
                                onClicked: { for (const i of one.failed) Downloads.retry(i.id) }
                            }
                            IconButton {
                                id: go
                                visible: one.running !== null || one.waiting > 0
                                diameter: 44
                                iconSize: one.running ? 14 : 18
                                iconColor: one.running ? Theme.text : Theme.textFaint
                                iconName: Downloads.paused ? "play-filled" : one.running ? "pause-filled" : "clock"
                                tip: Downloads.paused ? qsTr("Resume queue") : one.running ? qsTr("Pause queue") : qsTr("Download next")
                                onClicked: one.running || Downloads.paused ? Downloads.paused = !Downloads.paused : Downloads.downloadNext(one.at.id)
                                ProgressRing {
                                    visible: one.running !== null
                                    anchors.centerIn: parent
                                    width: 34
                                    height: 34
                                    thickness: 2.5
                                    track: Theme.borderStrong
                                    value: one.count.total > 0 ? one.count.done / one.count.total : 0
                                }
                            }
                        }
                    }
                }
                // Each of them, opened out: the next thirty.
                Column {
                    width: parent.width
                    visible: one.open
                    Repeater {
                        model: one.open ? one.g.items.slice(0, 30) : []
                        Item {
                            id: job
                            required property var modelData
                            width: parent.width
                            height: Math.round(46 * Math.max(1, Theme.textScale))
                            Text {
                                x: 61
                                width: Math.max(0, tools.x - x - 10)
                                anchors.verticalCenter: parent.verticalCenter
                                text: Router.unitText(job.modelData.unitTitle) + " · " + page.stateOf(job.modelData)
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: job.modelData.status === "failed" ? Theme.danger : Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textMd
                            }
                            Row {
                                id: tools
                                anchors.right: parent.right
                                anchors.rightMargin: 6
                                anchors.verticalCenter: parent.verticalCenter
                                IconButton { visible: job.modelData.status === "queued"; iconName: "arrow-up"; iconSize: 17; tip: qsTr("Download next"); onClicked: Downloads.downloadNext(job.modelData.id) }
                                IconButton { visible: job.modelData.status === "failed"; iconName: "refresh-cw"; iconSize: 17; tip: qsTr("Retry"); onClicked: Downloads.retry(job.modelData.id) }
                                IconButton { iconName: "x"; iconSize: 17; iconColor: Theme.textMuted; tip: job.modelData.status === "running" ? qsTr("Stop and delete") : qsTr("Delete"); onClicked: Downloads.remove(job.modelData.id) }
                            }
                        }
                    }
                    Text {
                        visible: one.g.items.length > 30
                        x: 61
                        height: 36
                        text: qsTr("%1 more").arg(one.g.items.length - 30)
                        color: Theme.textFaint
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                }
            }
        }
        ScButton { visible: page.coming.length > queue.most && !queue.all; variant: "ghost"; text: qsTr("Show all %1").arg(page.coming.length); onClicked: queue.all = true }
    }

    // ------------------------------------------------ one of them
    component Come: Translate {
        NumberAnimation on y { running: page.opening.length > 0; from: -8; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic }
    }
    // An episode with its picture: a press plays it.
    component EpisodeLine: EpisodeTile {
        id: tile
        property var unit: ({})
        NumberAnimation on opacity { running: page.opening.length > 0; from: 0; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
        transform: Come {}
        width: page.cell
        sides: 0
        marks: false
        kept: true
        ep: ({ title: unit.unitTitle || "", number: unit.number >= 0 ? unit.number : ((unit.unitTitle || "").match(/\d+(\.\d+)?/) || [""])[0], image: unit.still || unit.image || "" })
        picture: unit.cover || ""
        progress: ({ percent: unit.percent || 0, completed: !!unit.completed })
        job: ({ status: "done" })
        function ask() { removeOne.ask(unit.seriesId, [{ key: unit.unitKey, title: unit.unitTitle }]) }
        onClicked: page.openUnit(unit)
        onUnloadRequested: ask()
        onMenuRequested: (x, y) => menu.openAt(tile, x, y, [{ text: qsTr("Play"), icon: "play", run: () => page.openUnit(unit) }, null, { text: qsTr("Delete"), icon: "trash", danger: true, run: () => tile.ask() }])
    }
    // A chapter: a press opens it.
    component ChapterLine: AbstractButton {
        id: row
        property var unit: ({})
        NumberAnimation on opacity { running: page.opening.length > 0; from: 0; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
        transform: Come {}
        width: page.cell
        height: Math.round(46 * Math.max(1, Theme.textScale))
        hoverEnabled: !Theme.touch
        focusPolicy: Qt.TabFocus
        Accessible.name: [Router.unitText(unit.unitTitle), when.text].filter(Boolean).join(", ")
        onClicked: page.openUnit(unit)
        background: Rectangle {
            x: page.columns > 1 ? -10 : 46
            width: parent.width - x + 10
            radius: Theme.radiusLg
            color: row.pressed || row.hovered ? Theme.surface2 : "transparent"
            border.width: row.visualFocus ? 2 : 0
            border.color: Theme.accent
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
        contentItem: Item {
            Text {
                x: page.columns > 1 ? 0 : 56
                width: Math.min(implicitWidth, when.x - x - 10)
                anchors.verticalCenter: parent.verticalCenter
                text: Router.unitText(row.unit.unitTitle)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: row.unit.completed ? Theme.textFaint : Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
            }
            Text {
                id: when
                anchors.right: bin.left
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                text: Router.ago(row.unit.createdAt)
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
            IconButton {
                id: bin
                anchors.right: parent.right
                anchors.rightMargin: -12
                anchors.verticalCenter: parent.verticalCenter
                iconName: "trash"
                iconSize: 16
                iconColor: Theme.textMuted
                tip: qsTr("Delete")
                onClicked: removeOne.ask(row.unit.seriesId, [{ key: row.unit.unitKey, title: row.unit.unitTitle }])
            }
        }
    }

    Arrive { id: comes }
    ListView {
        id: list
        anchors.fill: parent
        model: page.lines
        clip: true
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        boundsBehavior: Flickable.StopAtBounds
        bottomMargin: 40 + GlassScene.clearance
        Component.onCompleted: GlassScene.track(list)
        ScrollBar.vertical: ScScrollBar {}
        WheelScroll {}
        // At the very top until the reader scrolls, however late the rows and
        // the room come.
        property bool touched: false
        onMovementStarted: touched = true
        function toTop() { if (!touched) Qt.callLater(() => { if (list && !list.touched) list.positionViewAtBeginning() }) }
        onModelChanged: toTop()
        Connections {
            target: list.headerItem
            function onHeightChanged() { list.toTop() }
        }

        header: Column {
            width: list.width
            topPadding: Theme.compact ? 0 : 20
            TabHead {
                id: head
                title: qsTr("Downloads")
                readonly property bool busy: Downloads.paused || page.coming.some(g => g.items.some(i => i.status !== "failed"))
                moreFor: page.wide && !page.failedCount && App.platform !== "android" ? null : () => [
                    page.failedCount ? { text: qsTr("Retry failed"), icon: "refresh-cw", run: () => Downloads.retryFailed() } : undefined,
                    page.failedCount ? { text: qsTr("Clear failed"), icon: "x", run: () => Downloads.clearFinished() } : undefined,
                    page.wide ? undefined : { text: qsTr("Wi-Fi or Ethernet"), checked: Downloads.unmetered, run: () => page.turnUnmetered() },
                    page.wide ? undefined : { text: qsTr("For a trip"), icon: "luggage", run: () => page.trip() },
                    App.platform !== "android" ? undefined : { text: qsTr("Only while charging"), checked: Downloads.charging, run: () => Downloads.charging = !Downloads.charging },
                    App.mobile || page.wide ? undefined : { text: qsTr("Open folder"), icon: "folder-open", run: () => App.openFolder(Downloads.folder()) }].filter(r => r !== undefined)
                RoundButton {
                    visible: head.busy
                    iconName: Downloads.paused ? "play" : "pause"
                    active: Downloads.paused
                    tip: Downloads.paused ? qsTr("Resume queue") : qsTr("Pause queue")
                    onClicked: Downloads.paused = !Downloads.paused
                }
                RoundButton { visible: page.wide; iconName: "luggage"; tip: qsTr("For a trip"); onClicked: page.trip() }
                RoundButton { visible: page.wide; iconName: Downloads.unmetered ? "wifi" : "globe"; tip: Downloads.unmetered ? qsTr("Wi-Fi or Ethernet") : qsTr("Any network"); onClicked: page.turnUnmetered() }
                RoundButton { visible: page.wide && !App.mobile; iconName: "folder-open"; tip: qsTr("Open folder"); onClicked: App.openFolder(Downloads.folder()) }
            }
            Item { width: 1; height: page.any ? 12 : 0 }
            Rectangle {
                visible: page.failedCount > 0
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                height: visible ? failedRow.implicitHeight + 18 : 0
                radius: Theme.radiusLg
                color: Theme.alpha(Theme.danger, 0.12)
                border.width: 1
                border.color: Theme.alpha(Theme.danger, 0.35)
                Flow {
                    id: failedRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 12
                    spacing: 10
                    Text {
                        text: page.failedCount === 1 ? qsTr("1 download failed") : qsTr("%1 downloads failed").arg(page.failedCount)
                        color: Theme.danger
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        font.weight: Font.DemiBold
                        height: 30
                        verticalAlignment: Text.AlignVCenter
                    }
                    ScButton {
                        text: qsTr("Retry all")
                        iconName: "refresh-cw"
                        variant: "primary"
                        compact: true
                        onClicked: {
                            Downloads.retryFailed()
                            Router.toast(qsTr("Retrying failed downloads"), "info")
                        }
                    }
                    ScButton {
                        text: qsTr("Clear failed")
                        iconName: "x"
                        variant: "ghost"
                        compact: true
                        onClicked: Downloads.clearFinished()
                    }
                }
            }
            Item { width: 1; height: page.failedCount > 0 ? 10 : 0 }
            Text {
                visible: page.queueRemainingCount > 0
                x: Theme.gutter
                text: page.queueRemainingCount === 1 ? qsTr("1 item remaining in queue") : qsTr("%1 items remaining in queue").arg(page.queueRemainingCount)
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                bottomPadding: 6
            }
            Item {
                visible: page.any
                x: Theme.gutter
                width: parent.width - 2 * x
                height: page.wide ? Math.max(room.height, queue.height) : room.height + (page.coming.length ? 22 + queue.height : 0)
                Room { id: room; width: page.wide && page.coming.length ? parent.width - 460 - 48 : parent.width }
                Coming {
                    id: queue
                    visible: page.coming.length > 0
                    x: page.wide ? parent.width - width : 0
                    y: page.wide ? 0 : room.height + 22
                    width: page.wide ? 460 : parent.width
                }
            }
            Item { width: 1; height: page.medias.length ? (page.wide ? 26 : 20) : 0 }
            PageWords {
                visible: page.medias.length > 0 && page.measured
                arrive: comes
                options: [{ value: "comic", label: qsTr("Comics") }, { value: "novel", label: qsTr("Novels") }, { value: "anime", label: qsTranslate("ShowsPage", "Shows") }, { value: "music", label: qsTr("Music") }]
                    .filter(o => page.medias.indexOf(o.value) >= 0)
                value: page.shown
                onPicked: value => page.media = value
            }
            Row {
                visible: page.medias.length > 0 && page.measured && page.shown !== "music"
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                topPadding: 8
                bottomPadding: 4
                spacing: 10
                InlineField {
                    width: Math.max(120, parent.width - sortSelect.width - 10)
                    placeholderText: qsTr("Filter downloaded series…")
                    text: page.searchFilter
                    onTextChanged: page.searchFilter = text
                }
                Select {
                    id: sortSelect
                    width: Theme.compact ? 128 : 150
                    model: [
                        { value: "size", label: qsTr("Size") },
                        { value: "title", label: qsTr("Title") },
                        { value: "chapters", label: qsTr("Chapters") },
                        { value: "recent", label: qsTr("Recent") }
                    ]
                    value: page.sortBy
                    onPicked: (v) => page.sortBy = String(v)
                }
            }
            Flow {
                visible: page.medias.length > 0 && page.measured && page.shown !== "music"
                    && (page.searchFilter.trim().length > 0 || page.sortBy !== "size")
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                topPadding: 4
                bottomPadding: 4
                spacing: 8
                Chip {
                    selected: true
                    roomy: true
                    text: qsTr("Clear search & reset sort")
                    trailingIcon: "x"
                    onClicked: {
                        page.searchFilter = ""
                        page.sortBy = "size"
                    }
                }
            }
            Item { width: 1; height: 4 }
            StateView {
                width: list.width
                within: list
                task: page.items.length === 0 ? page.task : null
                visible: !page.any
                empty: page.task && page.task.ok && !page.any
                emptyTitle: qsTr("No downloads yet")
            }
        }

        delegate: Loader {
            id: line
            required property var modelData
            width: list.width
            opacity: comes.shown
            transform: Translate { x: comes.dx; y: comes.dy }
            sourceComponent: modelData.kind === "songs" ? songsLine : modelData.kind === "series" ? seriesLine : modelData.kind === "tools" ? toolsLine : unitsLine
            Component {
                id: songsLine
                Row {
                    leftPadding: Theme.gutter - 8
                    spacing: 16
                    Repeater {
                        model: line.modelData.cells
                        SongRow {
                            required property var modelData
                            required property int index
                            width: page.cell + 16
                            song: modelData
                            onPlayed: MusicQueue.playList(page.songs, line.modelData.at + index)
                        }
                    }
                }
            }
            Component {
                id: seriesLine
                Row {
                    leftPadding: Theme.gutter
                    spacing: 32
                    Repeater {
                        model: line.modelData.cells
                        DayLine {
                            id: row
                            required property var modelData
                            readonly property var g: modelData.g
                            readonly property bool offers: hovered && !Theme.touch
                            width: page.cell
                            item: ({ id: g.seriesId, media: g.first.media, title: g.first.seriesTitle, cover: g.first.cover, source: g.first.source, sourceUrl: g.first.sourceUrl })
                            lit: page.columns > 1 && page.expanded[g.key] === true
                            detail: page.countText(g) + (g.first.linked ? " · " + qsTr("Linked folder") : "")
                            tail: offers || !modelData.size ? "" : App.formatBytes(modelData.size)
                            menuFor: (item, anchor, x, y) => menu.openAt(anchor, x, y, [
                                { text: qsTr("Open series"), icon: "book-open", run: () => page.openSeries(g, row.coverItem) },
                                (g.first.media === "novel" ? { text: qsTr("Export EPUB"), icon: "download", run: () => page.exportNovel(g) } : undefined),
                                null,
                                g.first.linked ? { text: qsTr("Unlink downloads and keep the files"), icon: "x", run: () => page.drop(g) } : { text: qsTr("Delete all"), icon: "trash", danger: true, run: () => page.drop(g) }].filter(x => x !== undefined))
                            onOpened: page.toggle(g.key)
                            IconButton { visible: row.offers; iconName: "book-open"; tip: qsTr("Open series"); onClicked: page.openSeries(row.g, row.coverItem) }
                            IconButton { visible: row.offers && row.g.first.media === "novel"; iconName: "download"; tip: qsTr("Export EPUB"); onClicked: page.exportNovel(row.g) }
                            IconButton { visible: row.offers; iconName: row.g.first.linked ? "x" : "trash"; tip: row.g.first.linked ? qsTr("Unlink downloads and keep the files") : qsTr("Delete all"); onClicked: page.drop(row.g) }
                        }
                    }
                }
            }
            Component {
                id: toolsLine
                Row {
                    leftPadding: Theme.gutter + 56
                    topPadding: 2
                    bottomPadding: 6
                    spacing: 8
                    ScButton { compact: true; iconName: "book-open"; text: qsTr("Open series"); onClicked: page.openSeries(line.modelData.g, null) }
                    ScButton { visible: line.modelData.g.first.media === "novel"; compact: true; variant: "tonal"; iconName: "download"; text: qsTr("Export EPUB"); onClicked: page.exportNovel(line.modelData.g) }
                    ScButton { compact: true; variant: "ghost"; text: line.modelData.g.first.linked ? qsTr("Unlink") : qsTr("Delete all"); onClicked: page.drop(line.modelData.g) }
                }
            }
            Component {
                id: unitsLine
                Row {
                    leftPadding: Theme.gutter
                    spacing: 32
                    Repeater {
                        model: line.modelData.cells
                        Loader {
                            id: slot
                            required property var modelData
                            width: page.cell
                            sourceComponent: modelData.media === "anime" ? episode : chapter
                            Component { id: chapter; ChapterLine { unit: slot.modelData } }
                            Component { id: episode; EpisodeLine { unit: slot.modelData } }
                        }
                    }
                }
            }
        }
    }
    BackToTop { flick: list }
}
