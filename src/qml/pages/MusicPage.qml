import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

// Music, sources first: a pill for every source (your files, saved songs,
// SoundCloud, installed music extensions) and All of them together; what was
// played last, quick picks and shelves from each, search across them at
// once, and a sheet to order, switch off and add sources.
MusicFeed {
    id: page
    held: list.touched

    readonly property bool holdsBack: ytmSearch.open || search.open || sheet.open || (cloud && hub.item?.holdsBack === true)
    function musicBack() {
        if (ytmSearch.open) { ytmSearch.close(); return true }
        if (search.open) { search.close(); return true }
        if (sheet.open) { sheet.close(); return true }
        return cloud && !!hub.item?.handleBack()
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

    readonly property real side: Theme.gutter
    readonly property real contentWidth: Math.min(width - 2 * side, 1100)
    readonly property bool everything: from === "all" && !ytm

    // ---------------------------------------------------- what was played last
    // Read as the page comes on: a tile does not move from under a finger.
    property var picks: []
    Component.onCompleted: picks = Music.picks()
    onVisibleChanged: if (visible) picks = Music.picks()
    readonly property bool looking: !!localTask && localTask.loading
    readonly property var ours: everything ? artistsIn(saved.concat(mine)) : []
    readonly property var albumsHere: everything && filesOn ? albums : []
    function albumKey(a) { return "album:" + a.title + "|" + a.artist }
    // As it is now; null once it is gone.
    function pickNow(p) {
        if (p.kind === "playlist" && p.source === ":own") return playlists.find(x => x.id === p.id && x.count > 0) || null
        if (p.source !== ":ours" || looking) return p
        return p.kind === "artist" ? ours.some(a => a.name === p.title) && p || null : albumsHere.some(a => albumKey(a) === p.id) && p || null
    }
    readonly property var tiles: {
        if (!everything) return []
        const out = picks.map(pickNow).filter(p => p).slice(0, 12), room = tiling.page
        // Little played yet: the user's own things fill the rows.
        const more = [playlists.filter(p => p.count > 0), ours.filter(a => a.songs.length > 1).slice(0, 6).map(artistPick), saved.slice(0, 8).map(s => Object.assign({}, s, { kind: "song" }))]
        const has = {}
        for (const o of out) has[o.id] = true
        for (let i = 0; out.length < room && more.some(l => i < l.length); i++)
            for (const l of more)
                if (out.length < room && i < l.length && !has[l[i].id]) { has[l[i].id] = true; out.push(l[i]) }
        return out.length > 1 ? out : []
    }
    function artistPick(a) { return { kind: "artist", source: ":ours", id: "artist:" + a.name, title: a.name, cover: a.cover || "" } }
    function albumPick(a) { return { kind: "album", source: ":ours", id: albumKey(a), title: a.title, artist: a.artist, cover: a.cover || "" } }
    function lineOf(p) {
        return p.kind === "song" ? (p.artists || []).join(", ") || p.anime || p.album || ""
            : p.kind === "playlist" && p.source === ":own" ? p.subtitle || ""
            : p.kind === "album" && p.artist ? p.artist
            : ({ album: qsTr("Album"), artist: qsTr("Artist"), playlist: qsTr("Playlist"), radio: qsTr("Radio") })[p.kind] || p.sourceName || ""
    }
    function songsIn(p) {
        return p.kind === "artist" ? ours.find(a => a.name === p.title)?.songs || [] : albumsHere.find(a => albumKey(a) === p.id)?.songs || []
    }
    function openPick(p) {
        if (p.kind === "song") MusicQueue.playSong(p)
        else if (p.source === ":own") Router.openPlaylist(p)
        else if (p.source !== ":ours") Router.openMusicItem(p)
        else {
            const songs = songsIn(p)
            if (songs.length) MusicQueue.playList(songs, 0, p)
            else Router.toast(qsTr("Still looking through your files"), "info")
        }
    }
    function pickMenu(p, from, x, y) {
        tileMenu.openAt(from, x, y, [
            p.kind === "song" ? { text: qsTr("Play next"), icon: "skip-forward", run: () => MusicQueue.playNext(p) } : null,
            p.kind === "song" ? { text: qsTr("Add to queue"), icon: "list", run: () => MusicQueue.addToQueue(p) } : null,
            p.source === ":ours" && songsIn(p).length ? { text: qsTr("Shuffle"), icon: "shuffle", run: () => page.shuffle(songsIn(p), p) } : null,
            picks.some(x => x.id === p.id) ? { text: qsTr("Remove from here"), icon: "x", run: () => { Music.forgetPick(p.id); page.picks = Music.picks() } } : null
        ].filter(e => e))
    }
    ActionMenu { id: tileMenu }
    ActionMenu { id: personMenu }

    // ---------------------------------------------------------------- top
    Column {
        id: head
        width: parent.width
        z: 2
        topPadding: Theme.compact ? 8 : 20
        TabHead {
            title: qsTr("Music")
            RoundButton {
                iconName: "search"
                tip: page.ytm ? qsTr("Search") : qsTr("Search every source")
                Accessible.name: tip
                onClicked: page.ytm ? ytmSearch.show() : search.show()
            }
            // YouTube Music's account: signs in, or whose it is.
            RoundButton {
                id: person
                objectName: "ytmPerson"
                readonly property var who: Music.ytmAccount
                readonly property bool known: !!who.name
                visible: page.ytm && (known || Router.canSignInYtm)
                iconName: known ? "" : "user-round"
                tip: known ? who.name : qsTr("Sign in")
                Accessible.name: tip
                onClicked: known ? personMenu.openAt(person, 0, person.height + 6, [
                    { text: who.handle ? who.name + " · " + who.handle : who.name, enabled: false },
                    { text: qsTr("Sign out"), icon: "log-out", run: () => { Music.ytmSignOut(); Router.toast(qsTr("Signed out"), "success") } }]) : Router.openYtmSignIn()
                ProfileAvatar {
                    visible: person.known
                    anchors.fill: parent
                    anchors.margins: 5
                    url: person.who.picture || ""
                    name: person.who.name || ""
                }
            }
            RoundButton {
                iconName: "sliders-horizontal"
                tip: qsTr("Music sources")
                Accessible.name: tip
                onClicked: sheet.show(false)
            }
        }
        // The pills.
        Flickable {
            id: pills
            visible: !page.ytm
            width: parent.width
            height: visible ? (Theme.compact ? 12 : 14) + 40 + 6 : 0
            contentWidth: pillRow.width + 2 * page.side
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Row {
                id: pillRow
                x: page.side
                y: Theme.compact ? 12 : 14
                spacing: 8
                Repeater {
                    model: [{ key: "all", name: qsTr("All"), color: Theme.text }].concat(page.live)
                    Chip {
                        id: pill
                        required property var modelData
                        readonly property bool bad: page.failing !== null && page.failing.key === modelData.key
                        roomy: true
                        selected: page.from === modelData.key
                        text: modelData.name
                        dot: Theme.alpha(selected ? Theme.accentInk : bad ? Theme.warning : modelData.color, beat)
                        // A source that does not answer: its dot goes on and off.
                        property real beat: 1
                        SequentialAnimation on beat {
                            running: pill.bad && pill.visible && !Motion.reduced
                            loops: Animation.Infinite
                            onRunningChanged: if (!running) pill.beat = 1
                            NumberAnimation { to: 0.35; duration: 700 }
                            NumberAnimation { to: 1; duration: 700 }
                        }
                        onClicked: page.pick(modelData.key)
                    }
                }
                Chip {
                    roomy: true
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
            height: visible ? 44 : 0
            contentWidth: viewRow.width + 2 * page.side
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Row {
                id: viewRow
                x: page.side
                height: parent.height
                spacing: 20
                Repeater {
                    model: page.views
                    AbstractButton {
                        id: viewButton
                        required property string modelData
                        required property int index
                        readonly property bool on: page.view === index
                        height: viewRow.height
                        width: Math.ceil(viewLabel.implicitWidth)
                        hoverEnabled: !Theme.touch
                        focusPolicy: Qt.TabFocus
                        Accessible.role: Accessible.PageTab
                        Accessible.name: modelData
                        Accessible.selected: on
                        onClicked: page.pickView(index)
                        contentItem: Text {
                            id: viewLabel
                            text: viewButton.modelData
                            textFormat: Text.PlainText
                            verticalAlignment: Text.AlignVCenter
                            color: viewButton.on ? Theme.text : viewButton.hovered || viewButton.visualFocus ? Theme.textMuted : Theme.textFaint
                            font.family: Theme.fontSans
                            font.pixelSize: Math.round(15 * Theme.textScale)
                            font.weight: Font.DemiBold
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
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
            topPadding: page.views.length > 0 ? 4 : 12
            spacing: Theme.sectionGap

            // Quick action: shuffle every currently visible song.
            Item {
                readonly property var pool: page.listed.length > 0 ? page.listed : (page.everything ? page.saved.concat(page.mine) : page.quick)
                visible: pool.length > 1
                x: page.side
                width: page.contentWidth
                height: shuffleAllBtn.implicitHeight
                ScButton {
                    id: shuffleAllBtn
                    compact: true
                    iconName: "shuffle"
                    text: qsTr("Shuffle all (%1)").arg(parent.pool.length)
                    Accessible.name: qsTr("Shuffle all %1 visible songs").arg(parent.pool.length)
                    onClicked: page.shuffle(parent.pool)
                }
            }

            // A source that did not answer.
            Rectangle {
                visible: page.failing !== null
                x: page.side
                width: page.contentWidth
                height: 56
                radius: Theme.radiusLg
                color: Theme.alpha(Theme.warning, 0.12)
                Icon {
                    id: failIcon
                    x: 16
                    anchors.verticalCenter: parent.verticalCenter
                    name: page.retrying ? "refresh-cw" : "circle-alert"
                    size: 18
                    color: Theme.warning
                    RotationAnimator on rotation { running: page.retrying; from: 0; to: 360; duration: 900; loops: Animation.Infinite; onRunningChanged: if (!running) failIcon.rotation = 0 }
                }
                Text {
                    x: 46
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

            // What was played last.
            PickTiles {
                id: lately
                width: body.width
                square: true
                items: page.tiles
                lineFor: page.lineOf
                menuFor: page.pickMenu
                onOpened: (item) => page.openPick(item)
                Binding { target: tiling; property: "page"; value: lately.page }
            }

            // Quick picks: four to a column, sliding sideways.
            Column {
                visible: page.everything && page.quick.length > 0
                width: body.width
                spacing: 2
                ShelfHead {
                    title: page.quickTitle
                    quiet: qsTr("Play all")
                    refreshable: page.quick.length > 1
                    refreshTip: qsTr("Shuffle")
                    refreshIcon: "shuffle"
                    onQuietAction: MusicQueue.playList(page.quick, 0)
                    onRefresh: page.shuffle(page.quick)
                }
                SongColumns { songs: page.everything ? page.quick : [] }
            }

            // What goes with the songs played.
            MusicShelves {
                visible: model.length > 0
                width: parent.width
                model: page.ownShelves
            }

            // An app's home.
            MusicShelves {
                visible: !!page.app
                width: parent.width
                model: page.app ? page.app.shelves : []
                opacity: page.appLoading ? 0.45 : 1
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            }

            // The user's playlists, albums and artists, by turns.
            Column {
                id: kept
                readonly property var kinds: !page.everything ? [] : [
                    { key: "playlists", word: qsTr("Playlists"), items: page.playlists.map(p => ({ title: p.title, line: p.subtitle, covers: p.covers || [], of: p })) },
                    { key: "albums", word: qsTr("Albums"), items: page.albumsHere.map(a => ({ title: a.title, line: a.artist, cover: a.cover, of: page.albumPick(a), songs: a.songs })) },
                    { key: "artists", word: qsTr("Artists"), items: page.ours.slice(0, 40).map(a => ({ title: a.name, cover: a.cover, round: true, of: page.artistPick(a), songs: a.songs })) }
                ].filter(k => k.items.length > 0)
                property string wanted
                readonly property var at: kinds.find(k => k.key === wanted) || kinds[0] || null
                visible: !!at
                width: body.width
                spacing: 4
                ShelfHead {
                    title: kept.at ? kept.at.word : ""
                    run: ({ keys: kept.kinds.map(k => k.key), words: kept.kinds.map(k => k.word) })
                    runKey: kept.at ? kept.at.key : ""
                    more: qsTr("All")
                    onPicked: (key) => {
                        const from = kept.kinds.findIndex(k => k === kept.at), to = kept.kinds.findIndex(k => k.key === key)
                        kept.wanted = key
                        row.contentX = -row.leftMargin
                        if (Motion.reduced) return
                        shift.x = to > from ? 14 : -14
                        row.opacity = 0
                        coming.restart()
                    }
                    onAction: {
                        const key = kept.at.key
                        page.pick(key === "albums" || (key === "artists" && page.mine.length > page.saved.length) ? "files" : "saved")
                        page.pickView(key === "artists" ? 2 : 1)
                    }
                }
                MusicCards {
                    id: row
                    items: kept.at ? kept.at.items : []
                    transform: Translate { id: shift }
                    onOpened: (item) => item.songs ? MusicQueue.playList(item.songs, 0, item.of) : Router.openPlaylist(item.of)
                    ParallelAnimation {
                        id: coming
                        NumberAnimation { target: shift; property: "x"; to: 0; duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
                        NumberAnimation { target: row; property: "opacity"; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
                    }
                }
            }

            // Popular on each extension (All).
            Repeater {
                model: page.everything ? page.extensionsOn.filter(s => page.songsOf(s.key).length > 0) : []
                Column {
                    id: popular
                    required property var modelData
                    readonly property var songs: page.songsOf(modelData.key)
                    width: body.width
                    spacing: 2
                    ShelfHead {
                        title: qsTr("Popular on %1").arg(popular.modelData.name)
                        more: qsTr("All")
                        onAction: page.pick(popular.modelData.key)
                    }
                    SongColumns { songs: popular.songs.slice(0, 40) }
                }
            }

            // A source's songs: the heading over the list below.
            ShelfHead {
                visible: page.from !== "all" && page.viewName === "songs" && page.listed.length > 0
                width: Math.min(body.width, page.contentWidth + 2 * page.side)
                title: page.quickTitle
                quiet: qsTr("Play all")
                refreshable: page.listed.length > 1
                refreshTip: qsTr("Shuffle")
                refreshIcon: "shuffle"
                onQuietAction: MusicQueue.playList(page.listed, 0)
                onRefresh: page.shuffle(page.listed)
            }

            // Albums, as a grid.
            Flow {
                visible: page.viewName === "albums"
                x: page.side
                width: page.width - 2 * page.side
                spacing: 14
                readonly property int across: Math.max(2, Math.floor((width + spacing) / 170))
                readonly property real cell: Math.floor((width - spacing * (across - 1)) / across)
                Repeater {
                    model: page.viewName === "albums" ? page.albums : []
                    AbstractButton {
                        id: album
                        required property var modelData
                        width: parent.cell
                        height: width + 48
                        hoverEnabled: !Theme.touch
                        focusPolicy: Qt.TabFocus
                        Accessible.name: modelData.title
                        onClicked: MusicQueue.playList(modelData.songs, 0, page.albumPick(modelData))
                        Cover {
                            width: parent.width
                            height: width
                            radius: Theme.radiusLg
                            source: album.modelData.cover
                            title: album.modelData.title
                            scale: album.pressed ? 0.97 : 1
                            Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                        }
                        Column {
                            y: album.width + 9
                            width: parent.width
                            spacing: 2
                            Text { width: parent.width; text: album.modelData.title; textFormat: Text.PlainText; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: Theme.textMd; font.weight: Font.DemiBold; elide: Text.ElideRight }
                            Text { width: parent.width; text: album.modelData.artist; textFormat: Text.PlainText; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: Theme.textSm; elide: Text.ElideRight }
                        }
                    }
                }
            }
            PlaylistGrid {
                here: page.viewName === "playlists"
                visible: here
                x: page.side
                width: page.width - 2 * page.side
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
                        focusPolicy: Qt.TabFocus
                        Accessible.name: modelData.name
                        onClicked: MusicQueue.playList(modelData.songs, 0, page.artistPick(modelData))
                        background: Rectangle { radius: Theme.radiusMd; color: artist.hovered || artist.pressed || artist.visualFocus ? Theme.surface2 : "transparent" }
                        Cover { x: 8; anchors.verticalCenter: parent.verticalCenter; width: 48; height: 48; radius: 24; source: artist.modelData.cover; title: artist.modelData.name }
                        Column {
                            x: 69
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - 50
                            spacing: 2
                            Text { width: parent.width; text: artist.modelData.name; textFormat: Text.PlainText; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: Theme.textMd; font.weight: Font.DemiBold; elide: Text.ElideRight }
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
                        roomy: true
                        iconName: "folder-open"
                        text: page.folderName(modelData)
                        onClicked: folderMenu.openAt(folderChip, folderChip.width / 2, folderChip.height, [
                            { text: qsTr("Stop listing this folder"), icon: "x",
                              run: () => App.setSetting("musicFolders", page.folders.filter(f => f !== modelData)) }
                        ])
                    }
                }
                Chip { roomy: true; iconName: "plus"; text: qsTr("Add a folder"); onClicked: page.addFolder() }
                Chip {
                    visible: page.folders.length > 0
                    roomy: true
                    iconName: "refresh-cw"
                    text: qsTr("Look again")
                    enabled: !page.looking
                    onClicked: page.loadFiles()
                }
            }

            // Nothing to show yet.
            StateView {
                width: parent.width
                within: list
                end: parent.spacing + 1
                readonly property bool noFiles: page.from === "files" && page.folders.length === 0
                readonly property bool noSaved: page.from === "saved" && page.saved.length === 0 && page.viewName !== "playlists"
                readonly property bool nothing: page.from === "all" && page.quick.length === 0 && !page.extensionsOn.some(s => page.popular[s.key] && page.popular[s.key].loading)
                    && !page.looking && !kept.visible
                readonly property bool extLoading: !page.app && !!page.current && page.current.kind === "extension"
                    && ((!!page.popular[page.from] && page.popular[page.from].loading) || page.appLoading)
                readonly property bool extEmpty: !page.app && !!page.current && page.current.kind === "extension" && !extLoading && page.songsOf(page.from).length === 0 && !page.failing
                visible: noFiles || noSaved || nothing || extLoading || extEmpty || (page.from === "files" && page.looking)
                loading: extLoading || (page.from === "files" && page.looking)
                empty: !loading
                emptyTitle: noFiles ? qsTr("Add a folder with your music") : noSaved ? qsTr("Nothing saved yet")
                    : extEmpty ? qsTr("Nothing popular here") : qsTr("No music yet")
                emptyText: noFiles ? qsTr("MP3, FLAC, Ogg, Opus and M4A, with covers and .lrc lyrics.") : ""
                actionText: noFiles || (nothing && page.extensionsOn.length === 0) ? qsTr("Add a folder") : ""
                actionIcon: "folder-open"
                onActed: page.addFolder()
            }
            Item { width: 1; height: 1 }
        }
        delegate: Item {
            id: slot
            required property var modelData
            required property int index
            width: list.width
            height: 62
            SongRow {
                x: page.side - 8
                width: page.contentWidth + 16
                height: parent.height
                song: slot.modelData
                sourceColor: page.from === "saved" ? page.tag(slot.modelData).color : "transparent"
                sourceName: page.from === "saved" ? page.tag(slot.modelData).name : ""
                onPlayed: MusicQueue.playList(page.listed, slot.index)
            }
        }
        ScrollBar.vertical: ScScrollBar {}
    }
    // (How many tiles fill the rows, for the list above that is made first.)
    QtObject { id: tiling; property int page: 4 }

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
