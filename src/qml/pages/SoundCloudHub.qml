import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Browsing and listening are native. Only explicit OAuth consent opens a browser.
Item {
    id: hub
    property string tab: "discover"
    property string query: ""
    property string returnTab: "discover"
    property var task: null
    property var login: null
    property bool pairing: false
    property string user: Music.soundCloudUser()
    readonly property bool guest: Music.sources().some(p => p.key === ":soundcloud" && p.guest)
    readonly property bool access: !!user || guest
    property int playlist: 0
    property bool editing: false
    property bool filters: false
    property bool manageLists: false
    property string lengthFilter: "all"
    readonly property string sortBy: App.settings.cloudSort || "rank"
    readonly property bool compact: !!App.settings.cloudCompact
    readonly property var pins: Array.from(App.settings.cloudPins || [])
    readonly property var genres: ["Hip hop", "Electronic", "Indie", "Jazz", "R&B", "Rock", "Drum & bass", "Ambient", "Afrobeats", "House", "J-pop", "Classical"]
    readonly property var moods: ["Deep focus", "Late night", "Workout", "Chill beats", "Acoustic", "Road trip", "Piano", "Lo-fi"]
    readonly property var palette: App.settings.cloudColors === "cool" ? ["#243d80","#135c68","#473683","#25516e"]
        : App.settings.cloudColors === "warm" ? ["#963c32","#852d57","#773c64","#8b451e"]
        : ["#7b329f","#da1644","#007d53","#204883","#ea6800","#8c1748","#31549c","#b42461","#b93915","#527f23","#7942a4","#146d80"]
    readonly property var tiles: !browsing ? [] : (App.settings.cloudMoodsFirst
        ? (App.settings.cloudHideMoods ? [] : moods).concat(App.settings.cloudHideGenres ? [] : genres)
        : (App.settings.cloudHideGenres ? [] : genres).concat(App.settings.cloudHideMoods ? [] : moods))
    readonly property bool desktop: width >= 870 && access
    readonly property var accountPages: [
        {key:"likes", label:qsTr("Liked tracks"), icon:"heart"},
        {key:"recent", label:qsTr("Recently played"), icon:"history"},
        {key:"mine", label:qsTr("My public playlists"), icon:"list"},
        {key:"savedSets", label:qsTr("Liked playlists"), icon:"bookmark"},
        {key:"following", label:qsTr("Following"), icon:"users"},
        {key:"feed", label:qsTr("From artists you follow"), icon:"rss"}
    ]
    readonly property bool results: ["search","artists","sets"].includes(tab)
    readonly property bool directory: ["artists","sets","mine","savedSets","following","releases"].includes(tab)
    readonly property bool detail: ["track","artist","radio","set","releases"].includes(tab)
    readonly property bool account: accountPages.some(p => p.key === tab)
    readonly property bool collection: tab === "lists" || account || tab === "library"
    readonly property bool browsing: tab === "discover" || (tab === "search" && !query)
    readonly property bool hero: access && (tab === "lists" || detail || account || (results && !!query))
    readonly property string heading: tab === "lists" ? MusicQueue.cloudLists[playlist]?.name || qsTr("Playlists")
        : account ? accountPages.find(p => p.key === tab).label : detail ? entry.title || "" : query
    property var entry: ({})
    property var trail: []
    property string localFilter: ""
    property bool albumsOnly: false
    readonly property var records: task?.ok ? task.result : []
    readonly property var tracks: tab === "lists" ? MusicQueue.cloudLists[playlist]?.tracks || []
        : tab === "track" ? [entry] : tab === "queue" ? MusicQueue.order.map(i => MusicQueue.songs[i]).filter(s => s?.source === ":soundcloud")
        : records
    readonly property var shown: {
        if (tab === "queue") return tracks
        const items = Array.from(tracks).filter(s => s && (!directory || !albumsOnly || s.album)
            && (!localFilter || [s.title,s.artist,...(s.artists || [])].join(" ").toLowerCase().includes(localFilter.toLowerCase()))
            && (directory || lengthFilter === "all" || (lengthFilter === "short" ? s.duration > 0 && s.duration < 240 : s.duration >= 240)))
        if (directory) return items
        if (sortBy === "title") items.sort((a,b) => a.title.localeCompare(b.title))
        if (sortBy === "artist") items.sort((a,b) => a.artists.join().localeCompare(b.artists.join()))
        if (sortBy === "duration") items.sort((a,b) => a.duration - b.duration)
        return items
    }
    function resetView() {
        editing = filters = manageLists = albumsOnly = false
        lengthFilter = "all"
        localFilter = ""
        list.headerItem.filterBox.clear()
        list.positionViewAtBeginning()
    }
    function go(where) {
        if (task?.loading) task.cancel()
        trail = []
        task = null
        entry = ({})
        query = ""
        tab = where
        list.headerItem.searchBox.clear()
        resetView()
        if (account && user) request()
    }
    function request() {
        if (task?.loading) task.cancel()
        if (tab === "likes") task = Music.soundCloudLikes()
        else if (tab === "search") task = Music.searchSource(":soundcloud", query)
        else task = Music.searchSource(":soundcloud/" + tab, results ? query : entry.id || "")
    }
    function run(text) {
        const q = text.trim().slice(0, 200)
        if (!q || !access) return
        MusicQueue.rememberSearch(q)
        returnTab = "discover"
        trail = []
        entry = ({})
        tab = "search"
        query = q
        list.headerItem.searchBox.text = q
        resetView()
        request()
    }
    function drill(where, item) {
        trail = trail.slice(-12).concat([{tab:tab, entry:entry, query:query, task:task, y:list.contentY, playlist:playlist}])
        task = null
        tab = where
        entry = item
        resetView()
        if (where !== "track" && where !== "lists" && where !== "queue") request()
    }
    function openList(i) {
        drill("lists", {})
        playlist = i
    }
    function openArtist(song) {
        if (song.artistId) drill("artist", {id:song.artistId, title:MusicQueue.artistsOf(song), cover:song.cover})
        else run(MusicQueue.artistsOf(song))
    }
    function actions(song, i) {
        if (!song) return []
        const opts = [
            {text:qsTr("Track details"), icon:"info", run:()=>hub.drill("track",song)},
            {text:qsTr("Go to artist"), icon:"user", run:()=>hub.openArtist(song)},
            {text:qsTr("Related tracks"), icon:"rss", run:()=>hub.drill("radio",song)},
            {text:qsTr("Copy link"), icon:"copy", run:()=>App.copy(song.permalink)}
        ]
        if (tab === "queue") {
            const index = MusicQueue.order[i]
            const current = MusicQueue.position(MusicQueue.index)
            if (i > current + 1) opts.unshift({text:qsTr("Move up"),icon:"arrow-up",run:()=>MusicQueue.moveUpcoming(index,-1)})
            if (i > current && i + 1 < tracks.length) opts.unshift({text:qsTr("Move down"),icon:"arrow-down",run:()=>MusicQueue.moveUpcoming(index,1)})
            if (i !== current) opts.unshift({text:qsTr("Remove from queue"), icon:"x",run:()=>MusicQueue.removeAt(index)})
        }
        return opts
    }
    function pin(q) {
        if (!q || App.settings.incognito) return
        const next = pins.includes(q) ? pins.filter(p => p !== q) : [q].concat(pins)
        App.setSetting("cloudPins", next)
    }
    function signOut() {
        if (login?.loading) login.cancel()
        login = null
        pairing = false
        list.headerItem.pinBox.clear()
        Music.disconnectSoundCloud()
        playlist = 0
        MusicQueue.clearCloudSession()
        user = ""
        go("discover")
    }
    function finish() {
        login = Music.finishSoundCloudLogin(list.headerItem.pinBox.text.trim())
        login.finished.connect(name => {
            user = name
            pairing = false
            list.headerItem.pinBox.clear()
            go("likes")
        })
    }
    component LabelText: Text {
        color: Theme.text
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    // Each cell has a small inset to keep adjacent covers out at fractional scales.
    component Artwork: Image {
        required property int cell
        source: visible ? "qrc:/branding/music-covers.jpg" : ""
        sourceClipRect: Qt.rect(Math.round(cell % 4 * 313.5) + 3, Math.round(Math.floor(cell / 4) * 313.5) + 3, 307, 307)
        fillMode: Image.PreserveAspectCrop
        mipmap: true
    }
    component Tile: AbstractButton {
        id: tile
        required property string modelData
        required property int index
        property bool pinned: false
        readonly property int cell: hub.coverFor(modelData)
        Accessible.name: modelData
        hoverEnabled: true
        height: hub.compact ? 68 : Math.min(116, width * 0.53)
        onClicked: hub.run(modelData)
        background: Rectangle {
            radius: Theme.radiusMd
            color: Theme.surface2
            opacity: tile.down ? 0.75 : 1
            border.color: tile.hovered || tile.activeFocus ? Theme.accent : Theme.border
            border.width: 1
            Item {
                anchors.fill: parent
                anchors.margins: 5
                clip: true
                Artwork {
                    height: parent.height
                    width: Math.min(parent.width, height * 1.3)
                    anchors.right:parent.right
                    cell: tile.cell
                }
                Rectangle {
                    id: tintPanel
                    anchors.fill:parent
                    readonly property color tone: hub.palette[tile.cell % hub.palette.length]
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Qt.darker(tintPanel.tone,2.6) }
                        GradientStop { position: 0.53; color: Theme.alpha(Qt.darker(tintPanel.tone,2.1),0.84) }
                        GradientStop { position: 1; color: Theme.alpha(tintPanel.tone,0.05) }
                    }
                }
            }
        }
        contentItem: Item {
            LabelText {
                x: 11; y: 10
                width: parent.width - 24
                color: "white"
                font.pixelSize: hub.compact ? 16 : 19
                font.family: Theme.fontDisplay
                font.weight: Font.Bold
                text: tile.modelData
                style: Text.Raised
                styleColor: "#22000000"
            }
            IconButton {
                visible: tile.pinned
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                iconName: "x"
                iconColor: "white"
                tip: qsTr("Unpin search")
                onClicked: hub.pin(tile.modelData)
            }
        }
    }
    function coverFor(name) {
        const i = genres.concat(moods).indexOf(name)
        return i < 0 ? name.length % 16 : [1,0,2,5,6,3,14,7,11,4,9,10,15,12,8,13,13,2,10,9][i]
    }
    readonly property var recent: App.settings.incognito ? [] : MusicQueue.recentQueries
    readonly property bool holdsBack: editing || filters || manageLists || trail.length > 0 || !!results || !!account || tab !== "discover"
    function handleBack() {
        if (editing) { editing = false; return true }
        if (filters) { filters = false; return true }
        if (manageLists) { manageLists = false; return true }
        if (trail.length) {
            if (task?.loading) task.cancel()
            const previous = trail[trail.length - 1]
            trail = trail.slice(0,-1)
            tab = previous.tab
            query = previous.query
            entry = previous.entry
            task = previous.task
            playlist = previous.playlist
            resetView()
            Qt.callLater(() => list.contentY = previous.y)
            return true
        }
        if (results) { go(returnTab); return true }
        if (account || tab === "lists") { go("library"); return true }
        if (tab !== "discover") { go("discover"); return true }
        return false
    }
    component LinkRow: AbstractButton {
        id: link
        property string symbol: "list"
        property string note: ""
        property bool selected: false
        width: parent.width
        implicitHeight: note ? 62 : 46
        hoverEnabled: true
        background: Rectangle {
            radius: Theme.radiusMd
            color: link.selected ? Theme.alpha(Theme.accent,0.14) : link.hovered || link.activeFocus ? Theme.surface3 : Theme.surface
        }
        contentItem: Item {
            Icon { name: link.symbol; x: 13; anchors.verticalCenter: parent.verticalCenter; color: Theme.accent }
            Column {
                x: 44
                width: parent.width - 76
                anchors.verticalCenter: parent.verticalCenter
                LabelText { width: parent.width; text: link.text; font.weight: Font.DemiBold }
                LabelText { visible: !!link.note; width: parent.width; text: link.note; color: Theme.textMuted; font.pixelSize: Theme.textSm }
            }
            Icon { name:"chevron-right"; anchors.right: parent.right; anchors.rightMargin:10; anchors.verticalCenter: parent.verticalCenter; color: Theme.textMuted; size:15 }
        }
    }
    component Caption: LabelText {
        width: parent.width
        font.family: Theme.fontDisplay
        font.pixelSize: Theme.textXl
        font.weight: Font.Bold
    }
    component Subtle: LabelText {
        width: parent.width
        font.pixelSize: Theme.textSm
        color: Theme.textMuted
        wrapMode: Text.Wrap
    }
    ListView {
        id: list
        anchors.fill: parent
        clip: true
        bottomMargin: Math.max(110, GlassScene.clearance + 40)
        Component.onCompleted: GlassScene.track(list)
        model: hub.shown
        WheelScroll {}
        ScrollBar.vertical: ScScrollBar {}
        header: Column {
            property alias searchBox: search
            property alias pinBox: code
            property alias filterBox: refine
            width: list.width
            spacing: hub.hero ? 0 : 14
            bottomPadding: hub.hero ? 4 : 12
            Column {
                id: panel
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: hub.hero && !hub.editing ? 6 : 14
                Flow {
                    width: parent.width
                    spacing: 8
                    visible: hub.access
                    SearchField {
                        id: search
                        width: panel.width >= 720 ? panel.width - shortcuts.width - 12 : panel.width
                        visible: hub.browsing
                        placeholderText: qsTr("Search tracks, artists and playlists")
                        onSubmitted: text => hub.run(text)
                    }
                    Row {
                        visible: !hub.browsing
                        width: parent.width
                        spacing: 8
                        IconButton {
                            iconName: "arrow-left"; tip: qsTr("Back")
                            onClicked: hub.handleBack()
                        }
                        Caption {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 50
                            text: hub.tab === "library" ? qsTr("Your SoundCloud library") : hub.tab === "profile" ? qsTr("Account")
                                : hub.tab === "queue" ? qsTr("Play queue") : hub.results ? qsTr("Search results")
                                : hub.tab === "lists" ? qsTr("Session playlists") : hub.tab === "track" ? qsTr("Track details")
                                : hub.tab === "artist" ? qsTr("Artist") : hub.tab === "radio" ? qsTr("Related tracks")
                                : hub.tab === "set" ? qsTr("Playlist") : qsTr("SoundCloud")
                        }
                    }
                    Row {
                        id: shortcuts
                        visible: hub.browsing
                        spacing: 6
                        Chip { text: qsTr("Library"); iconName:"library"; onClicked: hub.go("library") }
                        Chip { text: qsTr("Account"); iconName:"user-round"; onClicked: hub.go("profile") }
                        IconButton { visible:MusicQueue.current?.source === ":soundcloud"; iconName:"list"; tip:qsTr("Play queue"); onClicked:hub.go("queue") }
                    }
                }
                Flow {
                    visible: hub.editing
                    width: panel.width
                    spacing: 8
                    Select {
                        title: qsTr("Tile colors")
                        value: App.settings.cloudColors || "mix"
                        model: [{value: "mix", label: qsTr("Multicolor")}, {value: "cool", label: qsTr("Cool tones")}, {value: "warm", label: qsTr("Warm tones")}]
                        onPicked: v => App.setSetting("cloudColors", v)
                    }
                    Chip { text: qsTr("Compact tiles"); selected: hub.compact; onClicked: App.setSetting("cloudCompact", !hub.compact) }
                    Chip { text: qsTr("Genres"); selected: !App.settings.cloudHideGenres; onClicked: App.setSetting("cloudHideGenres", selected) }
                    Chip { text: qsTr("Moods"); selected: !App.settings.cloudHideMoods; onClicked: App.setSetting("cloudHideMoods", selected) }
                    Chip { text: qsTr("Moods first"); selected: !!App.settings.cloudMoodsFirst; onClicked: App.setSetting("cloudMoodsFirst", !selected) }
                    Chip { text: qsTr("Show artwork"); selected: !App.settings.cloudNoArt; onClicked: App.setSetting("cloudNoArt", selected) }
                    Chip {
                        text: qsTr("Reset layout")
                        onClicked: {
                            for (const k of ["cloudCompact","cloudHideGenres","cloudHideMoods","cloudMoodsFirst","cloudNoArt"]) App.setSetting(k,false)
                            App.setSetting("cloudColors","mix")
                            App.setSetting("cloudSort","rank")
                        }
                    }
                }
                LabelText {
                    width: panel.width
                    visible: !hub.access || hub.pairing
                    wrapMode: Text.Wrap
                    text: hub.pairing ? qsTr("Enter the eight digits from your browser. This session ends when you close SCANCORE.")
                        : qsTr("Sign in to search public tracks and listen to your SoundCloud likes.")
                }
                Flow {
                    visible: Music.soundCloudLoginAvailable() && (!hub.user || hub.editing || hub.tab === "profile")
                    width: panel.width
                    spacing: 8
                    ScButton {
                        text: hub.user ? qsTr("Sign out") : hub.pairing ? qsTr("Restart sign-in") : qsTr("Sign in with SoundCloud")
                        enabled: !hub.login?.loading
                        onClicked: {
                            if (hub.user) return hub.signOut()
                            hub.login = null
                            code.clear()
                            hub.pairing = true
                            App.openUrl(Music.startSoundCloudLogin())
                        }
                    }
                    SearchField {
                        id: code
                        visible: hub.pairing
                        width: 160
                        maximumLength: 8
                        inputMethodHints: Qt.ImhDigitsOnly | Qt.ImhSensitiveData
                        placeholderText: qsTr("8-digit code")
                        onSubmitted: if (finishButton.enabled) hub.finish()
                    }
                    ScButton {
                        id: finishButton
                        visible: hub.pairing
                        enabled: code.text.length === 8 && !hub.login?.loading
                        text: qsTr("Connect")
                        variant: "primary"
                        onClicked: hub.finish()
                    }
                    Chip { visible: hub.pairing; text: qsTr("Cancel")
                        onClicked: {
                            if (hub.login?.loading) hub.login.cancel()
                            Music.disconnectSoundCloud()
                            hub.login = null
                            hub.pairing = false
                            code.clear()
                        } }
                }
                LabelText { visible: !!hub.login?.error; width: panel.width; wrapMode: Text.Wrap; color: Theme.danger; text: hub.login?.error || "" }
                Column {
                    visible: hub.access && hub.tab === "profile"
                    width: parent.width; spacing: 9
                    Caption { text: hub.user || qsTr("Guest session") }
                    Subtle { text: hub.user ? qsTr("SoundCloud is connected for this session.") : qsTr("Browsing public tracks") }
                    LinkRow { text: qsTr("Appearance and layout"); symbol: "palette"; onClicked: hub.editing = !hub.editing }
                    LinkRow {
                        text: qsTr("Sleep timer"); symbol: "clock"
                        note: MusicQueue.sleepMinutes ? qsTr("Set for %1 minutes").arg(MusicQueue.sleepMinutes) : qsTr("Off")
                        onClicked: confirm.openAt(this,0,height,[0,15,30,45,60].map(n=>({
                            text:n ? qsTr("%1 minutes").arg(n) : qsTr("Off"), checked:MusicQueue.sleepMinutes===n,
                            run:()=>MusicQueue.sleepAfter(n)
                        })))
                    }
                    LinkRow {
                        visible: hub.recent.length > 0
                        text: qsTr("Clear recent searches"); symbol:"eraser"
                        onClicked: MusicQueue.recentQueries = []
                    }
                    Subtle { text: qsTr("Playlists and recent searches last for this session. Pinned searches stay on this device.") }
                }
                Column {
                    visible: hub.access && hub.tab === "library"
                    width: parent.width; spacing: 8
                    LinkRow {
                        visible: MusicQueue.current?.source === ":soundcloud"
                        symbol: "list"; text:qsTr("Play queue"); note: MusicQueue.current?.title || ""
                        onClicked: hub.drill("queue",{})
                    }
                    Caption { text: qsTr("Session playlists") }
                    Row {
                        width: parent.width; spacing: 8
                        SearchField { id:newTitle; width: parent.width - add.width - 8; placeholderText: qsTr("New playlist name"); maximumLength:50; onSubmitted:add.createList() }
                        ScButton {
                            id:add
                            iconName:"plus"; text:qsTr("Create"); enabled:!!newTitle.text.trim()
                            function createList() {
                                if (!MusicQueue.addCloudList(newTitle.text)) return Router.toast(qsTr("Choose a unique name."),"info")
                                newTitle.clear()
                                hub.openList(MusicQueue.cloudLists.length - 1)
                            }
                            onClicked:createList()
                        }
                    }
                    Repeater {
                        model: MusicQueue.cloudLists
                        LinkRow {
                            required property int index
                            required property var modelData
                            symbol: index ? "list" : "heart"
                            text: modelData.name
                            note: qsTr("%1 tracks").arg(modelData.tracks.length)
                            onClicked: hub.openList(index)
                        }
                    }
                    Caption { visible: !!hub.user; text:"SoundCloud" }
                    Repeater {
                        model: hub.user ? hub.accountPages : []
                        LinkRow {
                            required property var modelData
                            text:modelData.label; symbol:modelData.icon
                            onClicked:hub.drill(modelData.key,{})
                        }
                    }
                }
                Column {
                    visible: hub.access && hub.tab === "queue"
                    width:parent.width; spacing:8
                    Subtle { text:qsTr("Use the track menu to move or remove upcoming songs.") }
                    ScButton {
                        visible: hub.shown.length > 1
                        text:qsTr("Clear queue after current track")
                        onClicked: MusicQueue.clearUpcoming()
                    }
                }
                Flow {
                    visible: hub.results && !!hub.query
                    width: panel.width; spacing: 6
                    Repeater {
                        model: [{k:"search",t:qsTr("Tracks")},{k:"artists",t:qsTr("Artists")},{k:"sets",t:qsTr("Playlists & albums")}]
                        Chip {
                            required property var modelData
                            text:modelData.t; selected: hub.tab === modelData.k
                            onClicked: {
                                hub.tab = modelData.k
                                hub.resetView()
                                hub.request()
                            }
                        }
                    }
                }
                Rectangle {
                    visible: hub.hero
                    width: panel.width
                    radius: Theme.radiusLg
                    height: artworkBox.height + 28
                    color: Theme.surface
                    border.width: 1
                    border.color: Theme.border
                    Item {
                        id: artworkBox
                        x: 14; y:14
                        width: Math.min(165,Math.floor(parent.width * 0.32))
                        height: width
                        Artwork {
                            anchors.fill:parent
                            visible: !hub.entry.cover
                            cell: hub.tab === "likes" ? 6 : hub.coverFor(hub.heading)
                        }
                        Cover {
                            anchors.fill:parent
                            visible: !!hub.entry.cover
                            source: hub.entry.cover || ""
                            title: hub.heading
                            radius: hub.tab === "artist" ? width/2 : Theme.radiusMd
                        }
                    }
                    Column {
                        x:artworkBox.width + 28
                        width:parent.width - x - 12
                        anchors.verticalCenter:parent.verticalCenter
                        spacing:5
                        LabelText {
                            width:parent.width
                            color:Theme.accent
                            font.weight: Font.DemiBold
                            font.pixelSize: Theme.textXs
                            text: hub.tab === "radio" ? qsTr("Related tracks") : hub.tab === "artist" ? qsTr("Artist")
                                : hub.tab === "releases" ? qsTr("Releases") : hub.tab === "lists" ? qsTr("Session playlist")
                                : hub.entry.album ? qsTr("Album") : hub.entry.artist || "SoundCloud"
                        }
                        Caption { text:hub.heading; font.pixelSize: Math.min(26,Math.max(17,width/10)) }
                        LabelText { width:parent.width; color:Theme.textMuted; font.pixelSize:Theme.textSm
                            text: hub.task?.loading ? qsTr("Loading…") : hub.directory ? qsTr("%1 results").arg(hub.shown.length)
                                : hub.tab === "track" ? MusicQueue.artistsOf(hub.entry) : qsTr("%1 tracks").arg(hub.shown.length)
                        }
                        ScButton {
                            visible: !hub.directory && hub.shown.length > 0
                            compact:true; variant:"primary"; iconName:"play"
                            text:hub.tab === "track" ? qsTr("Play") : qsTr("Play all")
                            onClicked:{ MusicQueue.shuffle=false; MusicQueue.playList(hub.shown,0) }
                        }
                    }
                }
                Flow {
                    visible: hub.detail
                    width:panel.width; spacing:6
                    Chip { visible: hub.tab === "artist"; text:qsTr("Releases"); onClicked:hub.drill("releases",hub.entry) }
                    Chip { visible: hub.tab === "track"; text:qsTr("Artist"); onClicked:hub.openArtist(hub.entry) }
                    Chip { visible: hub.tab === "track"; text:qsTr("Related tracks"); onClicked:hub.drill("radio",hub.entry) }
                    Chip { visible: !!hub.entry.permalink; text:qsTr("Share"); iconName:"share-2"
                        onClicked: if (!App.shareText(hub.entry.permalink,hub.heading)) App.copy(hub.entry.permalink) }
                    Chip { visible: !!hub.entry.permalink; text:"SoundCloud"; iconName:"external-link"; onClicked:App.openUrl(hub.entry.permalink) }
                }
                Subtle {
                    visible: hub.detail && !!text
                    text: [hub.entry.genre,hub.entry.published?.slice(0,10),hub.entry.description].filter(Boolean).join("  ·  ")
                    maximumLineCount: 5
                }
                Chip {
                    visible: hub.directory && !["following","artists"].includes(hub.tab)
                    text: qsTr("Albums only"); selected:hub.albumsOnly; onClicked:hub.albumsOnly=!hub.albumsOnly
                }
                SearchField {
                    id: refine
                    width:panel.width
                    visible: hub.filters
                    placeholderText: qsTr("Filter these results")
                    onTextChanged: hub.localFilter=text
                }
                Column {
                    visible: hub.browsing && hub.access && hub.recent.length > 0
                    width:panel.width; spacing:6
                    Caption { text:qsTr("Recent searches") }
                    Repeater {
                        model:hub.recent.slice(0,3)
                        LinkRow {
                            required property string modelData
                            symbol:"history"; text:modelData
                            onClicked:hub.run(modelData)
                        }
                    }
                }
                LabelText {
                    visible: hub.access && hub.browsing && hub.pins.length > 0 && !App.settings.incognito
                    text: qsTr("Pinned searches")
                    font.pixelSize: Theme.textXl
                    font.weight: Font.Bold
                }
                Grid {
                    id: pins
                    width: panel.width
                    columns: Math.max(1, Math.floor((width + 10) / (hub.compact ? 134 : hub.desktop ? 208 : 158)))
                    spacing: 10
                    visible: hub.access && hub.browsing && hub.pins.length > 0 && !App.settings.incognito
                    Repeater {
                        model: pins.visible ? hub.pins : []
                        Tile { pinned: true; width: (pins.width - (pins.columns - 1) * pins.spacing) / pins.columns }
                    }
                }
                LabelText {
                    visible: hub.access && hub.browsing
                    text: hub.tiles.length ? qsTr("Genres and moods") : qsTr("Choose genres and moods in settings")
                    width: panel.width
                    font.pixelSize: 18
                    font.weight: Font.Bold
                }
                Grid {
                    id: discovery
                    width: panel.width
                    columns: pins.columns
                    spacing: 10
                    visible: hub.access && hub.browsing
                    Repeater {
                        model: discovery.visible ? hub.tiles : []
                        Tile { width: (discovery.width - (discovery.columns - 1) * discovery.spacing) / discovery.columns }
                    }
                }
                Column {
                    width: panel.width
                    visible: hub.tab === "lists" && (!hub.tracks.length || hub.manageLists)
                    spacing: 10
                    LabelText {
                        width: panel.width
                        wrapMode: Text.Wrap
                        text: qsTr("Session playlists clear on sign-out or exit. Use a track’s menu to add or remove it.")
                        color: Theme.textMuted
                    }
                    Row {
                        spacing: 8
                        SearchField {
                            id: titleField
                            placeholderText: qsTr("New playlist name")
                            width: Math.min(400, panel.width - create.width - 8)
                            maximumLength: 50
                            onSubmitted: create.make()
                        }
                        ScButton {
                            id: create
                            text: qsTr("Create")
                            enabled: !!titleField.text.trim()
                            function make() {
                                if (!MusicQueue.addCloudList(titleField.text)) return Router.toast(qsTr("Choose a unique name."), "info")
                                hub.playlist = MusicQueue.cloudLists.length - 1
                                titleField.clear()
                            }
                            onClicked: make()
                        }
                    }
                    Row {
                        spacing: 8
                        Select {
                            title: qsTr("Session playlists")
                            width: Math.min(400, panel.width - remove.width - 8)
                            model: MusicQueue.cloudLists.map((l,i) => ({value: i, label: l.name + " · " + l.tracks.length}))
                            value: hub.playlist
                            onPicked: i => { hub.playlist = i; hub.manageLists = false }
                        }
                        IconButton {
                            id: remove
                            visible: hub.playlist > 0
                            iconName: "trash"
                            tip: qsTr("Delete playlist")
                            onClicked: confirm.openAt(remove, 0, height, [{text: qsTr("Delete playlist"), danger: true, run: () => {
                                const index = hub.playlist
                                hub.playlist = 0
                                MusicQueue.cloudLists = MusicQueue.cloudLists.filter((l,i) => i !== index)
                            }}])
                        }
                    }
                }
                Row {
                    visible: hub.tab !== "queue" && (hub.results || hub.tracks.length > 0)
                    spacing: 8
                    IconButton {
                        visible: hub.results && !!hub.query && !App.settings.incognito
                        active: hub.pins.includes(hub.query)
                        iconName: active ? "bookmark-check" : "bookmark-plus"
                        tip: active ? qsTr("Unpin search") : qsTr("Pin search")
                        onClicked: hub.pin(hub.query)
                    }
                    IconButton {
                        visible: hub.tracks.length > 0
                        active: hub.filters || hub.lengthFilter !== "all"
                        iconName: "sliders-horizontal"
                        tip: qsTr("Sort and filter")
                        onClicked: hub.filters = !hub.filters
                    }
                    IconButton {
                        visible: !hub.directory && hub.shown.length > 0
                        iconName: "arrow-right-left"
                        tip: qsTr("Shuffle play")
                        onClicked: { MusicQueue.shuffle = true; MusicQueue.playList(hub.shown, Math.floor(Math.random()*hub.shown.length)) }
                    }
                    Chip {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: hub.tab === "lists"
                        text: qsTr("Playlists")
                        selected: hub.manageLists
                        iconName: "library"
                        onClicked: hub.manageLists = !hub.manageLists
                    }
                }
                Flow {
                    visible: hub.filters && !hub.directory && hub.tracks.length > 0
                    width: panel.width
                    spacing: 8
                    Select {
                        visible: hub.tracks.length > 0
                        title: qsTr("Sort tracks")
                        model: [{value: "rank", label: qsTr("Default order")}, {value: "artist", label: qsTr("Artist")},
                                {value: "title", label: qsTr("Track name")}, {value: "duration", label: qsTr("Shortest first")}]
                        value: hub.sortBy
                        onPicked: v => App.setSetting("cloudSort", v)
                    }
                    Select {
                        visible: hub.tracks.length > 0
                        title: qsTr("Length")
                        value: hub.lengthFilter
                        model: [{value: "all", label: qsTr("All lengths")}, {value: "short", label: qsTr("Under 4 min")}, {value: "long", label: qsTr("4 min or more")}]
                        onPicked: v => hub.lengthFilter = v
                    }
                }
                StateView {
                    width: panel.width
                    compact: true
                    task: hub.task
                    empty: !hub.shown.length && (hub.tab === "lists" || hub.tab === "queue" || !!hub.task?.ok)
                    emptyTitle: hub.tracks.length ? qsTr("No matches for these filters") : hub.directory ? qsTr("No results") : qsTr("No playable tracks here")
                    emptyIcon: "search"
                    onRetry: hub.request()
                }
            }
        }
        delegate: Loader {
            id: delegateRow
            required property var modelData
            required property int index
            width: list.width - 2 * Theme.gutter
            anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
            sourceComponent: hub.directory ? entity : track
            Component {
                id: entity
                AbstractButton {
                    id: result
                    readonly property var info: delegateRow.modelData
                    height: 74
                    Accessible.name: info.title || ""
                    hoverEnabled:true
                    background: Rectangle { radius:Theme.radiusMd; color:result.hovered ? Theme.surface2 : "transparent" }
                    contentItem: Item {
                        Cover { width:54; height:54; y:10; source:result.info.cover || ""; title:result.info.title || ""; radius:result.info.kind === "artist" ? 27 : Theme.radiusSm }
                        Column {
                            x:66; width:parent.width-94; anchors.verticalCenter:parent.verticalCenter
                            LabelText { width: parent.width; text:result.info.title || ""; font.weight:Font.Bold }
                            Subtle { text:result.info.kind === "artist" ? qsTr("%1 followers").arg(result.info.followers || 0)
                                : [result.info.album ? qsTr("Album") : qsTr("Playlist"),result.info.artist,qsTr("%1 tracks").arg(result.info.count || 0)].filter(Boolean).join(" · "); maximumLineCount:1 }
                        }
                        Icon { anchors.right:parent.right; anchors.verticalCenter:parent.verticalCenter; name:"chevron-right"; color:Theme.textMuted }
                    }
                    onClicked: hub.drill(info.kind,info)
                }
            }
            Component {
                id: track
                SongRow {
                    song: delegateRow.modelData
                    extraActions: hub.actions(song,delegateRow.index)
                    onPlayed: hub.tab === "queue" ? MusicQueue.go(MusicQueue.order[delegateRow.index]) : MusicQueue.playList(hub.shown,delegateRow.index)
                }
            }
        }
    }
    ActionMenu { id: confirm }
}
