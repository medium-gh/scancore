import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

// Music, sources first: a pill for every source (your files, saved songs,
// SoundCloud, installed music extensions) and All of them together, quick
// picks and shelves from each, search across them at once, and a sheet to
// order, switch off and add sources.
Item {
    id: page

    // ---------------------------------------------------------------- sources
    readonly property var providers: { App.dependOn(Extensions.revision); return Music.sources() }
    function colorFor(key) { return MusicQueue.sourceColor(key) }
    // Every source: {key, name, icon, color, kind, caps}.
    readonly property var allSources: {
        const out = [
            { key: "files", name: qsTr("Your files"), icon: "folder-open", kind: "files", caps: [qsTr("Search"), qsTr("Lyrics")] },
            { key: "saved", name: qsTr("Saved"), icon: "heart", kind: "saved", caps: [qsTr("Search")] }
        ]
        for (const p of providers)
            out.push(p.key === ":soundcloud"
                ? { key: p.key, name: "SoundCloud", icon: "cloud", kind: "cloud", caps: [qsTr("Feeds")] }
                : { key: p.key, name: p.name, icon: "puzzle", kind: "extension", site: p.site || "", caps: [qsTr("Search"), qsTr("Popular")] })
        return out.map(s => Object.assign(s, { color: colorFor(s.key) }))
    }
    readonly property var order: Array.from(App.settings.musicSourceOrder || [])
    readonly property var off: Array.from(App.settings.musicSourcesOff || [])
    readonly property var ordered: {
        const rank = (k) => { const i = order.indexOf(k); return i < 0 ? 1000 + allSources.findIndex(s => s.key === k) : i }
        return allSources.slice().sort((a, b) => rank(a.key) - rank(b.key))
    }
    readonly property var live: ordered.filter(s => off.indexOf(s.key) < 0)
    function sourceOf(key) { return allSources.find(s => s.key === key) || null }
    function setOrder(keys) { App.setSetting("musicSourceOrder", keys) }
    function setOn(key, on) {
        const rest = off.filter(k => k !== key)
        App.setSetting("musicSourcesOff", on ? rest : rest.concat([key]))
    }

    // The pill chosen: "all" or a source's key. (Older choices: "extensions"
    // is All now.)
    readonly property string from: {
        const f = App.settings.musicFrom || "all"
        return live.some(s => s.key === f) ? f : "all"
    }
    readonly property var current: sourceOf(from)
    readonly property bool cloud: !ytm && from === ":soundcloud"
    // YouTube Music in place of the sources (Settings: musicMode).
    readonly property bool ytm: App.settings.musicMode === "ytm"
    onYtmChanged: { view = 0; if (!ytm) askAll() }
    function musicBack() {
        if (ytmSearch.open) { ytmSearch.close(); return true }
        if (search.open) { search.close(); return true }
        if (sheet.open) { sheet.close(); return true }
        return cloud && !!hub.item?.handleBack()
    }
    function pick(key) { App.setSetting("musicFrom", key); view = 0 }

    // Music app mode: a source with a home of its own (moods as tabs,
    // shelves of songs, albums, artists and playlists) shows that instead
    // of a list of popular songs. Its last home stays while another tab
    // loads. Settings: musicAppOff (sources shown as plain lists).
    property var appTasks: ({})
    property var appLast: ({})
    readonly property var appOff: Array.from(App.settings.musicAppOff || [])
    readonly property bool appOn: !ytm && !!current && current.kind === "extension" && appOff.indexOf(from) < 0
    readonly property var app: appOn ? appLast[from] || null : null
    readonly property var appTask: appTasks[from] || null
    readonly property bool appLoading: appOn && !!appTask && appTask.loading
    function loadApp(tab) {
        const key = from
        const task = Music.appHome(key, tab || "")
        task.finished.connect(r => {
            if (r.unsupported) return
            MusicQueue.markApp(key)
            const last = Object.assign({}, page.appLast)
            last[key] = r
            page.appLast = last
        })
        const tasks = Object.assign({}, appTasks)
        tasks[key] = task
        appTasks = tasks
    }
    function hasApp(key) { return !!appLast[key] }
    function setAppOn(key, on) {
        const rest = appOff.filter(k => k !== key)
        App.setSetting("musicAppOff", on ? rest : rest.concat([key]))
    }
    onFromChanged: if (appOn && !appTasks[from]) loadApp("")
    onAppOnChanged: if (appOn && !appTasks[from]) loadApp("")

    // A source's own views (the strip under the pills): an app's tabs.
    property int view: 0
    readonly property var views: ytm ? [qsTr("Home"), qsTr("Explore"), qsTr("Library")]
        : app && app.tabs.length > 1 ? app.tabs.map(t => t.title)
        : from === "files" ? [qsTr("Songs"), qsTr("Albums"), qsTr("Artists"), qsTr("Folders")]
        : from === "saved" ? [qsTr("Songs"), qsTr("Artists")] : []
    readonly property string viewName: ytm ? "ytm" : app ? "app"
        : from === "files" ? ["songs", "albums", "artists", "folders"][view] || "songs"
        : from === "saved" ? ["songs", "artists"][view] || "songs" : "songs"
    function pickView(i) {
        view = i
        if (app && app.tabs[i]) loadApp(app.tabs[i].id)
    }

    // ---------------------------------------------------------------- songs
    readonly property var folders: Array.from(App.settings.musicFolders || [])
    readonly property bool filesOn: live.some(s => s.key === "files")
    property var localTask: null
    readonly property var mine: localTask && localTask.ok ? Array.from(localTask.result) : []
    function loadFiles() { localTask = filesOn && folders.length ? Music.localSongs() : null }
    readonly property var saved: { App.dependOn(Music.libraryRevision); return Music.library() }

    // Each extension that is on: its popular songs.
    property var popular: ({})
    readonly property var extensionsOn: live.filter(s => s.kind === "extension")
    function ask(key) {
        const p = Object.assign({}, popular)
        p[key] = Music.popularSource(key)
        popular = p
    }
    function askAll() {
        if (ytm) return
        const p = {}
        for (const s of extensionsOn) p[s.key] = popular[s.key] && !popular[s.key].loading && popular[s.key].ok ? popular[s.key] : Music.popularSource(s.key)
        popular = p
    }
    function songsOf(key) { const t = popular[key]; return t && t.ok ? Array.from(t.result) : [] }
    // The first source in view that did not answer.
    readonly property var failing: {
        for (const s of extensionsOn) {
            if (from !== "all" && from !== s.key) continue
            const t = popular[s.key]
            if (t && !t.loading && !t.ok) return s
        }
        return null
    }
    readonly property bool retrying: !!failing && !!popular[failing.key] && popular[failing.key].loading

    Component.onCompleted: { loadFiles(); askAll(); if (appOn) loadApp("") }
    onFoldersChanged: loadFiles()
    onFilesOnChanged: loadFiles()
    onExtensionsOnChanged: askAll()

    function tag(song) {
        const key = MusicQueue.sourceKey(song)
        return { name: MusicQueue.sourceName(song), color: colorFor(key) }
    }
    // Quick picks: the source's songs, or a mix of every source's.
    readonly property var quick: {
        if (from === "files") return mine
        if (from === "saved") return saved
        if (current && current.kind === "extension") return songsOf(from)
        const lists = []
        if (live.some(s => s.key === "saved")) lists.push(saved.slice(0, 12))
        if (filesOn) lists.push(mine.slice(0, 12))
        for (const s of extensionsOn) lists.push(songsOf(s.key).slice(0, 8))
        const out = [], seen = {}
        for (let i = 0; out.length < 24 && lists.some(l => i < l.length); i++)
            for (const l of lists)
                if (i < l.length && !seen[l[i].id]) { seen[l[i].id] = true; out.push(l[i]) }
        return out
    }
    readonly property string quickTitle: from === "all" ? qsTr("Quick picks") : from === "files" ? qsTr("Your songs")
        : from === "saved" ? qsTr("Saved songs") : current ? qsTr("Popular on %1").arg(current.name) : ""
    readonly property var albums: {
        const out = [], by = {}
        for (const s of mine) {
            const k = s.album || ""
            if (!by[k]) { by[k] = { title: k || qsTr("Other songs"), cover: s.cover || "", artist: (s.artists || []).join(", "), songs: [] }; out.push(by[k]) }
            by[k].songs.push(s)
        }
        return out
    }
    function artistsIn(list) {
        const out = [], by = {}
        for (const s of list) for (const a of (s.artists || [])) {
            if (!by[a]) { by[a] = { name: a, cover: s.cover || "", songs: [] }; out.push(by[a]) }
            by[a].songs.push(s)
        }
        return out.sort((a, b) => b.songs.length - a.songs.length)
    }
    // The long list under the header, when a source's songs are the view.
    readonly property var listed: viewName !== "songs" ? [] : from === "files" ? mine : from === "saved" ? saved
        : current && current.kind === "extension" ? songsOf(from) : []
    function shuffle(list) {
        if (!list.length) return
        MusicQueue.shuffle = true
        MusicQueue.playList(list, Math.floor(Math.random() * list.length))
        Router.toast(qsTr("Shuffling %1 songs").arg(list.length))
    }
    // "content://…/tree/primary%3AMusic" is "Music".
    function folderName(path) {
        return decodeURIComponent(path).replace(/[\/\\:]+$/, "").replace(/^.*[\/\\:]/, "") || path
    }

    FolderDialog {
        id: folderDialog
        onAccepted: {
            const path = App.localPath(selectedFolder)
            if (page.folders.indexOf(path) < 0) App.setSetting("musicFolders", page.folders.concat([path]))
            if (!page.filesOn) page.setOn("files", true)
        }
    }
    function addFolder() { folderDialog.open() }
    ActionMenu { id: folderMenu }

    // ---------------------------------------------------------------- top
    readonly property real side: Theme.gutter
    readonly property real contentWidth: Math.min(width - 2 * side, 1100)

    Column {
        id: head
        width: parent.width
        z: 2
        Item {
            width: parent.width
            height: Theme.compact ? 64 : 84
            Text {
                x: page.side
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 4
                text: qsTr("Music")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.text3xl
                font.weight: Font.Bold
                font.letterSpacing: -0.6
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: page.side
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 4
                spacing: 8
                IconButton {
                    diameter: 42
                    filled: true
                    iconName: "search"
                    tip: page.ytm ? qsTr("Search") : qsTr("Search every source")
                    Accessible.name: tip
                    onClicked: page.ytm ? ytmSearch.show() : search.show()
                }
                IconButton {
                    diameter: 42
                    filled: true
                    iconName: "sliders-horizontal"
                    tip: qsTr("Music sources")
                    Accessible.name: tip
                    onClicked: sheet.show(false)
                }
            }
        }
        // The pills.
        Flickable {
            id: pills
            visible: !page.ytm
            width: parent.width
            height: visible ? 52 : 0
            contentWidth: pillRow.width + 2 * page.side
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Row {
                id: pillRow
                x: page.side
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Repeater {
                    model: [{ key: "all", name: qsTr("All"), color: Theme.text }].concat(page.live)
                    AbstractButton {
                        id: pill
                        required property var modelData
                        readonly property bool on: page.from === modelData.key
                        readonly property bool bad: page.failing !== null && page.failing.key === modelData.key
                        height: 40
                        width: pillText.implicitWidth + 44
                        Accessible.name: modelData.name
                        onClicked: page.pick(modelData.key)
                        background: Rectangle {
                            radius: 20
                            color: pill.on ? Theme.accent : Theme.glass ? "transparent" : Theme.surface
                            border.width: pill.on || Theme.glass ? 0 : 1
                            border.color: Theme.border
                            Behavior on color { ColorAnimation { duration: Motion.normal } }
                            GlassControl { visible: Theme.glass && !pill.on; radius: parent.radius; pressed: pill.pressed; hovered: pill.hovered }
                        }
                        contentItem: Item {
                            Rectangle {
                                x: 14
                                anchors.verticalCenter: parent.verticalCenter
                                width: 8; height: 8; radius: 4
                                color: pill.on ? Theme.accentInk : pill.bad ? Theme.warning : pill.modelData.color
                                SequentialAnimation on opacity {
                                    running: pill.bad && !Motion.reduced
                                    loops: Animation.Infinite
                                    NumberAnimation { to: 0.35; duration: 700 }
                                    NumberAnimation { to: 1; duration: 700 }
                                }
                            }
                            Text {
                                id: pillText
                                x: 30
                                anchors.verticalCenter: parent.verticalCenter
                                text: pill.modelData.name
                                color: pill.on ? Theme.accentInk : Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textMd
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                }
                Chip {
                    anchors.verticalCenter: parent.verticalCenter
                    height: 40
                    iconName: "plus"
                    text: qsTr("Add source")
                    onClicked: sheet.show(true)
                }
            }
        }
        // A source's own views.
        Flickable {
            visible: page.views.length > 0
            width: parent.width
            height: visible ? 46 : 0
            contentWidth: viewRow.width + 2 * page.side
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Row {
                id: viewRow
                x: page.side
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Repeater {
                    model: page.views
                    AbstractButton {
                        id: viewButton
                        required property string modelData
                        required property int index
                        readonly property bool on: page.view === index
                        height: 34
                        width: viewLabel.implicitWidth + 28
                        onClicked: page.pickView(index)
                        background: Rectangle {
                            radius: 17
                            color: viewButton.on ? Theme.surface3 : "transparent"
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                        }
                        contentItem: Text {
                            id: viewLabel
                            text: viewButton.modelData
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            color: viewButton.on ? Theme.text : Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
    }

    // SoundCloud keeps its own pages.
    Loader {
        id: hub
        anchors.fill: parent
        anchors.topMargin: head.height
        active: page.cloud
        source: "SoundCloudHub.qml"
    }
    Loader {
        id: ytmHub
        anchors.fill: parent
        anchors.topMargin: head.height
        active: page.ytm
        source: "YtmHub.qml"
        onLoaded: item.tab = Qt.binding(() => ["home", "explore", "library"][page.view] || "home")
    }

    // ---------------------------------------------------------------- body
    ListView {
        id: list
        visible: !page.cloud && !page.ytm
        anchors.fill: parent
        anchors.topMargin: head.height
        model: page.listed
        clip: true
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        bottomMargin: Math.max(96, GlassScene.clearance + 40)
        Component.onCompleted: GlassScene.track(list)
        WheelScroll {}
        property bool touched: false
        onMovementStarted: touched = true
        onModelChanged: if (!touched) Qt.callLater(() => { if (!list.touched) list.positionViewAtBeginning() })

        header: Column {
            id: body
            width: list.width
            onHeightChanged: if (!list.touched) Qt.callLater(() => { if (!list.touched) list.positionViewAtBeginning() })
            topPadding: 8
            spacing: 14

            // A source that did not answer.
            Rectangle {
                visible: page.failing !== null
                x: page.side
                width: page.contentWidth
                height: 56
                radius: 18
                color: Theme.alpha(Theme.warning, 0.12)
                border.width: 1
                border.color: Theme.alpha(Theme.warning, 0.35)
                Icon {
                    id: failIcon
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    name: page.retrying ? "refresh-cw" : "circle-alert"
                    size: 18
                    color: Theme.warning
                    RotationAnimator on rotation { running: page.retrying; from: 0; to: 360; duration: 900; loops: Animation.Infinite; onRunningChanged: if (!running) failIcon.rotation = 0 }
                }
                Text {
                    x: 42
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - retry.width - 24
                    text: !page.failing ? "" : page.retrying ? qsTr("Asking %1 again…").arg(page.failing.name) : qsTr("%1 didn't answer").arg(page.failing.name)
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                ScButton {
                    id: retry
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Retry")
                    enabled: !page.retrying
                    onClicked: page.ask(page.failing.key)
                }
            }

            // An app's home.
            MusicShelves {
                visible: !!page.app
                width: parent.width
                model: page.app ? page.app.shelves : []
                opacity: page.appLoading ? 0.45 : 1
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            }

            // Quick picks: four to a column, sliding sideways.
            Item {
                visible: page.viewName === "songs" && page.quick.length > 0 && page.from === "all"
                x: page.side
                width: page.contentWidth
                height: 44
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: page.quickTitle
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textXl
                    font.weight: Font.DemiBold
                }
                ScButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    compact: true
                    iconName: "arrow-right-left"
                    text: qsTr("Shuffle")
                    onClicked: page.shuffle(page.quick)
                }
            }
            Flickable {
                id: picks
                visible: page.viewName === "songs" && page.quick.length > 0 && page.from === "all"
                width: parent.width
                height: visible ? 4 * 64 : 0
                readonly property int columns: Theme.compact ? 1 : Math.max(1, Math.floor((page.contentWidth + 12) / 372))
                readonly property real columnWidth: Theme.compact ? page.width - 2 * page.side - 36 : (page.contentWidth + 16 - 12 * (columns - 1)) / columns
                contentWidth: pickRow.width + 2 * page.side
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                Row {
                    id: pickRow
                    x: page.side - 8
                    spacing: 12
                    Repeater {
                        model: Math.ceil(page.quick.length / 4)
                        Column {
                            required property int index
                            readonly property int column: index
                            width: picks.columnWidth
                            Repeater {
                                model: page.quick.slice(column * 4, column * 4 + 4)
                                SongRow {
                                    required property var modelData
                                    required property int index
                                    width: picks.columnWidth
                                    song: modelData
                                    sourceColor: page.tag(modelData).color
                                    sourceName: page.tag(modelData).name
                                    onPlayed: MusicQueue.playList(page.quick, parent.column * 4 + index)
                                }
                            }
                        }
                    }
                }
            }

            // Popular on each extension (All).
            Repeater {
                model: page.from === "all" ? page.extensionsOn.filter(s => page.songsOf(s.key).length > 0) : []
                Shelf {
                    id: shelf
                    required property var modelData
                    width: body.width
                    title: qsTr("Popular")
                    subtitle: qsTr("From %1").arg(modelData.name)
                    coverRatio: 1
                    readonly property var songs: page.songsOf(modelData.key)
                    items: songs.map(s => ({ id: s.id, title: s.title, cover: s.cover || "" }))
                    subtitleFor: (item) => (songs.find(s => s.id === item.id)?.artists || []).join(", ")
                    onOpened: (item) => MusicQueue.playList(songs, songs.findIndex(s => s.id === item.id))
                }
            }
            // Albums from your files.
            Shelf {
                visible: (page.from === "all" && page.filesOn) && page.albums.length > 0
                width: body.width
                title: qsTr("Albums on this device")
                coverRatio: 1
                items: visible ? page.albums.map((a, i) => ({ id: "album:" + i, title: a.title, cover: a.cover })) : []
                subtitleFor: (item) => { const a = page.albums[Number(item.id.slice(6))]; return a ? a.artist + " · " + (a.songs.length === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(a.songs.length)) : "" }
                onOpened: (item) => MusicQueue.playList(page.albums[Number(item.id.slice(6))].songs, 0)
            }

            // A source's songs: the heading over the list below.
            Item {
                visible: page.from !== "all" && page.viewName === "songs" && page.listed.length > 0
                x: page.side
                width: page.contentWidth
                height: 44
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: page.quickTitle
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textXl
                    font.weight: Font.DemiBold
                }
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    ScButton {
                        compact: true
                        variant: "ghost"
                        iconName: "play"
                        text: qsTr("Play all")
                        onClicked: MusicQueue.playList(page.listed, 0)
                    }
                    ScButton {
                        compact: true
                        iconName: "arrow-right-left"
                        text: qsTr("Shuffle")
                        onClicked: page.shuffle(page.listed)
                    }
                }
            }

            // Albums, as a grid.
            Flow {
                visible: page.viewName === "albums"
                x: page.side
                width: page.contentWidth
                spacing: 14
                readonly property real cell: Math.floor((width - spacing * (Math.max(2, Math.floor(width / 170)) - 1)) / Math.max(2, Math.floor(width / 170)))
                Repeater {
                    model: page.viewName === "albums" ? page.albums : []
                    AbstractButton {
                        id: album
                        required property var modelData
                        width: parent.cell
                        height: width + 48
                        onClicked: MusicQueue.playList(modelData.songs, 0)
                        Cover { width: parent.width; height: width; radius: 14; source: album.modelData.cover; title: album.modelData.title }
                        Column {
                            y: album.width + 8
                            width: parent.width
                            Text { width: parent.width; text: album.modelData.title; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: Theme.textMd; font.weight: Font.DemiBold; elide: Text.ElideRight }
                            Text { width: parent.width; text: album.modelData.artist; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: Theme.textSm; elide: Text.ElideRight }
                        }
                    }
                }
            }
            // Artists, each playing their songs.
            Column {
                visible: page.viewName === "artists"
                x: page.side - 8
                width: page.contentWidth + 16
                Repeater {
                    model: page.viewName === "artists" ? page.artistsIn(page.from === "files" ? page.mine : page.saved) : []
                    AbstractButton {
                        id: artist
                        required property var modelData
                        width: parent.width
                        height: 64
                        hoverEnabled: !Theme.touch
                        onClicked: MusicQueue.playList(modelData.songs, 0)
                        background: Rectangle { radius: Theme.radiusMd; color: artist.hovered ? Theme.surface2 : "transparent" }
                        Cover { x: 8; anchors.verticalCenter: parent.verticalCenter; width: 48; height: 48; radius: 24; source: artist.modelData.cover; title: artist.modelData.name }
                        Column {
                            x: 70
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - 50
                            Text { width: parent.width; text: artist.modelData.name; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: Theme.textMd; font.weight: Font.DemiBold; elide: Text.ElideRight }
                            Text { text: artist.modelData.songs.length === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(artist.modelData.songs.length); color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
                        }
                        Icon { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; name: "play"; size: 16; color: Theme.textMuted }
                    }
                }
            }
            // Folders.
            Flow {
                visible: page.viewName === "folders"
                x: page.side
                width: page.contentWidth
                spacing: 8
                Repeater {
                    model: page.viewName === "folders" ? page.folders : []
                    Chip {
                        id: folderChip
                        required property string modelData
                        height: 40
                        iconName: "folder-open"
                        text: page.folderName(modelData)
                        onClicked: folderMenu.openAt(folderChip, folderChip.width / 2, folderChip.height, [
                            { text: qsTr("Stop listing this folder"), icon: "x",
                              run: () => App.setSetting("musicFolders", page.folders.filter(f => f !== modelData)) }
                        ])
                    }
                }
                Chip { height: 40; iconName: "plus"; text: qsTr("Add a folder"); onClicked: page.addFolder() }
                Chip {
                    visible: page.folders.length > 0
                    height: 40
                    iconName: "refresh-cw"
                    text: qsTr("Look again")
                    enabled: !(page.localTask && page.localTask.loading)
                    onClicked: page.loadFiles()
                }
            }

            // Nothing to show yet.
            StateView {
                width: parent.width
                implicitHeight: 180
                readonly property bool noFiles: page.from === "files" && page.folders.length === 0
                readonly property bool noSaved: page.from === "saved" && page.saved.length === 0
                readonly property bool nothing: page.from === "all" && page.quick.length === 0 && !page.extensionsOn.some(s => page.popular[s.key] && page.popular[s.key].loading)
                    && !(page.localTask && page.localTask.loading)
                readonly property bool extLoading: !page.app && !!page.current && page.current.kind === "extension"
                    && ((!!page.popular[page.from] && page.popular[page.from].loading) || page.appLoading)
                readonly property bool extEmpty: !page.app && !!page.current && page.current.kind === "extension" && !extLoading && page.songsOf(page.from).length === 0 && !page.failing
                visible: noFiles || noSaved || nothing || extLoading || extEmpty || (page.from === "files" && !!page.localTask && page.localTask.loading)
                loading: extLoading || (page.from === "files" && !!page.localTask && page.localTask.loading)
                empty: !loading
                emptyTitle: noFiles ? qsTr("Add a folder with your music") : noSaved ? qsTr("Nothing saved yet")
                    : extEmpty ? qsTr("Nothing popular here") : qsTr("No music yet")
                emptyText: noFiles ? qsTr("MP3, FLAC, Ogg, Opus and M4A, with covers and .lrc lyrics.") : ""
                emptyIcon: noFiles ? "folder-open" : noSaved ? "heart" : "music"
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                visible: (page.from === "files" && page.folders.length === 0) || (page.from === "all" && page.quick.length === 0 && page.extensionsOn.length === 0)
                ScButton { iconName: "folder-open"; text: qsTr("Add a folder"); onClicked: page.addFolder() }
                ScButton { visible: page.from === "all"; iconName: "plus"; text: qsTr("Add source"); onClicked: sheet.show(true) }
            }
            Item { width: 1; height: 1 }
        }
        delegate: Item {
            id: slot
            required property var modelData
            required property int index
            width: list.width
            height: 64
            SongRow {
                x: page.side - 8
                width: page.contentWidth + 16
                song: slot.modelData
                sourceColor: page.from === "saved" ? page.tag(slot.modelData).color : "transparent"
                sourceName: page.from === "saved" ? page.tag(slot.modelData).name : ""
                onPlayed: MusicQueue.playList(page.listed, slot.index)
            }
        }
        ScrollBar.vertical: ScScrollBar {}
    }

    MusicSearch {
        id: search
        anchors.fill: parent
        music: page
    }
    YtmSearch {
        id: ytmSearch
        anchors.fill: parent
    }
    MusicSourcesSheet {
        id: sheet
        anchors.fill: parent
        music: page
    }
}
