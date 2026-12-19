import QtQuick
import QtQuick.Controls.Basic
import Scancore

// YouTube Music's search: suggestions while typing, then a top result and
// songs, albums, artists and playlists, or one kind of them at a time
// (the chips), more of them as the list scrolls. A song plays with a
// radio after it.
Item {
    id: search
    property bool open: false
    property string query: ""
    property string filter: ""
    property var task: null
    property var suggestTask: null
    // Pages after the first (a filter's list goes on).
    property var extra: []
    property string next: ""
    property var moreTask: null
    // Typing since the last search: suggestions show instead of results.
    property bool typing: false
    visible: open || fade.running
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { id: fade; duration: Motion.fast } }
    z: 20

    readonly property var result: task && task.ok ? task.result : null
    readonly property var searches: { App.dependOn(Music.ytmRevision); return Music.ytmSearches() }

    function show() {
        open = true
        field.text = ""
        query = ""
        filter = ""
        task = null
        typing = false
        field.forceActiveFocus()
    }
    function close() {
        open = false
        field.focus = false
        if (Theme.touch) Qt.inputMethod.hide()
    }
    function run(text, keepFilter) {
        settle.stop()
        query = text.trim()
        typing = false
        if (!keepFilter) filter = ""
        extra = []
        next = ""
        moreTask = null
        if (!query.length) { task = null; return }
        Music.ytmAddSearch(query)
        const t = Music.ytmSearch(query, filter)
        task = t
        t.finished.connect(r => { if (search.task === t) search.next = r.next || "" })
        if (Theme.touch) Qt.inputMethod.hide()
        list.touched = false
        list.positionViewAtBeginning()
    }
    function pickFilter(id) {
        filter = filter === id ? "" : id
        run(query, true)
    }
    function loadMore() {
        if (!next || (moreTask && moreTask.loading)) return
        const t = Music.ytmSearch(query, filter, next)
        moreTask = t
        t.finished.connect(r => {
            if (search.moreTask !== t) return
            search.extra = search.extra.concat(r.items || r.songs || [])
            search.next = r.next || ""
        })
    }
    function playSong(song) {
        MusicQueue.playList([song], 0)
        MusicQueue.radioFrom(song, true)
    }
    function openItem(item) {
        if (item.kind === "song") playSong(item)
        else Router.openMusicItem(item)
    }

    Timer {
        id: settle
        interval: 160
        onTriggered: search.suggestTask = field.text.trim().length ? Music.ytmSuggest(field.text) : null
    }

    // The list's rows: {type: heading | song | item | query, ...}.
    readonly property var rows: {
        if (typing && field.text.trim().length) {
            const s = suggestTask && suggestTask.ok ? suggestTask.result : null
            if (!s) return []
            return (s.queries || []).map(q => ({ type: "query", text: q }))
                .concat((s.items || []).map(i => ({ type: i.kind === "song" ? "song" : "item", item: i })))
        }
        if (!result) return []
        if (filter) return (result.items || []).concat(extra).map(i => ({ type: i.kind === "song" ? "song" : "item", item: i }))
        const out = []
        for (const sh of (result.shelves || [])) {
            const match = (result.filters || []).find(f => f.title === sh.title)
            out.push({ type: "heading", title: sh.title, filter: match ? match.id : "" })
            for (const i of sh.items.slice(0, sh.kind === "songs" ? 4 : 3))
                out.push({ type: i.kind === "song" ? "song" : "item", item: i })
        }
        return out
    }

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
            placeholderText: qsTr("Songs, albums, artists")
            onTextChanged: { search.typing = text.trim() !== search.query; settle.restart() }
            onSubmitted: (text) => search.run(text)
            Keys.onEscapePressed: search.close()
        }
    }

    // Kinds of results.
    Flickable {
        id: chips
        visible: !search.typing && !!search.result && (search.result.filters || []).length > 0
        y: bar.y + bar.height + 10
        width: parent.width
        height: visible ? 40 : 0
        contentWidth: chipRow.width + 2 * Theme.gutter
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Row {
            id: chipRow
            x: Theme.gutter
            spacing: 8
            Repeater {
                model: search.result ? search.result.filters : []
                Chip {
                    required property var modelData
                    text: modelData.title
                    selected: search.filter === modelData.id
                    onClicked: search.pickFilter(modelData.id)
                }
            }
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        anchors.topMargin: chips.y + chips.height + 8
        clip: true
        model: search.rows
        bottomMargin: Math.max(96, GlassScene.clearance + 40)
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        property bool touched: false
        onMovementStarted: { touched = true; if (Theme.touch) Qt.inputMethod.hide() }
        onAtYEndChanged: if (atYEnd && search.filter) search.loadMore()
        WheelScroll {}
        ScrollBar.vertical: ScScrollBar {}
        readonly property real inner: Math.min(width - 2 * Theme.gutter, 900)

        header: Column {
            width: list.width
            onHeightChanged: if (!list.touched) Qt.callLater(() => { if (!list.touched) list.positionViewAtBeginning() })
            spacing: 12
            bottomPadding: 6
            // Recent searches.
            Item {
                visible: !search.query.length && !search.typing && search.searches.length > 0
                x: Theme.gutter
                width: list.inner
                height: visible ? 32 : 0
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Recent")
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                }
                ScButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    compact: true
                    variant: "ghost"
                    text: qsTr("Clear")
                    onClicked: Music.ytmClearSearches()
                }
            }
            Flow {
                visible: !search.query.length && !search.typing && search.searches.length > 0
                x: Theme.gutter
                width: list.inner
                spacing: 8
                Repeater {
                    model: search.query.length || search.typing ? [] : search.searches
                    Chip {
                        required property string modelData
                        iconName: "history"
                        text: modelData
                        onClicked: { field.text = modelData; search.run(modelData) }
                    }
                }
            }
            // The top result.
            AbstractButton {
                id: top
                readonly property var it: !search.typing && !search.filter && search.result && search.result.top ? search.result.top : null
                readonly property bool artist: !!it && it.kind === "artist"
                visible: !!it
                x: Theme.gutter
                width: list.inner
                height: visible ? topColumn.height + 32 : 0
                hoverEnabled: !Theme.touch
                onClicked: search.openItem(it)
                background: Rectangle {
                    radius: Theme.radiusXl
                    color: top.hovered ? Theme.surface2 : Theme.glass ? Theme.alpha(Theme.surface, 0.6) : Theme.surface
                    border.width: 1
                    border.color: Theme.border
                    clip: true
                    // The cover's colours, softly behind.
                    Cover {
                        anchors.fill: parent
                        opacity: 0.16
                        radius: parent.radius
                        source: top.it ? top.it.cover || "" : ""
                        zoom: 1.6
                    }
                }
                Column {
                    id: topColumn
                    x: 16
                    y: 16
                    width: parent.width - 32
                    spacing: 12
                    Row {
                        width: parent.width
                        spacing: 16
                        Cover {
                            id: topArt
                            width: Theme.compact ? 84 : 104
                            height: width
                            radius: top.artist ? width / 2 : Theme.radiusMd
                            source: top.it ? top.it.cover || "" : ""
                            title: top.it ? top.it.title || "" : ""
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - topArt.width - 16
                            spacing: 4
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
                                text: top.it ? top.it.title || "" : ""
                                color: Theme.text
                                font.family: Theme.fontDisplay
                                font.pixelSize: Theme.text2xl
                                font.weight: Font.Bold
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: top.it ? top.it.label || top.it.subtitle || (top.it.artists || []).join(", ") : ""
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                                elide: Text.ElideRight
                            }
                        }
                    }
                    Row {
                        spacing: 8
                        ScButton {
                            variant: "primary"
                            iconName: top.it && top.it.kind === "song" ? "play" : top.artist ? "radio" : "chevron-right"
                            text: top.it && top.it.kind === "song" ? qsTr("Play") : top.artist ? qsTr("Radio") : qsTr("Open")
                            onClicked: {
                                if (top.it.kind === "artist") {
                                    const t = Music.ytmOpen(top.it)
                                    t.finished.connect(r => { if (r.radio && r.radio.playlistId) MusicQueue.playRadio(r.radio) })
                                } else search.openItem(top.it)
                            }
                        }
                        ScButton {
                            visible: top.artist
                            iconName: "user-round"
                            text: qsTr("Artist")
                            onClicked: Router.openMusicItem(top.it)
                        }
                    }
                    // A few of its songs.
                    Column {
                        visible: !!top.it && (top.it.songs || []).length > 0
                        x: -8
                        width: parent.width + 16
                        Repeater {
                            model: top.it ? (top.it.songs || []).filter(s => s.kind === "song").slice(0, 3) : []
                            SongRow {
                                required property var modelData
                                width: parent.width
                                song: modelData
                                onPlayed: search.playSong(modelData)
                            }
                        }
                    }
                }
            }
            StateView {
                width: parent.width
                visible: !search.typing && !!search.task && (search.task.loading || !search.task.ok)
                implicitHeight: 200
                task: search.task
                onRetry: search.run(search.query, true)
            }
        }

        delegate: Item {
            id: slot
            required property var modelData
            width: list.width
            height: modelData.type === "heading" ? 48 : 64
            Item {
                visible: slot.modelData.type === "heading"
                x: Theme.gutter
                width: list.inner
                height: parent.height
                Text {
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 6
                    text: slot.modelData.title || ""
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textLg
                    font.weight: Font.DemiBold
                }
                ScButton {
                    visible: !!slot.modelData.filter
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 2
                    compact: true
                    variant: "ghost"
                    iconName: "chevron-right"
                    iconAfter: true
                    text: qsTr("More")
                    onClicked: search.pickFilter(slot.modelData.filter)
                }
            }
            AbstractButton {
                id: suggestion
                visible: slot.modelData.type === "query"
                x: Theme.gutter - 8
                width: list.inner + 16
                height: parent.height
                hoverEnabled: !Theme.touch
                onClicked: { field.text = slot.modelData.text; search.run(slot.modelData.text) }
                background: Rectangle { radius: Theme.radiusMd; color: suggestion.hovered ? Theme.surface2 : "transparent" }
                Icon { x: 22; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 18; color: Theme.textMuted }
                Text {
                    x: 68
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - 56
                    text: slot.modelData.text || ""
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    elide: Text.ElideRight
                }
                IconButton {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "arrow-up-left"
                    tip: qsTr("Edit")
                    onClicked: { field.text = slot.modelData.text + " "; field.forceActiveFocus() }
                }
            }
            Loader {
                active: slot.modelData.type === "song"
                x: Theme.gutter - 8
                width: list.inner + 16
                height: parent.height
                sourceComponent: SongRow {
                    song: slot.modelData.item
                    onPlayed: search.playSong(slot.modelData.item)
                }
            }
            Loader {
                active: slot.modelData.type === "item"
                x: Theme.gutter - 8
                width: list.inner + 16
                height: parent.height
                sourceComponent: YtmItemRow { item: slot.modelData.item }
            }
        }

        footer: Item {
            width: list.width
            height: search.moreTask && search.moreTask.loading ? 64 : none.visible ? 200 : 0
            Spinner { anchors.centerIn: parent; visible: !!search.moreTask && search.moreTask.loading; size: 20 }
            StateView {
                id: none
                anchors.fill: parent
                visible: !search.typing && !!search.task && search.task.ok && search.rows.length === 0 && !(search.result && search.result.top)
                empty: true
                emptyTitle: qsTr("Nothing found")
                emptyIcon: "search"
            }
        }
    }
}
