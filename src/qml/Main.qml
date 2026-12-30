import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import QtQuick.Window
import Scancore

ApplicationWindow {
    id: window
    // Phones: the screen's size from the start. At a computer's size the
    // first frame, drawn before Android sizes the window, showed the
    // computer layout cut off at the side.
    readonly property bool phoneOs: Qt.platform.os === "android" || Qt.platform.os === "ios"
    readonly property bool androidLaunch: Qt.platform.os === "android" && !App.tv
    // A TV: its own interface (tv/TvShell.qml) instead of the sections and bars.
    readonly property bool tvUi: App.tv
    // Development hook: the TV's opening held at this moment (ms), set by
    // SCANCORE_START's script ({"prop": "tvOpeningAt", "value": ms}).
    property real tvOpeningAt: -1
    readonly property var tvShell: tvLoader.item
    width: androidLaunch ? (App.androidLaunchSize.width > 0 ? App.androidLaunchSize.width : 360) : phoneOs ? Screen.width : 1360
    height: androidLaunch ? (App.androidLaunchSize.height > 0 ? App.androidLaunchSize.height : 640) : phoneOs ? Screen.height : 860
    minimumWidth: 360
    minimumHeight: 560
    // On Windows main.cpp shows it once its first frame is ready, so it does
    // not open white.
    visible: Qt.platform.os !== "windows"
    title: "SCANCORE"
    // Android: the window reaches under the status and navigation bars (the
    // pages pad by SafeArea). Qt 6.12 no longer does this by itself, which
    // left the Android theme's dark grey in the bars over a light theme.
    flags: Qt.platform.os === "android" ? Qt.Window | Qt.ExpandedClientAreaHint : Qt.Window
    // The strip along the bottom that is the system's: the line for going
    // Home (phones; the pages run on under it), three buttons, a keyboard.
    readonly property real systemStrip: contentItem.parent?.SafeArea.margins.bottom ?? 0
    readonly property real underLine: (tabBar.visible || sidebarShown) && systemStrip <= 36 ? systemStrip : 0
    // The room the phone's floating bar takes above that strip.
    readonly property real barRoom: tabBar.visible ? (tabBar.item?.clearance ?? 0) : 0
    // Clear only when the window has an alpha channel to show through.
    color: Customize.translucentWindow ? "transparent" : Theme.base
    font.family: Theme.fontSans
    // The default background and palette come from the platform theme (GTK,
    // KDE), which would tint the app with the system's colours. The custom
    // theme may add a picture here.
    background: WindowBackdrop {
        id: windowPicture
        Component.onCompleted: GlassScene.picture = windowPicture
        playing: !window.immersiveOpen && window.visibility !== Window.Minimized && window.visibility !== Window.Hidden
    }
    palette {
        window: Theme.base
        windowText: Theme.text
        base: Theme.surface
        alternateBase: Theme.surface2
        text: Theme.text
        button: Theme.surface2
        buttonText: Theme.text
        brightText: Theme.text
        highlight: Theme.accent
        highlightedText: Theme.accentInk
        placeholderText: Theme.textFaint
        toolTipBase: Theme.surface3
        toolTipText: Theme.text
        link: Theme.accent
        mid: Theme.surface3
        dark: Theme.base
        light: Theme.surface3
    }

    readonly property bool immersiveOpen: immersive.depth > 0
    // This page stays under the reader or player until that is all there
    // (on a TV it comes in with this page's picture and logo).
    property bool underPlayer: false
    onImmersiveOpenChanged: { if (immersiveOpen && !Motion.reduced) coverSoon.restart(); else { coverSoon.stop(); underPlayer = immersiveOpen } }
    Timer { id: coverSoon; interval: 1500; onTriggered: window.underPlayer = window.immersiveOpen }
    Connections {
        target: immersive
        function onArrivingChanged() { if (!immersive.arriving && window.immersiveOpen) { coverSoon.stop(); window.underPlayer = true } }
    }
    // Keep retained tabs at their last size while the Android player rotates.
    // The immersive stack still follows the real window and cutout insets.
    readonly property bool holdShellLayout: immersiveOpen && immersive.currentItem?.holdShellLayout === true
    property var heldLayout: null
    onHoldShellLayoutChanged: heldLayout = holdShellLayout
        ? { width: shellBounds.width, height: shellBounds.height, compact: window.width < 720 }
        : null

    // Settings → Interface: how navigation sits on wide windows. Phones
    // always use the bottom tabs; the Retro mode has its app bar everywhere.
    readonly property string navStyle: Theme.retro ? "retro" : Theme.compact ? "tabs"
        : ["sidebar", "floating", "rail", "dock"].indexOf(App.settings.navStyle) >= 0 ? App.settings.navStyle : "sidebar"
    readonly property string navSide: navStyle === "dock" ? (App.settings.dockSide === "top" ? "top" : "bottom")
        : App.settings.navSide === "right" ? "right" : "left"
    readonly property bool sidebarShown: !tvUi && (navStyle === "sidebar" || navStyle === "floating" || navStyle === "rail")
    readonly property int navInset: navStyle === "floating" ? 10 : 0

    // A .sct theme dropped on the window, or opened from Settings.
    property var themeTask: null
    property url pendingTheme
    function importTheme(url) {
        themeTask = Customize.importTheme(url)
    }
    Connections {
        target: window.themeTask
        function onFinished(theme) { Router.applyTheme(theme) }
        function onFailed(error) { shell.toast(error, "error") }
    }


    // Status bar icons for the screen under them: a reader or the player
    // covers the window and may say (systemBarsDark), else they are dark
    // screens; otherwise the app's theme decides, not the phone's mode.
    readonly property bool darkBars: {
        const page = immersive.currentItem
        if (immersive.depth > 0 && page) return page.systemBarsDark !== undefined ? page.systemBarsDark === true : true
        // (A page whose picture is under them says so.)
        return Theme.dark || shell.stackFor(Router.section)?.currentItem?.topDark === true
    }
    onDarkBarsChanged: App.setBarIcons(darkBars)

    // ------------------------------------------------------------ keyboard
    // Android does not pan the window for the keyboard (adjustNothing, see
    // Keyboard): a field it would cover is lifted just enough, the window
    // with it, unless an item above the field keeps clear by itself
    // (keyboardAware: true) or the field already shows.
    property real keyboardLift: 0
    Behavior on keyboardLift { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(220); easing.type: Easing.OutCubic } }
    Translate { id: keyboardShift; y: -window.keyboardLift }
    function measureKeyboardLift() {
        if (Qt.platform.os !== "android" || !Keyboard.up) return 0
        const item = window.activeFocusItem
        if (!item || item.cursorRectangle === undefined) return 0
        for (let p = item; p; p = p.parent)
            if (p.keyboardAware === true) return 0
        const root = window.contentItem.parent
        const top = item.mapToItem(root, 0, 0).y
        const cursor = item.cursorRectangle
        const bottom = top + Math.min(item.height, cursor.y + cursor.height + 12)
        return Math.max(0, Math.min(bottom + 12 - Keyboard.top, top - root.SafeArea.margins.top - 8,
                                    App.keyboardRect.height / Keyboard.ratio))
    }
    // Measured once whatever moves for the keyboard (dialogs) has moved.
    Timer { id: keyboardMeasure; interval: 80; onTriggered: window.keyboardLift = window.measureKeyboardLift() }
    Connections {
        target: App
        function onKeyboardChanged() { keyboardMeasure.restart() }
        function onBackSwiped(state, progress, fromRight) { shell.backSwiped(state, progress, fromRight) }
    }
    onActiveFocusItemChanged: keyboardMeasure.restart()

    Component.onCompleted: {
        if (Qt.platform.os === "android") window.contentItem.parent.transform = [keyboardShift]
        App.setBarIcons(darkBars)
        Theme.compact = Qt.binding(() => window.heldLayout?.compact ?? (window.width < 720))
        Theme.pairs = Qt.binding(() => !App.mobile || Math.min(Screen.width, Screen.height) >= 580)
        Router.shell = shell
        const start = App.startAction
        if (start.size) {
            window.width = start.size[0]
            window.height = start.size[1]
            // "fixed": true keeps that size where a compositor would fill
            // its screen (test runs under cage).
            if (start.fixed) {
                window.minimumWidth = window.maximumWidth = start.size[0]
                window.minimumHeight = window.maximumHeight = start.size[1]
            }
        }
        if (start.screenshot) screenshotTimer.start()
        // The page chosen in Settings → Interface → Start.
        const kept = (phoneOs || start.place) && !App.tv && !start.open && !start.push && !Lock.enabled && App.settings.onboarded === true ? App.keptPlace() : {}
        const first = start.section || App.settings.startSection
        if (kept.section) shell.goBackTo(kept)
        else if (first && first !== "home") shell.goSection(first)
        // A non-page action (such as Notifications) still needs a page underneath.
        if (shell.section === "home") shell.visited = { home: true }
        const rescue = App.takeRescue()
        if (rescue.kept)
            Router.toast(rescue.titles ? qsTr("Your library file was damaged. It is repaired, with %1 titles.").arg(rescue.titles)
                                       : qsTr("Your library file was damaged and could not be read."), rescue.titles ? "info" : "error", { life: 15000 })
        if (start.siteCheck) Qt.callLater(() => Router.openSiteCheck(start.siteCheck))
        if (start.toasts) for (const t of start.toasts) shell.toast(t.message, t.kind)
        // {"notify": {title, body, delay}}: one in the notification area and
        // the system's (after `delay` ms, e.g. once the app is in the
        // background).
        if (start.notify) notifyHook.start()
        if (start.palette) Qt.callLater(() => commandPalette.open())
        // {"retroBar": "open" | "more"}: the Retro app bar opened, or its
        // button held.
        if (start.retroBar === "open" && retroBar.item) retroBar.item.expanded = true
        if (start.retroBar === "more" && retroBar.item) retroBar.item.moreOpen = true
        if (start.shortcuts) Qt.callLater(() => shortcutsSheet.open())
        if (start.push) Qt.callLater(() => shell.push(start.push.path, start.push.props || {}))
        // {"probe": url}: a test object over the window, made here so it
        // outlives any page (tests/app).
        if (start.probe) Qt.callLater(() => {
            const probe = Qt.createComponent(start.probe)
            if (probe.status === Component.Ready) probe.createObject(window.contentItem)
            else console.warn("probe:", probe.errorString())
        })
        if (start.open) Qt.callLater(() => {
            if (start.autoResume) shell.resume(start.open)
            else Router.openSeries(start.open, null)
        })
    }

    Connections {
        target: Qt.application
        enabled: (window.phoneOs || !!App.startAction.place) && !App.tv
        function onStateChanged() { if (Qt.application.state !== Qt.ApplicationActive && App.settings.onboarded === true) shell.keepPlace() }
    }

    Connections {
        target: Library
        function onUpdatesFound(count, titles) {
            shell.toast(count === 1 ? qsTr("1 new chapter in your library") : qsTr("%1 new chapters in your library").arg(count), "success")
        }
    }
    Connections {
        target: Downloads
        function onStorageNotice(message) { shell.toast(message) }
        function onFinished(title) { shell.toast(qsTr("Downloaded ") + title, "success") }
    }
    Connections {
        target: KeptSongs
        function onSettled(kept, failed, reason) {
            if (kept) shell.toast(kept === 1 ? qsTr("Song downloaded") : qsTr("%1 songs downloaded").arg(kept), "success")
            if (failed) shell.toast(failed === 1 ? reason : qsTr("%1 songs couldn't be downloaded").arg(failed), "error")
        }
    }
    // A crash last time: the report, to send.
    // Made only when there is a report to show.
    Loader {
        id: crashPrompt
        active: false
        sourceComponent: CrashReportsDialog {}
        function showLatest() {
            if (App.unseenCrashReports().length === 0) return
            active = true
            item.showLatest()
        }
    }
    Timer { running: true; interval: 2500; onTriggered: crashPrompt.showLatest() }

    // A watch party joined from elsewhere: its anime opens once the host's
    // state arrives; when the host moves to another anime, a toast offers it.
    Connections {
        target: Party
        property string opened: ""
        function onStateReceived() {
            const s = Party.state
            if (!Party.active || Party.hosting || !s.anime || Party.watching === s.anime.anilistId) return
            const key = Party.code + ":" + s.anime.anilistId
            if (key === opened) return
            const first = !opened.startsWith(Party.code + ":")
            opened = key
            if (first) Router.openPartyAnime(s)
            else shell.toast(qsTr("The host moved on to %1").arg(s.anime.title), "info", { label: qsTr("Open"), run: () => Router.openPartyAnime(Party.state) })
        }
    }

    // Another of the account's apps sent where it is (Continue on…).
    Connections {
        target: Live
        function onHandoffReceived(entry, from) {
            shell.toast(qsTr("From %1: %2, %3").arg(from.name).arg(entry.title).arg(Router.unitText(entry.unitTitle)), "info",
                        { label: qsTr("Continue"), run: () => shell.resume(entry) })
            // Sent on purpose from the other device: bring this one forward.
            if (!window.visible) window.show()
            window.raise()
            window.requestActivate()
        }
    }
    // A file or link given on the command line or by a second launch.
    Connections {
        target: App
        function onOpenRequested(target) {
            if (Router.takeProfileLink(target)) return
            const lower = String(target).toLowerCase()
            // The home-screen widget's rows: that series, where it was left.
            if (lower.startsWith("scancore://continue/")) {
                shell.resumeSeries(decodeURIComponent(String(target).slice("scancore://continue/".length)))
                return
            }
            // A notification: the series with new chapters, or all of them.
            if (lower.startsWith("scancore://series/")) {
                const row = Library.seriesRow(decodeURIComponent(String(target).slice("scancore://series/".length)))
                if (row && row.id) Router.openSeries(row, null)
                return
            }
            // A show by its AniList number, from another device's remote.
            const show = /^scancore:\/\/anime\/(\d+)$/.exec(lower)
            if (show) {
                Router.openSeries({ media: "anime", anilistId: Number(show[1]) }, null)
                return
            }
            if (/^scancore:\/\/friends\/?$/.test(lower)) {
                Router.openFriends()
                return
            }
            if (/^scancore:\/\/updates\/?$/.test(lower)) {
                Router.openUpdates()
                return
            }
            if (lower.endsWith(".sct")) {
                window.pendingTheme = target
                themeConfirm.open()
            } else if (/\.(cbz|zip|cbr|rar|cb7|7z|cbt|pdf|epub|fb2|mobi|azw|azw3|prc)$/.test(lower) || Router.videoFile.test(lower)) {
                Router.openFile(target)
            } else if (lower.startsWith("scancore://setup")) {
                // A shared setup: its repositories and extensions.
                Router.addRepository(target)
            } else if (/^[a-z]+:\/\//.test(lower) && !/^https?:/.test(lower) && Extensions.repositoryLink(target).url) {
                // A one-tap "add repository" link from a repository's page.
                Router.addRepository(target)
            }
        }
        // An extension's request is waiting for a check only the reader can pass.
        function onBrowserCheckWanted(url) { Router.openSiteCheck(url) }
        // A browser check has been left; pages waiting on it load again.
        function onSiteChecked(url) {
            if (Trackers.signsInTo(url)) return
            shell.toast(qsTr("Browser check done for %1").arg(url.replace(/^https?:\/\//, "").replace(/\/.*$/, "")), "success")
        }
    }

    // Extensions that were installing in the background (adding a repository).
    Connections {
        target: Extensions
        function onSetupOfferChanged() {
            if (window.tvUi) {
                tvSetup.item?.schedule()
                return
            }
            const offer = Extensions.setupOffer()
            const packages = Array.from(offer.packages || []), count = packages.length
            // Said once for each extension.
            const told = String(App.settings.setupOfferToasted || "").split("\n")
            if (count === 0 || !(offer.devices || []).length || packages.every(id => told.indexOf(id) >= 0)) return
            App.setSetting("setupOfferToasted", packages.join("\n"))
            shell.toast(count === 1 ? qsTr("1 extension from your other devices is not here") : qsTr("%1 extensions from your other devices are not here").arg(count),
                        "info", { label: qsTr("Review"), run: () => Router.openExtensionSetup(Extensions.setupOffer(), "account") })
        }
        function onInstallsFinished(installed, failed, firstError) {
            if (installed > 0)
                shell.toast(installed === 1 ? qsTr("1 extension installed") : qsTr("%1 extensions installed").arg(installed), "success")
            if (failed > 0)
                shell.toast(failed === 1 ? firstError : qsTr("%1 extensions could not be installed: %2").arg(failed).arg(firstError), "error")
        }
    }

    // On Android a Back that nothing else took can arrive as a close request.
    onClosing: (close) => {
        if (!App.mobile) {
            if (App.settings.closeToTray === true) {
                close.accepted = false
                window.hide()
            } else {
                // Closing only hides a window (it is not destroyed), and the
                // app does not quit with its last window (for the tray): quit.
                Qt.quit()
            }
            return
        }
        close.accepted = false
        shell.systemBack()
    }

    // ------------------------------------------------------------------ shell

    QtObject {
        id: shell
        property string section: "home"
        // The section on screen: the one asked for, at once. Until its page is
        // built and has been drawn a first time, its outline stands in.
        property string displayedSection: "home"
        onDisplayedSectionChanged: if (window.phoneOs) App.restSoon()
        property string previousSection: ""
        // Sections whose page is ready to be shown.
        property var drawn: ({})
        function setDrawn(key) { const d = Object.assign({}, drawn); d[key] = true; drawn = d }
        // Phones: a section left for a while is let go (its page, covers and
        // all) and made again when it is next opened, where it was. A page
        // says when it may: `inUse` false (nothing searched, picked or
        // edited), with `scroller` and the properties it `keeps`. Pages that
        // say nothing, and sections with a page opened over theirs, stay.
        property var letGo: ({})
        function release(loader) {
            const stack = loader.item
            const page = stack && stack.depth === 1 && !stack.busy ? stack.currentItem : null
            if (!page || page.inUse !== false) return
            const view = page.scroller || null
            letGo[loader.key] = { y: view ? view.contentY - view.originY : 0, props: page.gather ? [["inner", page.gather()]] : Array.from(page.keeps || []).map(name => [name, page[name]]) }
            const v = Object.assign({}, visited)
            delete v[loader.key]
            visited = v
            App.tidySoon()
        }
        // Phones: what is open, kept as SCANCORE leaves the screen, and
        // opened again when the system closed it there (App.keptPlace):
        // the section, the pages over it, how far down each was, and the
        // reader or player (an episode comes back paused).
        property var trail: []
        property var backTo: null
        // Only plain values can be kept (no pages, no functions).
        function plain(value, deep) {
            if (typeof value === "function") return false
            if (value === null || value === undefined || typeof value !== "object") return true
            return deep < 7 && Object.keys(value).every(k => plain(value[k], deep + 1))
        }
        function keepPlace() {
            const stack = stackFor(section), first = stack && stack.depth ? stack.get(0) : null
            const down = page => page && page.scroller ? Math.round(page.scroller.contentY - page.scroller.originY) : 0
            const keeps = !first ? [] : first.gather ? [["inner", first.gather()]] : Array.from(first.keeps || []).map(name => [name, first[name]])
            const pages = []
            for (let i = 1; stack && i < stack.depth; ++i) {
                const page = stack.get(i, StackView.DontLoad), way = trail.find(t => t.page === page)
                if (!way) break
                const props = Object.assign({}, way.props)
                delete props.autoResume
                delete props.startKey
                delete props.autoWatch
                pages.push({ path: way.path, props: props, y: down(page) })
            }
            const open = immersive.depth > 0 ? immersive.currentItem : null, top = pages[pages.length - 1]
            const reading = open && (open.series || open.media) ? (open.series && open.series.id ? open.series : null) : null
            App.keepPlace({ section: section, y: down(first), keeps: plain(keeps, 0) ? keeps : [], pages: pages,
                            reading: reading && plain(reading, 0) ? { over: !!top && /Details\.qml$/.test(top.path), entry: reading } : null })
        }
        function goBackTo(kept) {
            if (stackFor(kept.section) === undefined && kept.section !== "home") return
            letGo[kept.section] = { y: Number(kept.y) || 0, props: Array.from(kept.keeps || []) }
            if (kept.section !== section) goSection(kept.section)
            else visited = { [section]: true }
            Qt.callLater(() => {
                const stack = stackFor(section), pages = Array.from(kept.pages || []), reading = kept.reading
                if (!stack || !stack.depth) return
                pages.forEach((p, i) => {
                    const props = Object.assign({}, p.props)
                    if (reading && reading.over && i === pages.length - 1) {
                        props[/ShowDetails/.test(p.path) ? "autoWatch" : "autoResume"] = true
                        holdNext(reading.entry)
                    }
                    const page = stack.push(Qt.resolvedUrl(p.path), props, StackView.Immediate)
                    trail = trail.concat([{ page: page, path: p.path, props: p.props }])
                    if (p.y > 0 && i === pages.length - 1) backTo = { page: page, y: p.y }
                })
                if (reading && !reading.over) { holdNext(reading.entry); resume(reading.entry) }
            })
        }
        function holdNext(entry) { if (entry.media === "anime") Router.holdPlayback = true }
        // Down to where it was, once the page has that much on it.
        property FrameAnimation backDown: FrameAnimation {
            running: shell.backTo !== null
            onTriggered: {
                const to = shell.backTo, view = to.page ? to.page.scroller : null
                if (!view || elapsedTime > 4 || view.moving) { shell.backTo = null; return }
                if (view.contentHeight < to.y + view.height) return
                // (A title's page goes back to its top until it was moved.)
                if (view.touched === false && to.y > 0) view.touched = true
                view.contentY = view.originY + to.y
                shell.backTo = null
            }
        }
        // What it was let go with, given back as soon as it is made again.
        // Returns how far down it was.
        function giveBack(loader) {
            const kept = letGo[loader.key]
            if (!kept) return 0
            delete letGo[loader.key]
            const page = loader.item.currentItem
            for (const [name, value] of kept.props) page[name] = value
            return kept.y
        }
        // Phones: the sections stand side by side and slide with the tab
        // bar's pill, both at full strength. Fading one out before the next
        // dipped the screen to black, which flashed in the dark themes.
        // Wide windows change at once.
        property real turnAt: 1
        property int turnWay: 0
        property real turnFrom: 0
        readonly property string turnStyle: Motion.reduced || Motion.motionIntensity === "off" ? "none" : Motion.transitionStyle
        readonly property real leavingX: turnStyle === "slide" ? turnFrom + (-turnWay * content.width - turnFrom) * turnAt : 0
        readonly property real arrivingX: turnStyle === "slide" ? (turnWay === 0 ? 0 : leavingX + turnWay * content.width) : 0
        property NumberAnimation turning: NumberAnimation {
            target: shell
            property: "turnAt"
            from: 0
            to: 1
            duration: shell.turnStyle === "fade" || shell.turnStyle === "minimal" ? Motion.normal : Motion.turn
            easing.type: Easing.BezierSpline
            easing.bezierCurve: shell.turnStyle === "slide" ? Motion.smoothLiquid : Motion.smoothSettle
        }
        function turnTo(name) {
            const order = sectionRepeater.model
            // Another tab before the last turn ended: on from where it is.
            const at = turning.running && turnStyle === "slide" ? arrivingX : 0
            turning.stop()
            const animates = Theme.compact && turnStyle !== "none" && content.width > 0
            turnWay = animates && (turnStyle === "slide" || turnStyle === "minimal")
                ? (order.indexOf(name) > order.indexOf(displayedSection) ? 1 : -1) : 0
            turnFrom = at
            previousSection = displayedSection
            displayedSection = name
            turnAt = animates ? 0 : 1
            if (animates) turning.start()
        }

        property string failedSection: ""
        // Wait for the actual start route before instantiating a section.
        property var visited: ({})
        // Pages over the current section's first one (Retro's back button).
        readonly property int depth: {
            App.dependOn(section, visited)
            const stack = stackFor(section)
            return stack ? stack.depth : 1
        }
        // The page in front (readers and the player are over these), and
        // whether what it goes on with (its `carriesOn`) is in the bar.
        readonly property Item front: {
            App.dependOn(section, visited)
            return stackFor(section)?.currentItem ?? null
        }
        readonly property bool barCarries: tabBar.visible
        // What the song playing takes from the foot of the pages.
        readonly property real playerRoom: miniPlayer.visible ? miniPlayer.height + 10 : 0
        // After the first page is up, the others are built over several
        // frames instead of in one go, so a first visit (and the press that
        // led there) never freezes the window; slow phones gain most.
        property bool settled: false

        function stackFor(name) {
            for (let i = 0; i < sectionRepeater.count; ++i) {
                const loader = sectionRepeater.itemAt(i)
                if (loader && loader.key === name) return loader.item?.initialLoading ? null : loader.item
            }
            return null
        }

        function goSection(name) {
            if (hero && hero.active) hero.finish()
            dismissMenus()
            // Not a page: the notification area opens over the current one.
            if (name === "notifications") {
                notificationsPanel.open()
                return
            }
            if (immersive.depth > 0) immersive.clear()
            if (window.tvUi) { if (window.tvShell) window.tvShell.goSection(name); return }
            if (!sectionRepeater.model.includes(name)) return
            if (name === failedSection) {
                failedSection = ""
                return
            }
            if (name === section) {
                const stack = stackFor(name)
                if (stack && stack.depth > 1) stack.pop(null)
                return
            }
            // A new object so bindings on `visited` see the change.
            const v = Object.assign({}, visited)
            if (failedSection) delete v[failedSection]
            v[name] = true
            visited = v
            section = name
            failedSection = ""
            if (displayedSection !== name) turnTo(name)
            if (App.profiling) App.profilePlace(name)
            Router.section = name
        }

        function push(path, props, fromCover, coverSource, growFrom) {
            dismissMenus()
            if (immersive.depth > 0) immersive.clear()
            if (window.tvUi) { if (window.tvShell) window.tvShell.push(path, props); return }
            const stack = stackFor(section)
            if (!stack) return
            if (fromCover && coverSource) hero.launch(fromCover, coverSource)
            else if (hero.active) hero.finish()
            flights = flights.filter(f => f.page)
            pendingFlight = fromCover && coverSource ? { page: null, card: fromCover, source: String(coverSource), cover: null } : null
            // From a control (a Settings category): the page grows out of it.
            if (growFrom && stack.pushFrom) stack.pushFrom(growFrom, Qt.resolvedUrl(path), props)
            else stack.push(Qt.resolvedUrl(path), props)
            if (window.phoneOs || App.startAction.place) {
                const open = []
                for (let i = 1; i < stack.depth; ++i) open.push(stack.get(i, StackView.DontLoad))
                trail = trail.filter(t => t.page && open.indexOf(t.page) >= 0)
                if (plain(props || {}, 0)) trail = trail.concat([{ page: stack.currentItem, path: path, props: props || {} }])
            }
            if (pendingFlight && stack.currentItem) {
                pendingFlight.page = stack.currentItem
                flights = flights.concat([pendingFlight])
            }
            pendingFlight = null
            if (App.profiling) App.profilePlace(path)
        }
        // The cards whose covers flew into the pages open now: Back flies them
        // home again when they are still on screen.
        readonly property bool flying: hero.active
        // How far a page can go up under a phone's status bar.
        readonly property real topInset: content.overTop
        // How much of a page is under a phone's line for going Home.
        readonly property real bottomInset: window.underLine
        property var flights: []
        property var pendingFlight: null
        function flyBack(stack) {
            const page = stack.currentItem
            const flight = flights.find(f => f.page === page)
            if (!flight) return () => {}
            flights = flights.filter(f => f !== flight)
            const cover = hero.goingTo(flight.cover)
            if (!cover || Motion.reduced || Theme.retro) return () => {}
            hero.launch(cover, flight.source)
            hero.backwards = true
            // Once the page behind is the one shown: a card scrolled away, or
            // one that shows another series by now, is not where it goes.
            return () => {
                const card = flight.card && String(flight.card.source) === flight.source ? hero.goingTo(flight.card) : null
                if (card) hero.land(card)
                else hero.finish()
            }
        }

        // A TV's remote, for controls that take the D-pad's keys themselves
        // (Select): the focus moves on as from anywhere else.
        function moveFocus(direction, within) { return spatialFocus.owner.move(direction, within) }
        // A reader on a TV: its controls by remote (see readerKey).
        function focusFirst(within) { return spatialFocus.owner.focusFirst(within) }
        function onControl(within) { return spatialFocus.owner.onControl(within) }
        function pressFocus() { return spatialFocus.owner.activate() }
        function showTvKeyboard() {
            if (Qt.platform.os === "android") spatialFocus.startTyping()
            else Qt.inputMethod.show()
        }
        function isStop(item) { return spatialFocus.owner.isStop(item) }
        function focusEdge(within, bottom) { return spatialFocus.owner.focusEdge(within, bottom) }
        // A page shown in `stack` (PageStack): the focus goes to it unless
        // it is on a control there already or outside the stack (the
        // sidebar); `back`, the control that opened the page after it,
        // first.
        // True when the focus is settled (false: try again, nothing there yet).
        function focusPage(stack, page, back) {
            const remote = spatialFocus.owner
            if (!remote.active) return true
            const now = remote.current
            if (now && remote.isStop(now) && !remote.lost() && (!remote.inside(now, stack) || remote.inside(now, page))) return true
            if (back && remote.isStop(back) && remote.inside(back, page)) { remote.focusOn(back); return true }
            if (stack.depth > 1) return remote.focusFirst(page)
            return remote.focusStart()
        }
        // The control the remote was on last (it opens the next page).
        function lastControl() { return spatialFocus.owner.opener }
        // A reader's key on a TV: Select brings the controls up with the
        // focus on the first; then the D-pad moves between them, Select
        // presses, Escape goes back to the page. False: the reader's own
        // keys (scrolling, turning pages, Back leaving).
        function readerKey(event, reader, showControls) {
            if (!App.tv) return false
            const select = event.key === Qt.Key_Select || event.key === Qt.Key_Enter || event.key === Qt.Key_Return
            const dirs = { [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down" }
            if (spatialFocus.onControl(reader)) {
                if (dirs[event.key] !== undefined) { spatialFocus.move(dirs[event.key], reader); return true }
                if (select) return spatialFocus.activate()
                if (event.key === Qt.Key_Escape) { reader.forceActiveFocus(); return true }
                return false
            }
            if (select && !event.isAutoRepeat) {
                showControls()
                // The controls fade in: tried until one shows.
                readerFocus.reader = reader
                readerFocus.tries = 0
                readerFocus.restart()
                return true
            }
            return false
        }

        // Side by side: `path` with `props` beside the reader that is open.
        readonly property bool canSplit: window.width >= 1100 && immersive.depth > 0
        readonly property var splitItem: splitPane.active ? splitLoader.item : null
        function openSplit(path, props) { splitPane.open(path, props) }
        function closeSplit() { if (splitPane.page != "") splitPane.close() }
        // Which of the two readers the keys go to: the one last clicked or
        // focused (both answering the same shortcut, Qt would run neither).
        property var keyReader: null

        function openImmersive(path, props) {
            dismissMenus()
            const player = path === "pages/WatchPage.qml" && window.tvShell ? window.tvShell.playerComponent : null
            immersive.push(player && player.status === Component.Ready ? player : Qt.resolvedUrl(path), props)
            if (App.profiling) App.profilePlace(path)
        }

        // Closes the reader or player, or pops the current page. Returns
        // false when there is nothing to go back to.
        function back() {
            if (peeked?.peeking) {
                const stack = peeked, landing = flyBack(stack)
                peeked = null
                stack.peekEnd(true)
                landing()
                return true
            }
            if (hero.active) hero.finish()
            if (dismissMenus()) return true
            if (tabBar.item?.searching) { tabBar.item.closeSearch(); return true }
            if (tabBar.item?.playerOpen) { tabBar.item.closePlayer(); return true }
            if (immersive.depth > 0) {
                // pop() never removes a stack's last item, and a reader is
                // always alone in this one.
                immersive.popCurrentItem()
                return true
            }
            if (window.tvUi) return window.tvShell ? window.tvShell.back() : false
            if (failedSection && previousSection && previousSection !== failedSection) {
                goSection(previousSection)
                return true
            }
            const stack = stackFor(section)
            if (stack?.currentItem?.searchBack?.()) return true
            // What the page has open first (picking, finding in its list).
            if (stack?.currentItem?.stepBack?.()) return true
            if (section === "music" && stack?.currentItem?.musicBack?.()) return true
            if (stack && stack.depth > 1) {
                const landing = flyBack(stack)
                if (stack.goBack) stack.goBack()
                else stack.pop()
                landing()
                return true
            }
            // Retro: every section leads back to the hub.
            if (Theme.retro && section !== "home") {
                goSection("home")
                return true
            }
            return false
        }

        // A back swipe (Android's own, iPhone's from BackEdge): the page under
        // the finger moves with it when Back would leave it. Anything Back
        // closes first (a menu, the search, a reader's own steps) only hears
        // of it when it is let go.
        property var peeked: null
        // (The overlay itself can count as visible with nothing in it.)
        function popupOpen() {
            return Array.from(window.Overlay.overlay?.children || []).some(c => c.visible && c.opacity > 0 && c.width > 0 && c.children.length > 0)
        }
        // A page of its own that no tab leads to (Settings, History).
        readonly property bool offTabs: section !== "home" && tabBar.visible && tabBar.item?.currentIndex === -1
        // Whether Back leads anywhere from here (iPhone's edge swipe asks).
        function backLeads() {
            if (window.tvUi) return false
            if (immersive.depth > 0) return immersive.currentItem?.keepsEdge !== true
            if (onboarding.item || tabBar.item?.searching || tabBar.item?.playerOpen || (failedSection && previousSection)) return true
            const stack = stackFor(section)
            return (stack?.depth ?? 1) > 1 || stack?.currentItem?.holdsBack === true || offTabs || (Theme.retro && section !== "home")
        }
        function backSwiped(state, progress, fromRight) {
            if (state === 0) {
                peeked = null
                const stack = stackFor(section)
                if (immersive.depth > 0 || window.tvUi || onboarding.item || tabBar.item?.searching || tabBar.item?.playerOpen
                    || popupOpen() || failedSection || !stack?.canPeek
                    || stack.currentItem.searchBack || stack.currentItem.musicBack || stack.currentItem.holdsBack === true) return
                if (hero.active) hero.finish()
                if (stack.peekStart(fromRight)) peeked = stack
            } else if (peeked && state === 1) {
                peeked.peekAt = progress
            } else if (peeked && state === 2) {
                peeked.peekEnd(false)
                peeked = null
            }
            // (Let go: the Back key follows, and back() below ends it.)
        }

        // Back from the system (Android Back, Alt+Left): go back, and on
        // Android then return to Home and finally send the app to the
        // background, as Back does on an app's first screen. Android does not
        // close an app's last window.
        function systemBack() {
            if (tvSetup.item?.visible) { tvSetup.item.dismiss(); return }
            if (spatialFocus.typing) { remoteKeys.active = false; return }
            // The welcome: its previous step. On its first step, Back closes
            // it when Settings showed it again, or, on the first run, sends
            // SCANCORE to the background as on any first screen (nothing
            // behind it moves).
            if (onboarding.item) {
                if (!onboarding.item.back()) {
                    if (App.settings.onboarded === true) onboarding.item.finish()
                    else if (App.platform === "android") App.moveToBackground()
                }
                return
            }
            // A reader or the player may have its own steps first (the
            // player: its panel, then full screen).
            const page = immersive.currentItem
            if (immersive.depth > 0 && page && typeof page.handleBack === "function" && page.handleBack()) return
            if (back()) return
            if (App.platform === "ios" && offTabs) { goSection("home"); return }
            if (App.platform !== "android") return
            if (window.tvUi) { App.moveToBackground(); return }
            // A TV (as its own apps do): Back first takes the focus to the
            // sidebar's current section, and leaves only from there (Back
            // was pressed to get out of a row and SCANCORE went away).
            const remote = spatialFocus.owner
            if (App.tv && remote.active && sidebar.visible && sidebar.currentButton && remote.current !== sidebar.currentButton) {
                remote.focusOn(sidebar.currentButton)
                return
            }
            if (section !== "home") goSection("home")
            else App.moveToBackground()
        }

        readonly property var playlists: playlistPicker
        readonly property var soundSheet: soundPanel
        function addRepository(link) { repositorySheet.start(link) }
        function openExtensionSetup(offer, from) { if (window.tvUi) tvSetup.item.review(offer); else setupSheet.start(offer, from) }
        function toast(message, kind, action) { toasts.show(message, kind, action) }

        function land(target) {
            const page = stackFor(section)?.currentItem
            const flight = flights.find(f => f.page === page)
            if (flight) flight.cover = target
            if (!hero.backwards) hero.land(target)
        }

        // A series by its id where it was left (the widget): the entry
        // from Continue, else its page.
        property var resumeTask: null
        function resumeSeries(id) {
            const task = Library.continueItems("", 40)
            resumeTask = task
            task.finished.connect((list) => {
                const entry = Array.from(list).find(e => e.id === id)
                if (entry) { resume(entry); return }
                const row = Library.seriesRow(id)
                if (row && row.sourceUrl) Router.openSeries(row, null)
            })
        }
        // `unit`: that chapter or episode (its key) rather than the place kept.
        function resume(entry, unit) {
            const start = { summary: entry, autoResume: true, startKey: unit || "" }, props = Object.assign({ url: entry.sourceUrl || "" }, start)
            if (entry.media === "anime" && Router.extensionAnime(entry.source)) {
                push("pages/AnimeDetails.qml", Object.assign({ sourceUrl: entry.sourceUrl || "" }, start))
            } else if (entry.media === "anime") {
                push("pages/AnimeDetails.qml", Object.assign({ anilistId: Router.anilistIdOf(entry) }, start))
            } else if (entry.media === "novel") {
                push("pages/NovelDetails.qml", props)
            } else {
                push("pages/ComicDetails.qml", props)
            }
        }

        function seriesMenu(item, anchor, x, y) { seriesActions.show(item, anchor, x, y) }
        function listMenu(ids, media, anchor, x, y, more, done) { listActions.show(ids, media, anchor, x, y, more, done) }
        function dismissMenus() {
            const lists = listActions.dismiss()
            return seriesActions.dismiss() || lists
        }

        function showPeople(kind, readers) { socialSheets.get()?.people(kind, readers) }
        function recommend(item) { socialSheets.get()?.recommend(item) }
        function showCharacter(who, from) { socialSheets.get()?.character(who, from) }
        function readFrom(item) { socialSheets.get()?.readFrom(item) }

        // `bar`: the search bar it was opened from (Glass extends it into
        // the palette); none for Ctrl+K.
        function openPalette(bar) { commandPalette.openFrom(bar || null) }
        function closePalette() { commandPalette.close() }

        function openShortcuts() { shortcutsSheet.open() }
        function openTvRemote(device, link) { tvRemote.get()?.show(device, link) }

        function showWelcome() {
            onboarding.active = true
            // What the look step shows, and where the welcome ends.
            if (!window.tvUi) Router.go("home")
        }
    }

    Item {
        id: shellBounds
        anchors.fill: parent
        // The parent's safe area, so these margins do not feed back into it.
        anchors.topMargin: parent.SafeArea.margins.top
        anchors.bottomMargin: parent.SafeArea.margins.bottom
        // Phones on their side: clear of a punch hole or notch at the side
        // (the window draws into the cutout, Screen.java).
        anchors.leftMargin: parent.SafeArea.margins.left
        anchors.rightMargin: parent.SafeArea.margins.right
    }

    // A focus scope that holds focus whenever no reader is open, so Escape
    // from any page (or from nowhere in particular) reaches it.
    FocusScope {
        id: shellView
        x: shellBounds.x
        y: shellBounds.y
        width: window.heldLayout?.width ?? shellBounds.width
        height: window.heldLayout?.height ?? shellBounds.height
        focus: true
        enabled: !window.immersiveOpen
        opacity: window.underPlayer ? 0 : 1
        scale: window.immersiveOpen && !App.tv ? 0.985 : 1
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Motion.normal } }
        Behavior on scale { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
        // Disabling drops focus; take it back when the reader closes.
        onEnabledChanged: if (enabled) forceActiveFocus()
        Keys.onEscapePressed: (event) => event.accepted = shell.back()
        // A TV's remote: the D-pad between controls, Select presses.
        Keys.onPressed: (event) => {
            if (!App.tv) return
            const dirs = { [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down" }
            if (dirs[event.key] !== undefined) event.accepted = spatialFocus.move(dirs[event.key])
            else if (event.key === Qt.Key_Select || event.key === Qt.Key_Enter || event.key === Qt.Key_Return)
                event.accepted = spatialFocus.activate()
        }

        Shadow {
            target: sidebar
            visible: sidebar.visible && sidebar.floating && !Theme.glass
            lift: 0.5
        }
        // Its colour goes on to the window's edges, past a phone's cutout and
        // the system's bars.
        Rectangle {
            id: sidebarEdges
            visible: sidebar.visible && !sidebar.floating && !Theme.glass && !Theme.layered
                && (above > 0 || beside > 0 || window.systemStrip > 0)
            readonly property real above: window.contentItem.y + shellView.y
            readonly property real below: window.height - above - shellView.height
            readonly property real beside: window.navSide === "right" ? window.width - window.contentItem.x - shellView.x - shellView.width
                : window.contentItem.x + shellView.x
            x: window.navSide === "right" ? sidebar.x : -beside
            y: -above
            width: sidebar.width + beside
            height: window.height
            color: Theme.sidebar
            Rectangle {
                x: window.navSide === "right" ? 0 : parent.width - 1
                width: 1
                height: parent.height
                color: Theme.border
            }
        }
        Loader {
            id: sidebar
            active: window.sidebarShown
            visible: active
            readonly property bool floating: window.navStyle === "floating"
            readonly property Item currentButton: item?.currentButton ?? null
            x: window.navSide === "right" ? parent.width - width - window.navInset : window.navInset
            y: window.navInset
            height: parent.height - 2 * window.navInset
            sourceComponent: Sidebar {
                style: window.navStyle
                side: window.navSide
                narrow: window.width < 1000
                above: floating ? 0 : Math.max(0, sidebarEdges.above)
                below: floating || window.systemStrip > 60 ? 0 : Math.max(0, sidebarEdges.below)
                beside: floating ? 0 : Math.max(0, sidebarEdges.beside)
                current: shell.section
                onNavigate: (name) => shell.goSection(name)
                onOpenPalette: (from) => commandPalette.openFrom(from || null)
            }
        }

        // Glass: the stage below, well blurred, for menus, sheets and dialogs
        // (rendered only while one is open).
        Loader {
        anchors.fill: parent
        anchors.topMargin: -glassStage.overTop
        anchors.bottomMargin: -glassStage.overBottom
        visible: false
        active: Theme.glass
        sourceComponent: MultiEffect {
            id: glassFrost
            source: Theme.glass && GlassScene.frostUsers > 0 ? GlassScene.over || glassStage : null
            layer.enabled: Theme.glass && GlassScene.frostUsers > 0
            layer.textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio / 2), Math.ceil(height * Screen.devicePixelRatio / 2))
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1
            blurMax: 48
            blurMultiplier: 0.8
            Component.onCompleted: GlassScene.frosted = glassFrost
        }
        }

        // The pages over their background. In the Glass mode this stage is
        // the backdrop every piece of glass shows (a layer), over a
        // wallpaper: the art of what was read last, softened.
        Item {
            id: glassStage
            anchors.fill: parent
            // Phones: up under the status bar as well, for the pages whose
            // picture goes there (PageStack.reaching).
            // (Qt starts the window's content under it: contentItem.y.)
            readonly property real overTop: window.contentItem.y + shellView.y
            anchors.topMargin: -overTop
            // And down to the window's edge (a keyboard does not move it).
            readonly property real overBottom: window.systemStrip <= 60 ? window.systemStrip : 0
            anchors.bottomMargin: -overBottom
            visible: !window.tvUi
            // Under the bars (the sidebar comes earlier in this scope).
            z: -1
            layer.enabled: Theme.glass
            layer.textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
            Component.onCompleted: GlassScene.backdrop = glassStage
            Rectangle { anchors.fill: parent; visible: Theme.glass || (!Theme.layered && !Customize.translucentWindow); color: Theme.base }
            GlassWallpaper {
                id: glassWall
                anchors.fill: parent
                visible: Theme.glass
                // Each section shows what was last opened of its kind.
                section: shell.section
                // Glass inside the pages shows this (it cannot show the stage it is in).
                layer.enabled: Theme.glass
                Component.onCompleted: GlassScene.wallpaper = glassWall
            }

            Item {
                id: content
                // Plain geometry, not anchors: the bars sit outside this stage.
                // Phones: the pages run on under the floating bar (and keep
                // GlassScene.clearance free at their end).
                readonly property real leftEdge: window.sidebarShown && window.navSide === "left" ? sidebar.x + sidebar.width : 0
                readonly property real rightEdge: window.sidebarShown && window.navSide === "right" ? sidebar.x : glassStage.width
                readonly property real topEdge: dock.visible && window.navSide === "top" ? dock.y + dock.height + 6 : 0
                readonly property real bottomEdge: (retroBar.visible ? retroBar.y : tabBar.visible ? shellView.height + window.underLine
                    : dock.visible && window.navSide === "bottom" ? dock.y - 6 : shellView.height + window.underLine) - readAloudBar.height
                // How much of it is under the status bar.
                readonly property real overTop: topEdge > 0 ? 0 : glassStage.overTop
                x: leftEdge
                y: topEdge + glassStage.overTop - overTop
                width: Math.max(0, rightEdge - leftEdge)
                height: Math.max(0, bottomEdge - topEdge + overTop)
                clip: true

                Repeater {
                    id: sectionRepeater
                    model: ["home", "comics", "novels", "anime", "music", "library", "history", "activity", "feed", "latest", "downloads", "settings"]
                    delegate: Loader {
                        id: sectionLoader
                        required property string modelData
                        readonly property string key: modelData
                        readonly property bool selected: shell.section === key
                        readonly property bool current: shell.displayedSection === key
                        // PageStack loads its first page separately. The loader
                        // itself can succeed even if the initial push failed.
                        readonly property bool built: status === Loader.Ready && !!item?.currentItem
                        readonly property bool drawn: shell.drawn[key] === true
                        // Its first frames lay everything out and load its pictures:
                        // drawn almost clear, so the fade in is not lost to them.
                        FrameAnimation {
                            running: sectionLoader.current && sectionLoader.built && !sectionLoader.drawn
                            onTriggered: {
                                const view = sectionLoader.item.currentItem.scroller
                                if (sectionLoader.returnTo > 0 && view) {
                                    // Back where it was, once there is that much of it.
                                    if (view.contentHeight < sectionLoader.returnTo + view.height && elapsedTime < 0.7) return
                                    if (view.touched !== undefined) view.touched = true
                                    view.contentY = view.originY + Math.min(sectionLoader.returnTo, Math.max(0, view.contentHeight - view.height))
                                    sectionLoader.returnTo = 0
                                    return
                                }
                                if (!shell.settled || Motion.reduced || currentFrame >= 3) shell.setDrawn(sectionLoader.key)
                            }
                        }
                        property real returnTo: 0
                        onBuiltChanged: {
                            if (!built) return
                            returnTo = shell.giveBack(sectionLoader)
                            if (current && !shell.settled) shell.setDrawn(key)
                        }
                        onActiveChanged: if (!active && drawn) { const d = Object.assign({}, shell.drawn); delete d[key]; shell.drawn = d }
                        function checkPage() {
                            if (selected && (status === Loader.Error || (status === Loader.Ready && !item?.initialLoading && !item?.currentItem)))
                                shell.failedSection = key
                        }
                        onSelectedChanged: if (selected) Qt.callLater(checkPage)
                        onStatusChanged: if (selected) Qt.callLater(checkPage)
                        anchors.fill: parent
                        anchors.topMargin: content.overTop
                        // Avoid constructing Home, running feeds and decoding covers
                        // behind the first-run wizard. Replaying it keeps the current stack.
                        // (Its look step shows Home as it will be.)
                        active: !window.tvUi && (App.settings.onboarded === true || !onboarding.active || onboarding.item?.showsApp === true)
                            && shell.visited[key] === true && shell.failedSection !== key
                        // The tab before this one stays, and any left for less than
                        // three minutes: people go back and forth, and making a
                        // page again takes longer than showing it.
                        // (Development hook: SCANCORE_START {"letGoAfter": ms}.)
                        Timer {
                            interval: App.startAction.letGoAfter || 180000
                            repeat: true
                            running: (window.phoneOs || App.startAction.letGoAfter > 0) && !sectionLoader.selected && !sectionLoader.current
                                     && sectionLoader.key !== shell.previousSection && sectionLoader.status === Loader.Ready
                            onTriggered: shell.release(sectionLoader)
                        }
                        // Off the screen, only the tab in front stays.
                        Connections {
                            target: Qt.application
                            enabled: window.phoneOs && !sectionLoader.selected && sectionLoader.status === Loader.Ready
                            function onStateChanged() { if (Qt.application.state !== Qt.ApplicationActive) shell.release(sectionLoader) }
                        }
                        asynchronous: shell.settled
                        enabled: selected && current && drawn
                        readonly property bool leaving: !current && shell.turnAt < 1 && key === shell.previousSection
                        visible: (current || leaving) && opacity > 0.001 && !shell.failedSection
                        readonly property real turnOpacity: {
                            if (!drawn) return current && built ? 0.004 : 0
                            if (shell.turnAt >= 1 || shell.turnStyle === "slide" || shell.turnStyle === "none") return 1
                            if (current) return Math.max(0.002, shell.turnAt)
                            return leaving ? 1 : 0
                        }
                        opacity: turnOpacity
                        z: current ? 1 : 0
                        transform: [
                            Translate {
                                x: {
                                    if (shell.turnAt >= 1 || shell.turnStyle === "none") return 0
                                    if (shell.turnStyle === "slide") return sectionLoader.current ? shell.arrivingX : sectionLoader.leaving ? shell.leavingX : 0
                                    if (shell.turnStyle === "minimal" && sectionLoader.current) return shell.turnWay * 18 * (1 - shell.turnAt)
                                    return 0
                                }
                            },
                            Scale {
                                origin.x: sectionLoader.width / 2
                                origin.y: sectionLoader.height / 2
                                xScale: shell.turnAt < 1 && shell.turnStyle === "scale"
                                    ? (sectionLoader.current ? 0.96 + 0.04 * shell.turnAt : sectionLoader.leaving ? 1 - 0.025 * shell.turnAt : 1)
                                    : 1
                                yScale: xScale
                            }
                        ]
                        // Only the first time, over its outline.
                        Behavior on opacity {
                            enabled: sectionLoader.drawn && shell.turnAt >= 1
                            NumberAnimation { duration: Motion.arrive; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.smoothSettle }
                        }

                        // Retro: Home is the hub.
                        sourceComponent: sectionLoader.key === "home" && Theme.retro ? retroHome : sectionStack
                        Component {
                            id: retroHome
                            PageStack { initial: "retro/RetroHub.qml" }
                        }
                        Component {
                            id: sectionStack
                            PageStack {
                                deferInitial: window.phoneOs && shell.settled
                                onInitialLoadingChanged: if (!initialLoading) Qt.callLater(sectionLoader.checkPage)
                                initial: {
                                    switch (sectionLoader.key) {
                                    case "home": return "pages/HomePage.qml"
                                    case "comics": return "pages/ComicsPage.qml"
                                    case "novels": return "pages/NovelsPage.qml"
                                    case "anime": return "pages/VideoSectionPage.qml"
                                    // Retro: a hub like Windows Phone's music one.
                                    case "music": return Theme.retro ? "retro/RetroMusic.qml" : "pages/MusicPage.qml"
                                    case "library": return "pages/LibraryPage.qml"
                                    case "history": return "pages/HistoryPage.qml"
                                    case "activity": return "pages/ActivityPage.qml"
                                    case "feed": return "pages/FeedPage.qml"
                                    case "latest": return "pages/LatestPage.qml"
                                    case "downloads": return "pages/DownloadsPage.qml"
                                    default: return "pages/SettingsPage.qml"
                                    }
                                }
                            }
                        }
                    }
                }
                Loader {
                    id: outline
                    anchors.fill: parent
                    anchors.topMargin: content.overTop
                    readonly property bool wanted: shell.settled && !shell.failedSection && shell.visited[shell.displayedSection] === true
                                                   && shell.drawn[shell.displayedSection] !== true
                    active: wanted || opacity > 0
                    opacity: wanted ? 1 : 0
                    // There at once (it slides in as the page); out under it.
                    Behavior on opacity { enabled: !outline.wanted; NumberAnimation { duration: Motion.arrive } }
                    transform: Translate { x: shell.arrivingX }
                    sourceComponent: SectionOutline { section: shell.displayedSection }
                }
                // Small pieces while the tab slides in, larger ones after it.
                PageBuilder {
                    active: outline.wanted
                    place: shell.displayedSection
                    slice: shell.turning.running ? 3 : 8
                }
                StateView {
                    anchors.fill: parent
                    anchors.topMargin: content.overTop
                    error: shell.failedSection ? qsTr("This section couldn’t open.") : ""
                    onRetry: shell.goSection(shell.failedSection)
                }
            }
        }
    }

    // A TV: its own interface over the shell.
    Loader {
        id: tvLoader
        parent: shellView
        anchors.fill: parent
        z: 4
        // After the welcome: its opening plays once that is done, and it
        // takes no focus from under it.
        active: window.tvUi && !onboarding.active
        asynchronous: true
        focus: active
        source: "tv/TvShell.qml"
    }

    // Wide windows with the dock style: a floating bar along the top or bottom.
    Shadow {
        parent: shellView
        target: dock
        visible: dock.visible && !Theme.glass
        lift: 0.8
        z: 2
    }
    Loader {
        id: dock
        parent: shellView
        active: !window.tvUi && window.navStyle === "dock"
        visible: active
        readonly property string side: window.navSide
        z: 3
        anchors.horizontalCenter: parent.horizontalCenter
        y: side === "top" ? 12 : parent.height - height - 12
        width: Math.min(item?.implicitWidth ?? 0, parent.width - 24)
        sourceComponent: Dock {
            side: window.navSide
            current: shell.section
            onNavigate: (name) => shell.goSection(name)
            onOpenPalette: () => commandPalette.open()
        }
    }

    // Reading aloud with the reader closed: the mini player, above the
    // navigation along the bottom.
    Loader {
        id: readAloudBar
        active: ReadAloud.active
        sourceComponent: ReadAloudBar {}
        parent: shellView
        z: 3
        // Plain positions, not anchors: the bars it sits on are reparented
        // into shellView too, and anchors to them could be resolved first.
        x: window.sidebarShown && window.navSide === "left" ? sidebar.x + sidebar.width : 0
        width: (parent ? parent.width : 0) - (window.sidebarShown ? sidebar.width + window.navInset : 0)
        y: (parent ? parent.height : 0) - height - (retroBar.visible ? retroBar.height : tabBar.visible ? window.barRoom
            : dock.visible && window.navSide === "bottom" ? dock.height + 20 : 0)
    }

    // Retro: the app bar along the bottom, on every device.
    Loader {
        id: retroBar
        parent: shellView
        active: !window.tvUi && Theme.retro
        visible: active
        z: 3
        readonly property real barHeight: item?.barHeight ?? 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        sourceComponent: RetroBar {
            section: shell.section
            canGoBack: shell.section !== "home" || shell.depth > 1
            onBack: shell.back()
        }
    }

    // Phone layout: the floating tab bar instead of the sidebar, over the
    // page (which runs on under it, GlassScene.clearance). It covers the window for
    // its search panel and the music player; only its pieces take touches.
    Loader {
        id: tabBar
        parent: shellView
        // Preserve the search field and player when a rotation changes layout.
        property bool created: false
        onLoaded: created = true
        active: requested || created
        readonly property bool requested: !window.tvUi && Theme.compact && !Theme.retro
        visible: requested
        z: 3
        anchors.fill: parent
        sourceComponent: TabBar {
            current: shell.section
            onNavigate: (name) => shell.goSection(name)
        }
    }

    // The room the phone's bar takes, and an audiobook above it.
    Binding {
        target: GlassScene
        property: "clearance"
        value: window.barRoom + window.underLine + (tabBar.visible ? shell.playerRoom : 0)
    }

    // Readers and the player cover the whole window.
    // Around a reader or the player, its own colour over the whole window:
    // the strips it keeps clear (a phone's cutout on its side, system bars)
    // showed the window's backdrop, the theme's colour or picture, beside
    // a full screen video.
    Rectangle {
        parent: window.contentItem.parent
        anchors.fill: parent
        z: 9
        readonly property Item page: immersive.depth > 0 ? immersive.currentItem : null
        visible: page !== null && page.color !== undefined && opacity > 0
        color: page && page.color !== undefined ? page.color : "transparent"
        opacity: page ? page.opacity : 0
    }
    // iPhones and iPads: Back is a swipe from the left edge, over everything
    // but menus and sheets.
    Loader {
        parent: window.contentItem.parent
        z: 9000
        active: App.platform === "ios"
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        sourceComponent: BackEdge { over: shell }
    }
    ImmersiveStack {
        id: immersive
        // Readers that set edgeToEdge draw under the system bars and pad
        // their own controls; everything else stays inside the safe area.
        readonly property bool edgeToEdge: currentItem !== null && currentItem.edgeToEdge === true
        // (Side by side it is half the window: its panels show the window's.)
        Binding { target: GlassScene; property: "over"; value: immersive.depth > 0 && !splitPane.active && immersive.currentItem ? immersive.currentItem.glassBackdrop || null : null }
        // The window's own root, not ApplicationWindow's content, which Qt
        // (6.9 and later) pads by the safe area: inside it a reader could not
        // reach under the status bar and was told its inset was 0, so its
        // hidden top bar stuck out above it, over the phone's clock.
        parent: window.contentItem.parent
        anchors.fill: parent
        // The parent's safe area, so these margins do not feed back into it.
        anchors.topMargin: edgeToEdge ? 0 : parent.SafeArea.margins.top
        anchors.bottomMargin: edgeToEdge ? 0 : parent.SafeArea.margins.bottom
        // A side cutout (a phone on its side) is kept clear by every page;
        // the player's picture may reach into it (StackView.view.cutoutLeft).
        anchors.leftMargin: cutoutLeft
        // Side by side: the second reader has the right half.
        anchors.rightMargin: cutoutRight + (splitPane.active ? splitPane.width : 0)
        readonly property real cutoutLeft: parent.SafeArea.margins.left
        readonly property real cutoutRight: parent.SafeArea.margins.right
        visible: depth > 0 || busy
        z: 10
        // Readers handle their own keys, so they need focus as soon as they open.
        onCurrentItemChanged: if (currentItem) currentItem.forceActiveFocus()
        // The reader beside goes with the last one here.
        onDepthChanged: {
            if (depth === 0) shell.closeSplit()
            if (!App.tv) return
            // A TV's remote: back on the control that opened the reader or
            // player when the last one closes (Qt left the focus on it).
            if (depth > 0 && tvDepth === 0) tvOpener = shell.lastControl()
            if (depth === 0 && tvDepth > 0) {
                tvBack.restart()
                if (App.profiling && window.tvShell) App.profilePlace(window.tvShell.section)
            }
            tvDepth = depth
        }
        property int tvDepth: 0
        property Item tvOpener: null
        Timer {
            id: tvBack
            interval: Motion.normal + 80
            onTriggered: {
                if (immersive.busy) { restart(); return }
                const remote = spatialFocus.owner
                if (!remote.active || (remote.current && remote.isStop(remote.current) && !remote.lost())) return
                if (immersive.tvOpener && remote.isStop(immersive.tvOpener) && remote.onScreen(immersive.tvOpener)) remote.focusOn(immersive.tvOpener)
                else {
                    // Gone (the player went back to the series it opened
                    // from Home): the page now shown, else the sidebar.
                    const stack = shell.stackFor(shell.section)
                    if (!(stack && stack.currentItem && remote.focusFirst(stack.currentItem))) remote.focusStart()
                }
            }
        }
    }

    // Side by side (wide windows): a second reader on the right half, opened
    // from a reader's Side by side button (Router.toSplit); its own close
    // closes only it (Router.leave).
    Item {
        id: splitPane
        parent: window.contentItem.parent
        property url page: ""
        property var props: ({})
        readonly property bool active: page != "" && immersive.depth > 0 && window.width >= 1100
        visible: active
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        anchors.rightMargin: immersive.cutoutRight
        width: Math.round((parent.width - immersive.cutoutLeft - immersive.cutoutRight) / 2)
        z: 10
        Rectangle { anchors.fill: parent; color: "#000000" }
        Loader {
            id: splitLoader
            anchors.fill: parent
            anchors.leftMargin: 1
            onLoaded: item.forceActiveFocus()
        }
        // Between the two: a line to tell them apart.
        Rectangle { width: 1; height: parent.height; color: "#2a2a30" }
        function open(path, props) {
            page = Qt.resolvedUrl(path)
            splitLoader.setSource(page, props || {})
        }
        function close() {
            page = ""
            splitLoader.source = ""
            if (immersive.currentItem) immersive.currentItem.forceActiveFocus()
        }
    }

    HeroLayer {
        id: hero
        anchors.fill: parent
        z: 20
    }
    LogoLayer {
        // Over the player and readers too (they are the root's own).
        parent: window.contentItem.parent
        anchors.fill: parent
        z: 11
        still: !!shell.peeked && shell.peeked.peeking === true
        Component.onCompleted: Router.logos = this
    }

    // First-run welcome; Settings can open it again.
    Loader {
        id: onboarding
        anchors.fill: parent
        z: 50
        active: App.settings.onboarded !== true
        // By its address: a type named here is read with the window, shown
        // or not.
        source: Qt.resolvedUrl("components/Onboarding.qml")
        onLoaded: {
            item.ground = Qt.binding(() => window.background)
            item.pages = shellView
            item.pagesReady = Qt.binding(() => shell.drawn[shell.section] === true)
        }
        Connections {
            target: onboarding.item
            function onFinished() { onboarding.active = false }
        }
    }
    // A source was added that has some of the titles picked in the welcome.
    Connections {
        target: Importer
        function onFoundPicked(count) {
            Router.toast(count === 1 ? qsTr("1 title you picked is in your library") : qsTr("%1 titles you picked are in your library").arg(count), "success")
        }
    }

    // The song playing, over the pages (not over a reader or the player),
    // above a bottom dock; the incognito badge sits above it. Phones carry
    // it on their floating bar instead (an audiobook lies above that).
    Loader {
        id: miniPlayer
        sourceComponent: MiniPlayer {}
        parent: shellView
        z: 4
        active: Audiobooks.active || (MusicQueue.active && !tabBar.visible)
        visible: active && immersive.depth === 0
        width: Math.min(parent.width - 24, 560)
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - 10 - (retroBar.visible ? retroBar.barHeight : tabBar.visible ? window.barRoom
            : dock.visible && dock.side !== "top" ? parent.height - dock.y : 0)
    }

    // Incognito badge over the pages, at the bottom (readers say it in
    // their own header).
    AbstractButton {
        id: incognitoBadge
        parent: shellView
        z: 4
        visible: App.settings.incognito === true
        anchors.horizontalCenter: parent.horizontalCenter
        // Above the phone's tabs or a bottom dock, clear of page headers.
        y: (miniPlayer.visible ? miniPlayer.y - 8 : parent.height - 12 - (retroBar.visible ? retroBar.barHeight : tabBar.visible ? window.barRoom
            : dock.visible && dock.side !== "top" ? parent.height - dock.y : 0)) - height
        height: 28
        width: badgeRow.implicitWidth + 22
        hoverEnabled: true
        Accessible.name: qsTr("Incognito is on. Turn it off")
        ToolTip.visible: hovered
        ToolTip.text: qsTr("Nothing you read or watch is recorded. Click to turn off.")
        onClicked: Router.setIncognito(false)
        background: Rectangle {
            radius: Theme.pill(height)
            color: incognitoBadge.hovered ? Theme.surface3 : Theme.surface2
            border.width: 1
            border.color: Theme.borderStrong
        }
        contentItem: Item {
            Row {
                id: badgeRow
                anchors.centerIn: parent
                spacing: 6
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "venetian-mask"; size: 15; color: Theme.text }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Incognito")
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    font.weight: Font.DemiBold
                }
            }
        }
    }

    Timer {
        id: readerFocus
        property Item reader: null
        property int tries: 0
        interval: 60
        onTriggered: if (reader && !spatialFocus.owner.focusFirst(reader) && ++tries < 10) restart()
    }
    SpatialFocus {
        id: spatialFocus
        scope: shellView
        // The welcome has its own: the shell behind it takes no focus.
        handOff: onboarding.item ? onboarding.item.remote : null
        startItem: sidebar.visible ? sidebar.currentButton : null
        // The TV's screens: their own place for the focus, never a control
        // of the computer's layout under them.
        startHook: window.tvUi ? () => !!window.tvShell && window.tvShell.takeFocus() : null
        idleRoot: window.tvUi ? window.tvShell : null
        Component.onCompleted: if (App.tv) App.routeTvKeys(window, spatialFocus)
        readonly property bool typing: !!remoteKeys.item
        function typeKey(key) { return remoteKeys.item && remoteKeys.item.press(key) }
        function startTyping() {
            tryKeyboard.field = window.activeFocusItem
            Qt.inputMethod.show()
            tryKeyboard.restart()
        }
    }
    // Some TV keyboards acknowledge show() without displaying an input view.
    Timer {
        id: tryKeyboard
        property Item field
        interval: 500
        onTriggered: {
            if (!field || !field.activeFocus || !field.visible || App.keyboardRect.height > 0) return
            Qt.inputMethod.hide()
            remoteKeys.active = true
        }
    }
    Loader {
        id: remoteKeys
        active: false
        parent: Overlay.overlay
        z: 10000
        anchors.fill: parent
        sourceComponent: TvKeyboard {
            field: tryKeyboard.field
            onDone: remoteKeys.active = false
        }
    }
    // A TV opens with the focus on the current section (or the first
    // control).
    Timer {
        running: spatialFocus.active && !window.tvUi
        interval: 1500
        onTriggered: if (!spatialFocus.current || !spatialFocus.isStop(spatialFocus.current)) spatialFocus.focusStart() || spatialFocus.move("down")
    }

    // Build the palette on first use, then retain its search state.
    Loader {
        id: commandPalette
        active: !window.phoneOs && !window.tvUi && shell.settled && !onboarding.active
        asynchronous: true
        source: Qt.resolvedUrl("components/CommandPalette.qml")
        onLoaded: item.z = 30
        function ready() {
            asynchronous = false
            active = true
            return item
        }
        function open() { ready().open() }
        function openFrom(from) { ready().openFrom(from) }
        function close() { if (item) item.close() }
    }

    ProfilePicker {}
    LockScreen {}

    // Popups need an Item parent for Overlay.overlay and keyboard focus.
    // `from`: its file, read with the first use and not with the window.
    component DeferredPanel: QtObject {
        property Component panel
        property url from
        property var values: ({})
        property var instance: null
        function get() {
            if (!instance) instance = (panel || Qt.createComponent(from)).createObject(window.contentItem, values)
            return instance
        }
        function open() { get()?.open() }
    }
    DeferredPanel {
        id: shortcutsSheet
        from: Qt.resolvedUrl("components/ShortcutsSheet.qml")
        values: ({ z: 30 })
    }

    UpdateBanner {
        z: 35
    }

    // Drop a theme, a book, a comic or a video on the window.
    DropArea {
        anchors.fill: parent
        z: 60
        function accepts(url) {
            return /^file:.*\.(sct|epub|fb2|mobi|azw3?|prc|pdf|cbz|cbr|cb7|cbt)$/i.test(String(url)) || Router.videoFile.test(String(url))
        }
        onEntered: (drag) => drag.accepted = drag.hasUrls && drag.urls.some(u => accepts(u))
        onDropped: (drop) => {
            const url = drop.urls.find(u => accepts(u))
            if (!url) return
            if (!/\.sct$/i.test(String(url))) {
                Router.openFile(url)
                return
            }
            window.pendingTheme = url
            themeConfirm.open()
        }
    }
    DeferredPanel {
        id: themeConfirm
        panel: Component {
            ConfirmDialog {
                heading: qsTr("Use this theme?")
                message: decodeURIComponent(String(window.pendingTheme).replace(/^.*\//, ""))
                    + qsTr(" replaces your custom theme and switches SCANCORE to it.")
                confirmText: qsTr("Use theme")
                onConfirmed: window.importTheme(window.pendingTheme)
            }
        }
    }
    // Signed in to an account while another account's library is still on
    // this device: nothing of it syncs until the reader picks.
    ConfirmDialog {
        id: otherDataAsk
        heading: qsTr("This device has another account's library")
        message: qsTr("The library, reading progress and lists here came from %1. Replace them with %2's, or add them to %2's account?")
            .arg(Account.otherData).arg(Account.user.username || Account.user.email || "")
        confirmText: qsTr("Replace")
        cancelText: qsTr("Add to this account")
        closePolicy: Popup.NoAutoClose
        onConfirmed: Account.keepOtherData(false)
        onDeclined: Account.keepOtherData(true)
    }
    Timer {
        interval: 400
        running: !Account.localOnly && Account.otherData !== "" && !otherDataAsk.visible
        onTriggered: otherDataAsk.open()
    }
    DeferredPanel {
        id: repositorySheet
        from: Qt.resolvedUrl("components/AddRepositoryDialog.qml")
        function start(link) { get()?.start(link) }
    }
    DeferredPanel {
        id: setupSheet
        from: Qt.resolvedUrl("components/ExtensionSetupDialog.qml")
        function start(offer, from) { get()?.start(offer, from) }
    }
    Loader {
        id: tvSetup
        active: window.tvUi
        sourceComponent: TvExtensionSetup {
            service: Extensions
            available: window.tvUi && !!window.tvShell && window.tvShell.phase === "app"
                       && !window.immersiveOpen && !spatialFocus.openPopup && Profiles.maturity !== 2
                       && !Sync.syncing && !Account.syncing && Extensions.installing.length === 0
                       && (Account.signedIn || Sync.kind !== "") && Qt.application.state === Qt.ApplicationActive
        }
    }
    DeferredPanel {
        id: seriesActions
        panel: Component { SeriesMenu {} }
        function dismiss() { return instance?.dismiss() ?? false }
        function show(entry, anchor, x, y) { get()?.show(entry, anchor, x, y) }
    }
    DeferredPanel {
        id: listActions
        panel: Component { ListMenu {} }
        function dismiss() { return instance?.dismiss() ?? false }
        function show(ids, media, anchor, x, y, more, done) { get()?.show(ids, media, anchor, x, y, more, done) }
    }
    DeferredPanel {
        id: socialSheets
        from: Qt.resolvedUrl("components/SocialSheets.qml")
    }
    DeferredPanel {
        id: tvRemote
        from: Qt.resolvedUrl("components/TvRemoteSheet.qml")
    }
    DeferredPanel {
        id: playlistPicker
        from: Qt.resolvedUrl("components/PlaylistPicker.qml")
    }
    DeferredPanel {
        id: soundPanel
        from: Qt.resolvedUrl("components/SoundSheet.qml")
    }
    DeferredPanel {
        id: notificationsPanel
        from: Qt.resolvedUrl("components/NotificationsPanel.qml")
    }
    Timer { interval: 1500; running: true; onTriggered: shell.settled = true }
    Timer {
        id: notifyHook
        interval: App.startAction.notify ? (App.startAction.notify.delay || 0) : 0
        onTriggered: {
            const n = App.startAction.notify
            Notifications.add(n.series ? "chapters" : "app", n.title || "Test", n.body || "", true, n.series ? { seriesId: n.series } : {}, n.units || [])
        }
    }

    // Android 13 and later: ask once, after the welcome, to allow
    // notifications (new chapters, announcements, updates).
    Timer {
        interval: 1200
        running: App.platform === "android" && App.settings.onboarded === true && App.settings.notificationsAsked !== true && !onboarding.active
        onTriggered: {
            App.setSetting("notificationsAsked", true)
            Notifications.askPermission()
        }
    }

    // Android: once, after the welcome, ask to be let off battery
    // optimisation, which stops update checks and reading aloud soon after
    // the app leaves the screen. Never over a page being read or a video. Settings → Library has it later.
    ConfirmDialog {
        id: batteryAsk
        heading: qsTr("Let SCANCORE run in the background?")
        message: qsTr("Otherwise Android may stop library checks and reading aloud soon after you leave.")
        confirmText: qsTr("Allow")
        onConfirmed: App.askBatteryUnrestricted()
    }
    Timer {
        interval: 2500
        // Not on TV: the desktop dialog would sit over the TV shell.
        running: App.platform === "android" && !window.tvUi && App.batteryRestricted && App.settings.onboarded === true
            && App.settings.batteryAsked !== true && !onboarding.active && !window.immersiveOpen
            && App.settings.notificationsAsked === true && Qt.application.state === Qt.ApplicationActive
        onTriggered: {
            App.setSetting("batteryAsked", true)
            batteryAsk.open()
        }
    }
    Toasts {
        id: toasts
        // The player and the readers are the root's own, over all that is in
        // the window's content: what they say was under them.
        readonly property bool overPage: immersive.depth > 0
        parent: overPage ? window.contentItem.parent : window.contentItem
        z: overPage ? 12 : 40
        // Above the song playing where that reaches this corner.
        readonly property real song: miniPlayer.visible && miniPlayer.item && shellView.x + miniPlayer.x + miniPlayer.width > width - toastWidth - margin - 8
            ? shellView.height - miniPlayer.y - 8 : 0
        // Above the phone's tab bar, not over it.
        // (There: above the player's and the readers' controls, on a TV
        // above its timeline.)
        bottomInset: overPage ? (App.tv ? Math.round(height * 0.21) : 84) : Math.max(song, tabBar.visible ? window.barRoom : retroBar.visible ? retroBar.barHeight : 0) + readAloudBar.height + (incognitoBadge.visible ? incognitoBadge.height + 12 : 0)
    }

    // Development hook: SCANCORE_START {"screenshot": "/path.png", "delay": ms}
    Timer {
        id: screenshotTimer
        interval: App.startAction.delay || 8000
        onTriggered: {
            App.saveWindowImage(window, App.startAction.screenshot)
            Qt.quit()
        }
    }

    // ------------------------------------------------------------------ keys

    // The keys come from Settings → Keyboard (see Keymap).
    Shortcut { sequences: Keymap.sequences("palette"); onActivated: commandPalette.open() }
    Shortcut { sequences: Keymap.sequences("shortcuts"); enabled: !App.mobile; onActivated: shortcutsSheet.open() }
    // StandardKey.Back is also Android's Back key.
    Shortcut { sequences: Keymap.sequences("back").concat([StandardKey.Back]); onActivated: shell.systemBack() }
    // The back button on mice.
    TapHandler {
        acceptedButtons: Qt.BackButton
        // Mice only: touch taps ignore acceptedButtons.
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onTapped: shell.back()
    }
    Shortcut {
        sequences: Keymap.sequences("sidebar")
        enabled: window.navStyle === "sidebar" || window.navStyle === "floating"
        onActivated: App.setSetting("sidebarCollapsed", !(App.settings.sidebarCollapsed === true))
    }
    Shortcut { sequences: Keymap.sequences("home"); onActivated: shell.goSection("home") }
    Shortcut { sequences: Keymap.sequences("comics"); onActivated: shell.goSection("comics") }
    Shortcut { sequences: Keymap.sequences("novels"); onActivated: shell.goSection("novels") }
    Shortcut { sequences: Keymap.sequences("anime"); onActivated: shell.goSection("anime") }
    Shortcut { sequences: Keymap.sequences("library"); onActivated: shell.goSection("library") }
    Shortcut { sequences: Keymap.sequences("history"); onActivated: shell.goSection("history") }
    Shortcut { sequences: Keymap.sequences("activity"); onActivated: shell.goSection("activity") }
    Shortcut { sequences: Keymap.sequences("downloads"); onActivated: shell.goSection("downloads") }
    Shortcut { sequences: Keymap.sequences("settings"); onActivated: shell.goSection("settings") }
    Shortcut {
        sequences: Keymap.sequences("fullscreen")
        onActivated: window.visibility === Window.FullScreen ? window.showNormal() : window.showFullScreen()
    }
}
