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
    }

    // ---------------------------------------------------------- navigation
    function sectionPath(key) {
        switch (key) {
        case "home": return "tv/TvHome.qml"
        case "anime": return "tv/TvHome.qml"
        case "comics": return "tv/TvHome.qml"
        case "novels": return "tv/TvHome.qml"
        case "library": return "tv/TvLibrary.qml"
        case "search": return "tv/TvSearch.qml"
        case "settings": return "tv/TvSettings.qml"
        }
        return ""
    }
    readonly property var sectionKeys: ["home", "comics", "novels", "anime", "music", "library", "search", "settings"]
    function goSection(name) {
        if (name === "notifications") return
        if (sectionKeys.indexOf(name) < 0) name = name === "history" || name === "downloads" ? "library" : "home"
        if (stack.depth > 0) stack.clear(StackView.Immediate)
        if (name === section) {
            const it = sectionItem
            if (it && typeof it.toTop === "function") it.toTop()
            return
        }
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
        } else if (path === "pages/SettingsPage.qml") {
            goSection("settings")
            return
        } else {
            url = "TvClassic.qml"
            p = { path: path, props: props }
        }
        p.tv = tv
        const ready = url === "TvDetails.qml" && detailsComponent?.status === Component.Ready
        if (App.profiling) App.profilePlace(path)
        stack.push(ready ? detailsComponent : Qt.resolvedUrl(url), p)
    }

    // Back (the remote's, Escape): the page's own steps first, then the
    // page, then up to the bar, then Home. False: nothing left (the app
    // goes to the background).
    function back() {
        if (phase === "opening" || phase === "switching") return true
        if (avatarMenu.visible) { avatarMenu.close(); return true }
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
            stack.popCurrentItem()
            Qt.callLater(focusPage)
            return true
        }
        // A page without the bar (Settings): Back returns Home.
        if (it && it.wantsBar === false && section !== "home") {
            goSection("home")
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
        case "opening": case "switching": tv.forceActiveFocus(); return true
        case "pin": pinFlow.forceActiveFocus(); return true
        case "edit": editor.forceActiveFocus(); return true
        case "profiles": { const p = pickerLoader.item; if (p) p.focusTile(p.current); return true }
        }
        if (avatarMenu.visible) { avatarMenu.forceActiveFocus(); return true }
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
    function startApp(fromOpening) {
        phase = "app"
        topBar.shown = true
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
        topBar.shown = !sectionItem || sectionItem.wantsBar !== false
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
            Behavior on opacity { NumberAnimation { duration: Tv.move } }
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
                            item.path = key === "music" ? "pages/MusicPage.qml" : "pages/HomePage.qml"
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
            pushEnter: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tv.settle; easing.type: Easing.OutCubic }
                    NumberAnimation { property: "scale"; from: 1.03; to: 1; duration: Tv.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
                }
            }
            pushExit: Transition {
                NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Tv.move; easing.type: Easing.OutCubic }
            }
            popEnter: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tv.settle; easing.type: Easing.OutCubic }
                    NumberAnimation { property: "scale"; from: 0.98; to: 1; duration: Tv.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
                }
            }
            popExit: Transition {
                ParallelAnimation {
                    NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Tv.move; easing.type: Easing.OutCubic }
                    NumberAnimation { property: "scale"; from: 1; to: 1.03; duration: Tv.move; easing.type: Easing.OutCubic }
                }
            }
            onCurrentItemChanged: if (currentItem) Qt.callLater(tv.focusPage)
            onDepthChanged: {
                topBar.shown = depth === 0 && (!tv.sectionItem || tv.sectionItem.wantsBar !== false)
                if (App.profiling && depth === 0) App.profilePlace(tv.section)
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
            onOpenProfile: avatarMenu.show({
                kicker: tv.activeProfile.name || qsTr("Main"),
                title: qsTr("Profile"),
                options: [{ label: qsTr("Switch profile"), value: "switch", icon: "users" },
                          { label: qsTr("Settings"), value: "settings", icon: "settings" },
                          { label: qsTr("Exit"), value: "exit", icon: "log-out" }],
                onPick: (v) => {
                    if (v === "switch") tv.showProfiles(true)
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

        TvSheet { id: avatarMenu }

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
                    topBar.shown = true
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
