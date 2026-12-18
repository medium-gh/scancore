import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Search over every music source at once: a top result, then each source's
// songs under its name, with how that source is doing (searching, how many,
// nothing, not answering). Your files and saved songs are matched here.
Item {
    id: search
    // The Music page: its sources and songs.
    property var music: null
    property bool open: false
    property string query: ""
    // One task per streaming source: {key, task}.
    property var tasks: []
    property var expanded: ({})
    visible: open || fade.running
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { id: fade; duration: Motion.fast } }
    z: 20

    function show() {
        open = true
        field.text = ""
        query = ""
        tasks = []
        expanded = {}
        field.forceActiveFocus()
    }
    function close() {
        open = false
        field.focus = false
        if (Theme.touch) Qt.inputMethod.hide()
    }
    function run(text) {
        query = text.trim()
        expanded = {}
        if (!query.length || !music) { tasks = []; return }
        tasks = music.live.filter(s => s.kind === "extension" || s.kind === "cloud")
            .map(s => ({ key: s.key, task: Music.searchSource(s.key, query) }))
    }
    function matches(list) {
        const q = query.toLowerCase()
        return list.filter(s => (s.title + " " + (s.artists || []).join(" ") + " " + (s.album || "") + " " + (s.anime || "")).toLowerCase().includes(q))
    }
    // [{source, songs, loading, failed}], in the order the sources are in.
    readonly property var groups: {
        if (!music || !query.length) return []
        const out = []
        for (const s of music.live) {
            if (s.key === "files" && music.folders.length) out.push({ source: s, songs: matches(music.mine), loading: false, failed: false })
            else if (s.key === "saved") out.push({ source: s, songs: matches(music.saved), loading: false, failed: false })
            else {
                const t = tasks.find(x => x.key === s.key)
                if (!t) continue
                out.push({ source: s, songs: t.task.ok ? Array.from(t.task.result) : [], loading: t.task.loading, failed: !t.task.loading && !t.task.ok })
            }
        }
        return out
    }
    readonly property var best: {
        for (const g of groups) if (g.songs.length) return { song: g.songs[0], source: g.source, list: g.songs }
        return null
    }

    Timer { id: settle; interval: 380; onTriggered: search.run(field.text) }

    Rectangle {
        anchors.fill: parent
        color: Theme.glass ? Theme.alpha(Theme.base, 0.96) : Theme.base
        MouseArea { anchors.fill: parent; onWheel: (w) => w.accepted = true }
    }

    Row {
        id: bar
        x: Theme.gutter - 6
        y: Theme.compact ? 12 : 22
        width: parent.width - 2 * Theme.gutter + 6
        spacing: 6
        IconButton {
            anchors.verticalCenter: parent.verticalCenter
            diameter: 42
            iconName: "arrow-left"
            tip: qsTr("Back")
            Accessible.name: tip
            onClicked: search.close()
        }
        SearchField {
            id: field
            width: Math.min(parent.width - 48, 720)
            large: true
            placeholderText: qsTr("Songs, artists, albums")
            onTextChanged: settle.restart()
            onSubmitted: (text) => {
                settle.stop()
                search.run(text)
                if (text.length) MusicQueue.rememberSearch(text)
            }
            Keys.onEscapePressed: search.close()
        }
    }

    ListView {
        id: results
        anchors.fill: parent
        anchors.topMargin: bar.y + bar.height + 10
        clip: true
        model: search.groups
        spacing: 14
        bottomMargin: Math.max(96, GlassScene.clearance + 40)
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        onMovementStarted: if (Theme.touch) Qt.inputMethod.hide()
        WheelScroll {}
        ScrollBar.vertical: ScScrollBar {}
        readonly property real inner: Math.min(width - 2 * Theme.gutter, 900)

        header: Column {
            width: results.width
            spacing: 12
            bottomPadding: 6
            // Recent searches.
            Flow {
                visible: !search.query.length && MusicQueue.recentQueries.length > 0
                x: Theme.gutter
                width: results.inner
                spacing: 8
                Text {
                    width: parent.width
                    text: qsTr("Recent")
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                    bottomPadding: 2
                }
                Repeater {
                    model: search.query.length ? [] : MusicQueue.recentQueries
                    Chip {
                        required property string modelData
                        iconName: "history"
                        text: modelData
                        onClicked: { field.text = modelData; settle.stop(); search.run(modelData) }
                    }
                }
            }
            // The best match.
            AbstractButton {
                id: topCard
                visible: !!search.best
                x: Theme.gutter
                width: results.inner
                height: 96
                hoverEnabled: !Theme.touch
                onClicked: MusicQueue.playList(search.best.list, 0)
                background: Rectangle {
                    radius: Theme.radiusLg
                    color: topCard.hovered ? Theme.surface2 : Theme.glass ? Theme.alpha(Theme.surface, 0.6) : Theme.surface
                    border.width: 1
                    border.color: Theme.border
                }
                Cover {
                    id: topArt
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: 72; height: 72
                    radius: Theme.radiusMd
                    source: search.best ? search.best.song.cover || "" : ""
                    title: search.best ? search.best.song.title || "" : ""
                }
                Column {
                    anchors.left: topArt.right
                    anchors.leftMargin: 14
                    anchors.right: topPlay.left
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Text {
                        text: qsTr("Top result")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                        font.weight: Font.DemiBold
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: 0.6
                    }
                    Text {
                        width: parent.width
                        text: search.best ? search.best.song.title || "" : ""
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.textLg
                        font.weight: Font.Bold
                        elide: Text.ElideRight
                    }
                    Row {
                        width: parent.width
                        spacing: 6
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 6; height: 6; radius: 3; color: search.best ? search.best.source.color : "transparent" }
                        Text {
                            width: parent.width - 12
                            text: search.best ? [search.best.source.name, (search.best.song.artists || []).join(", ")].filter(s => s).join(" · ") : ""
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            elide: Text.ElideRight
                        }
                    }
                }
                IconButton {
                    id: topPlay
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    diameter: 46
                    filled: true
                    iconName: "play"
                    tip: qsTr("Play")
                    onClicked: MusicQueue.playList(search.best.list, 0)
                }
            }
        }

        delegate: Item {
            id: slot
            required property var modelData
            width: results.width
            height: group.height
        Column {
            id: group
            readonly property var g: slot.modelData
            readonly property bool more: !!search.expanded[g.source.key]
            x: Theme.gutter - 8
            width: results.inner + 16
            // Its name and how it is doing.
            Item {
                width: parent.width
                height: 36
                Rectangle { x: 8; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: group.g.failed ? Theme.warning : group.g.source.color }
                Text {
                    x: 24
                    anchors.verticalCenter: parent.verticalCenter
                    text: group.g.source.name
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.Bold
                }
                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    Spinner { visible: group.g.loading; size: 14; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: group.g.loading ? qsTr("Searching…") : group.g.failed ? qsTr("Not answering")
                            : group.g.songs.length === 0 ? qsTr("Nothing") : group.g.songs.length === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(group.g.songs.length)
                        color: group.g.failed ? Theme.warning : Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                }
            }
            // Ghost rows while it is asked.
            Repeater {
                model: group.g.loading ? 2 : 0
                Item {
                    width: group.width
                    height: 64
                    Shimmer { x: 8; anchors.verticalCenter: parent.verticalCenter; width: 48; height: 48; radius: Theme.radiusSm }
                    Shimmer { x: 68; y: 16; width: Math.min(260, parent.width * 0.5); height: 12; radius: 6 }
                    Shimmer { x: 68; y: 36; width: Math.min(160, parent.width * 0.3); height: 10; radius: 5 }
                }
            }
            Repeater {
                model: group.more ? group.g.songs : group.g.songs.slice(0, 4)
                SongRow {
                    required property var modelData
                    required property int index
                    width: group.width
                    song: modelData
                    onPlayed: MusicQueue.playList(group.g.songs, index)
                }
            }
            ScButton {
                visible: group.g.songs.length > 4
                x: 8
                compact: true
                variant: "ghost"
                iconName: group.more ? "chevron-up" : "chevron-down"
                text: group.more ? qsTr("Fewer") : qsTr("All %1").arg(group.g.songs.length)
                onClicked: {
                    const e = Object.assign({}, search.expanded)
                    e[group.g.source.key] = !group.more
                    search.expanded = e
                }
            }
        }
        }

        footer: Item {
            width: results.width
            height: none.visible ? 200 : 0
            StateView {
                id: none
                anchors.fill: parent
                visible: search.query.length > 0 && search.groups.length > 0 && !search.best && !search.groups.some(g => g.loading)
                empty: true
                emptyTitle: qsTr("No songs found")
                emptyIcon: "search"
            }
        }
    }
}
