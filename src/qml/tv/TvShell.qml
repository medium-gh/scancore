import QtQuick
import QtQuick.Controls.Basic
import Scancore

// SCANCORE on a TV (App.tv): its own screens for the remote, drawn on a
// 1920 × 1080 canvas scaled to the screen. The opening plays while Home
// loads behind it, then Who's watching? (when the profiles ask), then the
// sections under the bar along the top, with pages over them (a title's
// details). Readers and the player stay the app's own, over everything
// (Main's immersive stack). Pages without a TV design show as on a
// computer, inside it (TvClassic).
FocusScope {
    id: tv
    anchors.fill: parent

    // "opening", "profiles", "pin", "edit", "app" or "switching".
    property string phase: "opening"
    property string section: "home"
    property var visited: ({ home: true })
    // An asynchronous Repeater can report its full count before itemAt()
    // has a Loader. Publish each section when its page is actually ready.
    property var sectionPages: ({})
    readonly property Item sectionItem: sectionPages[section] || null
    readonly property Item page: stack.depth > 0 ? stack.currentItem : sectionItem
    readonly property bool onSection: stack.depth === 0

    // Who's watching? at start: when the profiles ask it, or the profile
    // open needs its PIN. One profile with no lock goes straight in.
    readonly property var people: Profiles.list
    readonly property var activeProfile: people.find(p => p.active) || ({})
    readonly property bool needPicker: Profiles.needsPin(Profiles.active)
        || (Profiles.askNow && (people.length > 1 || people.some(p => p.locked)))

    Component.onCompleted: {
        Tv.unit = Qt.binding(() => Math.max(0.25, tv.height / 1080))
        if (Tv.still) Qt.callLater(() => { if (phase === "opening") opening.t = 0 })
        // The whole opening once a day.
        const today = Qt.formatDate(new Date(), Qt.ISODate)
        if (App.settings.tvOpeningDay === today) opening.pace = 2.2
        else App.setSetting("tvOpeningDay", today)
        Qt.callLater(() => { if (phase === "opening") takeFocus() })
    }

    // ---------------------------------------------------------- navigation
    function sectionPath(key) {
        switch (key) {
        case "home": return "tv/TvHome.qml"
        case "anime": return "tv/TvHome.qml"
        case "comics": return "tv/TvHome.qml"
        case "novels": return "tv/TvHome.qml"
        case "library": return "tv/TvLibrary.qml"
        case "music": return "tv/TvMusic.qml"
        case "search": return "tv/TvSearch.qml"
        case "settings": return "tv/TvSettings.qml"
        }
        return ""
    }
    // Where Settings was opened from: Back returns there.
    property string cameFrom: "home"
    readonly property var sectionKeys: ["home", "comics", "novels", "anime", "music", "library", "search", "settings"]
    function goSection(name) {
        if (name === "notifications") return
        // One left out in Settings → Look.
        if (!Router.sectionShown(name)) name = "home"
        if (sectionKeys.indexOf(name) < 0) name = name === "history" || name === "downloads" ? "library" : "home"
        if (stack.depth > 0) stack.clear(StackView.Immediate)
        if (name === section) {
            const it = sectionItem
            if (it && typeof it.toTop === "function") it.toTop()
            return
        }
        if (name === "settings") cameFrom = section
        const v = Object.assign({}, visited)
        v[name] = true
        visited = v
        section = name
        if (App.profiling) App.profilePlace(name)
        Router.section = name
        Qt.callLater(() => {
            const it = sectionItem
            if (phase === "app" && stack.depth === 0) topBar.shown = !it || it.wantsBar !== false
            if (it && typeof it.shownAgain === "function") it.shownAgain()
        })
    }

    // Load the two heavier pages in the background, without creating a
    // player or requesting any title until one is selected.
    property var detailsComponent
    property var playerComponent
    Timer {
        interval: 900
        running: tv.phase === "app" && !tv.detailsComponent
        onTriggered: {
            tv.detailsComponent = Qt.createComponent(Qt.resolvedUrl("TvDetails.qml"), Component.Asynchronous, tv)
            tv.playerComponent = Qt.createComponent(Qt.resolvedUrl("../pages/WatchPage.qml"), Component.Asynchronous, tv)
        }
    }
    // What the next start opens on (TvOpening), once this one has settled.
    Timer {
        interval: 20000
        running: tv.phase === "app"
        onTriggered: { const home = tv.sectionPages.home; if (home && home.covers) App.paintCovers(home.covers()) }
    }
    // A page opened from anywhere (Router): the TV's own where there is one.
    function push(path, props) {
        props = props || {}
        let url = "", p = props
        if (path === "pages/ShowDetails.qml") {
            url = "TvDetails.qml"
            p = { mode: "tmdb", kind: props.kind || "tv", summary: props.summary || {}, autoWatch: !!props.autoWatch }
        } else if (path === "pages/AnimeDetails.qml") {
            url = "TvDetails.qml"
            p = { mode: props.sourceUrl ? "source" : "anilist", anilistId: props.anilistId || 0, sourceUrl: props.sourceUrl || "",
                  summary: props.summary || {}, autoResume: !!props.autoResume, playEpisode: props.playEpisode || null }
        } else if (path === "pages/ComicDetails.qml" || path === "pages/NovelDetails.qml") {
            url = "TvBook.qml"
            p = { media: path === "pages/NovelDetails.qml" ? "novel" : "comic", url: props.url || "", summary: props.summary || {}, note: props.note || "", autoResume: !!props.autoResume }
        } else if (path === "pages/MusicCollection.qml") {
            url = "TvMusicCollection.qml"
            p = { item: props.item || {} }
        } else if (path === "pages/SourcePage.qml") {
            url = "TvSource.qml"
        } else if (path.startsWith("tv/")) {
            url = path.slice(3)
            // Now playing is there once: opened again, it is gone back to.
            if ((url === "TvNowPlaying.qml" || url === "TvAudiobook.qml") && stack.currentItem && stack.currentItem.nowPlaying) return
        } else if (path === "pages/SettingsPage.qml") {
            goSection("settings")
            return
        } else {
            url = "TvClassic.qml"
            p = { path: path, props: props }
        }
        // The computer's page of a title, for what the TV's does not have.
        if (props.everything) {
            delete props.everything
            url = "TvClassic.qml"
            p = { path: path, props: props }
        }
        p.tv = tv
        const ready = url === "TvDetails.qml" && detailsComponent?.status === Component.Ready
        if (App.profiling) App.profilePlace(path)
        stack.push(ready ? detailsComponent : Qt.resolvedUrl(url), p, StackView.PushTransition)
    }

    // ------------------------------------------------------- a title's menu
    // Over whatever shows: Select held on a title, and what it asks next.
    function ask(opts) { shellSheet.show(opts) }
    function link(title, address) { ask({ title: title, link: address }) }
    function titleMenu(card) {
        if (!card) return
        // One of the listener's own audiobooks.
        if (card.audiobook) {
            const book = card.audiobook, words = (text) => qsTranslate("SeriesMenu", text)
            ask({ kicker: qsTranslate("AudiobooksPage", "Audiobooks"), title: book.title,
                  options: [
                      book.state === "finished" ? null : { value: "finished", label: words("Mark finished"), icon: "check" },
                      book.state ? { value: "", label: words("Mark not started"), icon: "rotate-ccw" } : null,
                      book.canSplit ? { value: "split", label: words("Split into books"), icon: "layers" } : null,
                      book.canJoin ? { value: "join", label: words("Join into one book"), icon: "book-open" } : null].filter(Boolean),
                  onPick: (v) => {
                      if (v === "split") Audiobooks.split(book.id)
                      else if (v === "join") Audiobooks.join(book.id)
                      else Audiobooks.mark(book.id, v)
                  } })
            return
        }
        const item = card.entry || card.series || (card.anime ? Anime.seriesFor(card.anime) : null)
        const id = item && item.id || ""
        if (item && item.members) {
            ask({ kicker: qsTr("Library"), title: card.title || "", options: [{ value: "separate", label: qsTr("Separate"), icon: "layers" }],
                  onPick: () => Library.separate(item.members.map(m => m.id)) })
            return
        }
        const read = !!id && !!Library.lastProgress(id).unitKey
        const saved = !!id && Library.isSaved(id)
        const shows = !item || item.media === "anime"
        ask({ kicker: shows ? qsTranslate("ShowsPage", "Shows") : item.media === "novel" ? qsTr("Novels") : qsTr("Comics"), title: card.title || "",
              options: [
                  { value: "open", label: qsTr("Details"), icon: "info" },
                  read ? { value: "resume", label: shows ? qsTr("Continue watching") : qsTr("Continue reading"), icon: "play" } : null,
                  !item && card.watchable ? { value: "play", label: qsTr("Watch"), icon: "play" } : null
              ].concat(libraryOptions(item), read ? [{ value: "forget", label: qsTr("Remove from history"), icon: "history", danger: true }] : []).filter(Boolean),
              onPick: (v) => {
                  if (v === "open") { if (item) Router.openSeries(item, null); else card.open() }
                  else if (v === "resume") Router.resume(Object.assign({}, item, Library.seriesRow(id)))
                  else if (v === "play") card.play()
                  else if (v === "forget") Router.forget(item)
                  else libraryPick(item, v)
              } })
    }
    // A song's menu; `more`: a page's own choices, first.
    function songMenu(song, more, queued) {
        if (!song) return
        const cloud = song.source === ":soundcloud", ytm = song.source === ":ytm"
        const artists = ytm ? (song.artistLinks || []).filter(a => a.id).slice(0, 3) : []
        const saved = !cloud && Music.isSaved(song.id)
        const own = more || []
        ask({ kicker: MusicQueue.artistsOf(song) || song.anime || "", title: song.title || "",
              options: own.map((o, i) => ({ value: i, label: o.label, icon: o.icon, danger: o.danger })).concat([
                  queued ? null : { value: "next", label: qsTr("Play next"), icon: "skip-forward" },
                  queued ? null : { value: "queue", label: qsTr("Add to queue"), icon: "list" },
                  cloud && song.artistId ? { value: "person", label: qsTr("Go to artist"), icon: "user-round" } : null,
                  cloud ? { value: "alike", label: qsTr("Related tracks"), icon: "radio" } : null,
                  cloud ? null : { value: "save", label: saved ? qsTr("Remove from library") : qsTr("Save to library"), icon: "heart" },
                  !KeptSongs.can(song) ? null : KeptSongs.stateOf(song.id) ? { value: "drop", label: qsTr("Remove download"), icon: "trash" } : { value: "keep", label: qsTr("Download"), icon: "download" },
                  MusicQueue.appSources[song.source] ? { value: "radio", label: qsTr("Start radio"), icon: "radio" } : null]
                  .concat(artists.map((a, i) => ({ value: "artist" + i, label: qsTr("Go to %1").arg(a.name), icon: "user-round" })))
                  .concat([ytm && song.albumId ? { value: "album", label: qsTr("Go to album"), icon: "square-library" } : null,
                           (song.video || ytm) && !cloud && !queued ? { value: "video", label: qsTr("Watch the video"), icon: "tv" } : null])).filter(Boolean),
              onPick: (v) => {
                  if (typeof v === "number") own[v].run()
                  else if (v === "next") MusicQueue.playNext(song)
                  else if (v === "queue") MusicQueue.addToQueue(song)
                  else if (v === "person") Router.openMusicItem({ kind: "cloud", source: ":soundcloud", what: "artist", id: song.artistId, title: MusicQueue.artistsOf(song), cover: song.cover || "" })
                  else if (v === "alike") Router.openMusicItem({ kind: "cloud", source: ":soundcloud", what: "radio", id: song.id, title: song.title, cover: song.cover || "" })
                  else if (v === "save") { Music.setSaved(song, !saved); if (!saved) Router.toast(qsTr("Saved to your library"), "success") }
                  else if (v === "keep") KeptSongs.keep([song])
                  else if (v === "drop") KeptSongs.drop([song.id])
                  else if (v === "radio") { MusicQueue.playList([song], 0); MusicQueue.radioFrom(song, true, true) }
                  else if (v === "album") Router.openMusicItem({ kind: "album", title: song.album || "", cover: song.cover || "", source: ":ytm", raw: { browseId: song.albumId, kind: "album" } })
                  else if (v === "video") Router.openNowPlaying(song, true)
                  else { const a = artists[Number(v.slice(6))]; Router.openMusicItem({ kind: "artist", title: a.name, source: ":ytm", raw: { browseId: a.id, kind: "artist" } }) }
              } })
    }
    // The library's part of a title's menu.
    function libraryOptions(item) {
        const id = item && item.id || ""
        if (!id) return []
        if (!Library.isSaved(id)) return [{ value: "save", label: qsTr("Add to library"), icon: "bookmark-plus" }]
        const on = Array.from(Library.lists(id))
        const named = Router.libraryCategories(item.media, true, on).filter(c => on.indexOf(c.value) >= 0)
        const list = named.find(c => c.value === on[0]) || named[0]
        return [{ value: "list", label: qsTr("Lists"), icon: "library", detail: !list ? "" : named.length > 1 ? list.label + " +" + (named.length - 1) : list.label },
                Library.isFavourite(id) ? { value: "unlike", label: qsTr("Remove from favourites"), icon: "heart" }
                                        : { value: "like", label: qsTr("Add to favourites"), icon: "heart" },
                { value: "combine", label: qsTr("Combine"), icon: "layers" },
                { value: "unsave", label: qsTr("Remove from library"), icon: "trash", danger: true }]
    }
    function libraryPick(item, v) {
        if (v === "save") {
            Library.save(item)
            Router.toast(qsTr("Added to your library"), "success")
        } else if (v === "list") {
            const on = Array.from(Library.lists(item.id)), all = Router.libraryCategories(item.media, false, on)
            const options = all.map(c => ({ value: c.value, label: c.label }))
            // Only the built-in ones: one of them. With the user's own, those
            // are ticked besides.
            if (!all.some(c => c.custom))
                ask({ kicker: item.title || "", title: qsTr("Lists"), selected: on[0], options: options,
                      onPick: (list) => Library.setOnList([item.id], list, true) })
            else
                ask({ kicker: item.title || "", title: qsTr("Lists"), several: true, picked: on, options: options,
                      onPick: (picked) => {
                          const was = Array.from(Library.lists(item.id))
                          const turned = picked.find(v => was.indexOf(v) < 0) || was.find(v => picked.indexOf(v) < 0)
                          if (turned) Library.setOnList([item.id], turned, picked.indexOf(turned) >= 0)
                          shellSheet.picked = Array.from(Library.lists(item.id))
                      } })
        } else if (v === "combine") {
            // Ticked: shown with it as one.
            const task = Library.entries(item.media, true)
            task.finished.connect(r => {
                const all = Array.from(r), own = all.find(e => e.id === item.id), near = Seasons.alike(item, all).slice(0, 40)
                const on = near.filter(e => own && own.setId && e.setId === own.setId).map(e => e.id)
                let was = on
                ask({ kicker: item.title || "", title: qsTr("Combine"), several: true, picked: on, options: near.map(e => ({ value: e.id, label: e.title })),
                      onPick: (picked) => {
                          const added = picked.find(id => was.indexOf(id) < 0), left = was.find(id => picked.indexOf(id) < 0)
                          if (added) Library.combine([item.id, added])
                          else if (left) Library.separate([left])
                          was = Array.from(picked)
                      } })
            })
        } else if (v === "like" || v === "unlike") Library.setFavourite(item.id, v === "like")
        else if (v === "unsave") Router.unsave(item)
    }

    // Back (the remote's, Escape): the page's own steps first, then the
    // page, then up to the bar, then Home. False: nothing left (the app
    // goes to the background).
    function back() {
        if (phase === "opening") { opening.skip(); return true }
        if (phase === "switching") return true
        if (shellSheet.open) { shellSheet.close(); return true }
        if (phase === "pin") { pinFlow.cancelled(); return true }
        if (phase === "edit") { if (!editor.back()) editor.done(); return true }
        if (phase === "profiles") {
            const p = pickerLoader.item
            if (p && p.manage) { p.manage = false; p.focusTile(p.current); return true }
            if (p && p.fromApp) { p.closed(); return true }
            return false
        }
        const it = page
        if (it && typeof it.back === "function" && it.back()) return true
        if (stack.depth > 0) {
            // pop() never takes away the last page.
            stack.popCurrentItem(StackView.PopTransition)
            Qt.callLater(focusPage)
            return true
        }
        // Settings: Back returns to where it was opened.
        if (section === "settings") {
            goSection(cameFrom)
            Qt.callLater(focusPage)
            return true
        }
        if (!topBar.engaged) {
            if (it && typeof it.toTop === "function") it.toTop()
            toBar()
            return true
        }
        if (section !== "home") {
            goSection("home")
            topBar.enterBar("home")
            return true
        }
        return false
    }

    // The focus where this phase has it (SpatialFocus asks when it is lost).
    function takeFocus() {
        switch (phase) {
        case "opening": openingKeys.forceActiveFocus(); return true
        case "switching": tv.forceActiveFocus(); return true
        case "pin": pinFlow.forceActiveFocus(); return true
        case "edit": editor.forceActiveFocus(); return true
        case "profiles": { const p = pickerLoader.item; if (p) p.focusTile(p.current); return true }
        }
        if (shellSheet.open) { shellSheet.focusRow(); return true }
        if (topBar.engaged) { topBar.enterBar(topBar.current); return true }
        focusPage()
        return true
    }
    // Back from another app (Android's settings, the home screen): the
    // focus where this screen keeps it, if it came back to nothing.
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state === Qt.ApplicationActive) Qt.callLater(() => { if (tv.focusNowhere()) tv.takeFocus() })
        }
    }
    // No one has the focus, or only the shell itself (never a player or a
    // page of the app's over it).
    function focusNowhere() {
        const f = Window.activeFocusItem
        return !f || f === tv || (Window.window && f === Window.window.contentItem)
    }
    // Nothing of the TV's has the focus (none yet, or a closed popup took it).
    function focusLost() {
        const f = Window.activeFocusItem
        if (!f) return true
        for (let i = f; i; i = i.parent) if (i === tv) return f === tv
        return true
    }
    function focusPage() {
        const it = page
        if (!it) return
        if (typeof it.focusIn === "function") it.focusIn()
        else it.forceActiveFocus()
    }
    // A page's top edge: the remote goes up to the bar.
    function toBar() {
        topBar.shown = true
        topBar.enterBar(section)
    }

    // --------------------------------------------------------------- start
    // The bar as the page wants it.
    function setBar() { topBar.shown = !sectionItem || sectionItem.wantsBar !== false }
    function startApp(fromOpening) {
        phase = "app"
        setBar()
        const it = sectionItem
        // The opening already started Home as the logo moved into place.
        // Only coming from the profile picker needs a fresh entrance.
        if (!fromOpening && it && typeof it.enterFromStart === "function") it.enterFromStart()
        Qt.callLater(focusPage)
    }
    function picked(profile) {
        if (profile.active) {
            pickerLoader.active = false
            startApp()
            return
        }
        phase = "switching"
        // The pick has grown and the rest gone: SCANCORE starts again on it.
        switchTimer.restart()
        switchTimer.target = profile
    }
    Timer {
        id: switchTimer
        property var target: null
        interval: Tv.ms(120)
        onTriggered: if (!Profiles.switchTo(target.id)) { tv.phase = "profiles"; picker().open(false) }
    }
    function picker() { pickerLoader.active = true; return pickerLoader.item }
    function chooseProfile(profile) {
        if (Profiles.needsPin(profile.id)) {
            pinFlow.after = () => tv.picker().pickNow(profile)
            pinFlow.ask(profile, "unlock", (pin) => Profiles.unlock(profile.id, pin))
            return false
        }
        return true
    }
    // Settings → Profiles: one profile to change, or a new one (null). The
    // PIN of a locked profile first, and back to Settings after.
    property bool editFromApp: false
    function editProfile(p) {
        const open = () => { editFromApp = true; topBar.shown = false; phase = "edit"; editor.open(p) }
        if (!Profiles.canManage) {
            pinFlow.after = open
            pinFlow.ask({}, "manage", (pin) => Profiles.unlockManage(pin))
        } else if (p && Profiles.needsPin(p.id)) {
            pinFlow.after = open
            pinFlow.ask(p, "unlock", (pin) => Profiles.unlock(p.id, pin))
        } else open()
    }
    function backToApp() {
        editFromApp = false
        phase = "app"
        setBar()
        const it = page
        if (it && typeof it.shownAgain === "function") it.shownAgain()
        else Qt.callLater(focusPage)
    }
    function showProfiles(fromApp) {
        phase = "profiles"
        topBar.shown = false
        const p = picker()
        p.fromApp = !!fromApp
        p.showLockup = true
        p.open(false)
    }

    // ------------------------------------------------------------- canvas
    Rectangle { anchors.fill: parent; color: Tv.bg }

    Item {
        id: canvas
        width: tv.width / Tv.unit
        height: 1080
        scale: Tv.unit
        transformOrigin: Item.TopLeft

        // The sections, each kept once opened.
        Item {
            id: sectionLayer
            anchors.fill: parent
            visible: tv.phase === "app" || tv.phase === "opening" && !tv.needPicker
            opacity: stack.depth > 0 ? 0 : 1
            // Changes places with the pages over it behind the curtain.
            Behavior on opacity { SequentialAnimation { PauseAnimation { duration: Tv.ms(100) } PropertyAction {} } }
            Repeater {
                id: sections
                model: tv.sectionKeys
                delegate: Loader {
                    id: sectionLoader
                    required property string modelData
                    readonly property string key: modelData
                    readonly property bool current: tv.section === key
                    anchors.fill: parent
                    active: tv.visited[key] === true
                    visible: current
                    focus: current && stack.depth === 0
                    asynchronous: true
                    source: tv.sectionPath(key) ? Qt.resolvedUrl(tv.sectionPath(key).replace("tv/", "")) : Qt.resolvedUrl("TvClassic.qml")
                    onLoaded: {
                        if (!item) return
                        // Keep Home hidden under the fading cover until onEntering.
                        if (key === "home" && tv.phase === "opening" && !opening.enteredSent) item.enterT = 0
                        if (item.tv !== undefined) item.tv = tv
                        if (item.section !== undefined) item.section = key
                        if (!tv.sectionPath(key)) {
                            item.topInset = 168
                            item.path = "pages/HomePage.qml"
                        }
                        const pages = Object.assign({}, tv.sectionPages)
                        pages[key] = item
                        tv.sectionPages = pages
                        if (current && tv.phase === "app") Qt.callLater(tv.focusPage)
                        // Loaded after goSection looked: the bar as this page wants it.
                        if (current && tv.phase === "app" && stack.depth === 0) topBar.shown = item.wantsBar !== false
                    }
                }
            }
        }

        StackView {
            id: stack
            anchors.fill: parent
            visible: depth > 0 || busy
            // The old page goes dark, then the new one comes out of it (the
            // curtain): fading the pages themselves, their pictures' edges
            // showed, and one through the other.
            pushEnter: Transition { SequentialAnimation {
                PropertyAction { property: "opacity"; value: 0 }
                PauseAnimation { duration: Tv.ms(100) }
                PropertyAction { property: "opacity"; value: 1 }
                NumberAnimation { property: "scale"; from: 1.03; to: 1; duration: Tv.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
            } }
            pushExit: Transition { SequentialAnimation { PauseAnimation { duration: Tv.ms(100) } PropertyAction { property: "opacity"; value: 0 } } }
            popEnter: Transition { SequentialAnimation {
                PropertyAction { property: "opacity"; value: 0 }
                PauseAnimation { duration: Tv.ms(100) }
                PropertyAction { property: "opacity"; value: 1 }
                NumberAnimation { property: "scale"; from: 0.98; to: 1; duration: Tv.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
            } }
            popExit: Transition { SequentialAnimation { PauseAnimation { duration: Tv.ms(100) } PropertyAction { property: "opacity"; value: 0 } } }
            onCurrentItemChanged: if (currentItem) Qt.callLater(tv.focusPage)
            onDepthChanged: {
                turn.restart()
                topBar.shown = depth === 0 && (!tv.sectionItem || tv.sectionItem.wantsBar !== false)
                if (App.profiling && depth === 0) App.profilePlace(tv.section)
            }
        }

        Rectangle {
            id: curtain
            anchors.fill: parent
            color: Tv.bg
            opacity: 0
            visible: opacity > 0
            SequentialAnimation {
                id: turn
                NumberAnimation { target: curtain; property: "opacity"; to: 1; duration: Tv.ms(100) }
                NumberAnimation { target: curtain; property: "opacity"; to: 0; duration: Tv.ms(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
            }
        }

        TvTopBar {
            id: topBar
            current: tv.section
            shown: false
            visible: tv.phase === "app" && stack.depth === 0 && opacity > 0
            onNavigate: (key) => {
                tv.goSection(key)
                topBar.enterBar(key)
            }
            onLeave: {
                tv.focusPage()
            }
            onOpenProfile: shellSheet.show({
                kicker: tv.activeProfile.name || qsTr("Main"),
                title: qsTr("Profile"),
                options: (MusicQueue.active || Audiobooks.active ? [{ label: qsTr("Now playing"), value: "playing", icon: Audiobooks.active ? "headphones" : "music" }] : []).concat([{ label: qsTr("Switch profile"), value: "switch", icon: "users" },
                          { label: qsTr("Settings"), value: "settings", icon: "settings" },
                          { label: qsTr("Exit"), value: "exit", icon: "log-out" }]),
                onPick: (v) => {
                    if (v === "playing") { if (Audiobooks.active) Router.openAudiobook(); else Router.openNowPlaying() }
                    else if (v === "switch") tv.showProfiles(true)
                    else if (v === "settings") { tv.goSection("settings"); tv.focusPage() }
                    else if (App.platform === "android") App.moveToBackground()
                    else Qt.quit()
                }
            })
        }
        // A section that scrolls its rows hides the bar; at its top it shows.
        Connections {
            target: tv.sectionItem
            ignoreUnknownSignals: true
            function onWantsBarChanged() { if (stack.depth === 0 && tv.phase === "app") topBar.shown = tv.sectionItem.wantsBar !== false }
        }

        Loader {
            id: pickerLoader
            anchors.fill: parent
            active: tv.needPicker
            visible: tv.phase === "opening" || tv.phase === "profiles" || tv.phase === "switching" || tv.phase === "pin" || tv.phase === "edit"
            focus: tv.phase === "profiles"
            sourceComponent: TvProfiles {
                // Hidden until the opening hands over.
                enterT: -100000
                showLockup: tv.phase !== "opening"
                visible: tv.phase !== "pin" && tv.phase !== "edit"
                function pickNow(p) { tv.phase = "profiles"; go(people.findIndex(x => x.id === p.id)) }
                onChosen: (p) => tv.picked(p)
                onEdit: (p) => {
                    if (Profiles.needsPin(p.id)) {
                        pinFlow.after = () => { tv.phase = "edit"; editor.open(p) }
                        pinFlow.ask(p, "unlock", (pin) => Profiles.unlock(p.id, pin))
                        return
                    }
                    tv.phase = "edit"
                    editor.open(p)
                }
                onAddNew: { tv.phase = "edit"; editor.open(null) }
                onManagePin: {
                    pinFlow.after = () => { tv.phase = "profiles"; manage = true; focusTile(current) }
                    pinFlow.ask({}, "manage", (pin) => Profiles.unlockManage(pin))
                }
                onClosed: { pickerLoader.active = false; tv.startApp() }
                // Picking a locked profile asks its PIN first.
                guard: (p) => tv.chooseProfile(p)
            }
        }

        // Behind the PIN and the editor when they open from Settings.
        Rectangle {
            anchors.fill: parent
            color: Tv.bg
            visible: tv.phase === "pin" || tv.phase === "edit"
        }

        TvPinPad {
            id: pinFlow
            visible: tv.phase === "pin"
            focus: visible
            property var after: null
            property string was: "profiles"
            function ask(p, m, checkFn) {
                was = tv.phase
                tv.phase = "pin"
                open(p, m, checkFn)
            }
            onAccepted: {
                const f = after
                after = null
                tv.phase = was
                if (f) f()
            }
            onCancelled: {
                after = null
                tv.phase = was
                if (was === "app") tv.backToApp()
                else Qt.callLater(() => tv.picker().focusTile(tv.picker().current))
            }
        }

        TvProfileEdit {
            id: editor
            visible: tv.phase === "edit"
            focus: visible
            onDone: {
                if (tv.editFromApp) { tv.backToApp(); return }
                tv.phase = "profiles"
                const p = tv.picker()
                p.manage = true
                p.enter(0)
                Qt.callLater(() => p.focusTile(p.current))
            }
        }

        TvSheet { id: shellSheet }
        // Any key goes on from the opening.
        Item {
            id: openingKeys
            visible: tv.phase === "opening"
            width: 1
            height: 1
            // (A stop of its own, so the window passes the key on.)
            activeFocusOnTab: true
            readonly property bool tvOwnFocus: true
            Keys.onPressed: (event) => { event.accepted = true; opening.skip() }
        }

        TvOpening {
            id: opening
            enterLead: tv.needPicker ? 350 : 620
            visible: tv.phase === "opening" || tv.phase !== "opening" && t < endAt
            ready: tv.needPicker || (tv.sectionItem && tv.sectionItem.ready === true) || readyTimer.done
            onEntering: {
                if (tv.needPicker) {
                    const p = tv.picker()
                    p.open(false)
                } else {
                    const it = tv.sectionItem
                    if (it && typeof it.enterFromStart === "function") it.enterFromStart()
                    tv.setBar()
                }
            }
            onFinished: {
                if (tv.needPicker) {
                    tv.phase = "profiles"
                    tv.picker().showLockup = true
                } else tv.startApp(true)
            }
            Timer {
                id: readyTimer
                property bool done: false
                interval: 9000
                running: true
                onTriggered: done = true
            }
        }
    }
}
