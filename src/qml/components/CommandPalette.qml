import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Ctrl+K: jump anywhere, search any media type, reopen something recent, or
// run a quick command (theme, motion, update check, sync, shortcuts).
Popup {
    id: root
    parent: Overlay.overlay
    // Phones: near the top, in the room the keyboard leaves, so the field
    // is never under it (the keyboard otherwise pushed the whole window up
    // and the field off the top).
    // The overlay is detached before the popup is destroyed.
    readonly property real overlayWidth: parent?.width ?? 80
    readonly property real overlayHeight: parent?.height ?? 120
    readonly property bool phone: !!parent && Theme.touch && overlayWidth < 700
    readonly property real top: phone && parent ? 16 + parent.SafeArea.margins.top : 0
    readonly property real room: (App.keyboardVisible && App.keyboardRect.height > 0
        ? App.keyboardRect.y / Screen.devicePixelRatio : overlayHeight) - top
    readonly property real fullW: Math.min(640, overlayWidth - (phone ? 24 : 80))
    readonly property real fullH: phone ? Math.min(520, room - 16) : Math.min(520, overlayHeight - 120)
    readonly property real restY: phone ? top : (overlayHeight - fullH) / 2
    // Glass: opened from a search bar, the palette is that bar extending:
    // it flows from the bar's place and shape into the centre on a liquid
    // spring, and back into the bar when it closes. Ctrl+K opens it in place.
    // The phone's floating bar opens it the same way from its search orb
    // (flowsPalette), in every look. fromRadius: the bar's corner, as the
    // reader's Corners setting draws it.
    property rect from: Qt.rect(0, 0, 0, 0)
    property real fromRadius: 0
    readonly property bool flowing: from.width > 0
    LiquidSpring { id: grow; stiffness: 230; damping: 20 }
    readonly property real g: flowing ? grow.value : 1
    function mix(a, b) { return a + (b - a) * g }
    x: flowing ? mix(from.x, (overlayWidth - fullW) / 2) : (overlayWidth - fullW) / 2
    y: flowing ? mix(from.y, restY) : restY
    width: flowing ? Math.max(from.height, mix(from.width, fullW)) : fullW
    height: flowing ? Math.max(from.height, mix(from.height, fullH)) : fullH
    modal: true
    focus: true
    padding: 0
    property var recent: []
    property int selected: 0

    // Opens from `bar` (the search field, capsule or orb that was pressed)
    // in Glass, or in place otherwise.
    function openFrom(bar) {
        if (bar && (Theme.glass || bar.flowsPalette === true) && !Motion.reduced && root.parent) {
            const p = bar.mapToItem(root.parent, 0, 0)
            from = Qt.rect(p.x, p.y, bar.width, bar.height)
            fromRadius = bar.flowRadius !== undefined ? bar.flowRadius : bar.height / 2
            grow.snap(0)
        } else {
            from = Qt.rect(0, 0, 0, 0)
        }
        open()
        if (flowing) grow.target = 1
    }
    onAboutToHide: if (flowing) grow.target = 0
    onClosed: { from = Qt.rect(0, 0, 0, 0); focusPending = false }

    readonly property var actions: {
        const q = input.text.trim()
        const out = []
        for (const entry of q ? found : [])
            out.push({ group: qsTr("Yours"), icon: entry.media === "anime" ? "tv" : entry.media === "novel" ? "book-text" : "book-open",
                       label: entry.title, detail: !entry.unitKey ? "" : entry.media === "anime" ? VideoPrefs.unitLine(entry) : Router.unitDetail(entry),
                       cover: entry.cover, run: () => Router.openSeries(entry, null) })
        if (q.length > 0) {
            out.push({ group: qsTr("Search"), icon: "book-open", label: qsTr("Search comics for “") + q + "”", run: () => searchIn("comics", q) })
            out.push({ group: qsTr("Search"), icon: "book-text", label: qsTr("Search novels for “") + q + "”", run: () => searchIn("novels", q) })
            out.push({ group: qsTr("Search"), icon: "tv", label: qsTr("Search shows for “") + q + "”", run: () => searchIn("anime", q) })
        }
        const lower = q.toLowerCase()
        for (const entry of q ? [] : recent) {
            if (out.length > 14) break
            out.push({ group: qsTr("Recent"), icon: entry.media === "anime" ? "tv" : entry.media === "novel" ? "book-text" : "book-open",
                       label: entry.title, detail: entry.media === "anime" ? VideoPrefs.unitLine(entry) : Router.unitDetail(entry), cover: entry.cover, run: () => Router.resume(entry) })
        }
        const pages = [["home", qsTr("Home"), "house"], ["comics", qsTr("Comics"), "book-open"], ["novels", qsTr("Novels"), "book-text"],
                       ["anime", qsTranslate("ShowsPage", "Shows"), "tv"],
                       ["library", qsTr("Library"), "library"], ["history", qsTr("History"), "history"],
                       ["activity", qsTr("Activity"), "activity"], ["feed", qsTr("Feed"), "rss"], ["latest", qsTr("Latest"), "flame"],
                       ["downloads", qsTr("Downloads"), "download"], ["settings", qsTr("Settings"), "settings"]]
        // Phones have no More: Notifications and Music (when its tab is not
        // shown) are found here.
        if (Theme.compact) {
            pages.splice(5, 0, ["notifications", qsTranslate("TabBar", "Notifications"), "bell"])
            if (Router.sectionShown("music")) pages.splice(1, 0, ["music", qsTranslate("TabBar", "Music"), "music"])
        }
        for (const [key, label, icon] of pages)
            if (!lower || label.toLowerCase().includes(lower))
                out.push({ group: qsTr("Pages"), icon: icon, label: qsTr("Go to ") + label, run: () => Router.go(key) })
        const commands = [
            { icon: Theme.dark ? "sun" : "moon", label: Theme.dark ? qsTr("Switch to the light theme") : qsTr("Switch to the dark theme"),
              run: () => App.setSetting("theme", Theme.dark ? "light" : "dark") },
            { icon: "sparkles", label: Motion.reduced ? qsTr("Turn animations back on") : qsTr("Reduce motion"),
              run: () => App.setSetting("reducedMotion", !Motion.reduced) },
            { icon: "refresh-cw", label: qsTr("Check the library for new chapters"), run: () => checkLibrary() },
            { icon: "venetian-mask", label: App.settings.incognito === true ? qsTr("Turn incognito off") : qsTr("Turn incognito on"),
              run: () => Router.setIncognito(App.settings.incognito !== true) }
        ]
        if (TvRemote.offered)
            commands.push({ icon: "remote", label: qsTranslate("TvRemoteSheet", "TV remote"), run: () => Router.openTvRemote() })
        if (Lock.enabled)
            commands.push({ icon: "lock", label: qsTr("Lock SCANCORE"), run: () => Lock.lockNow() })
        if (Account.signedIn && !Account.localOnly)
            commands.push({ icon: "cloud", label: qsTr("Sync with scancore.onl"), run: () => Account.sync() })
        if (!App.mobile)
            commands.push({ icon: "keyboard", label: qsTr("Keyboard shortcuts"), detail: "?", run: () => Router.shell.openShortcuts() })
        for (const c of commands)
            if (!lower || c.label.toLowerCase().includes(lower))
                out.push(Object.assign({ group: qsTr("Commands") }, c))
        return out
    }

    // Held here so the check is not cancelled when the palette closes.
    property var checkTask: null
    function checkLibrary() {
        Router.toast(qsTr("Checking your library for new chapters…"))
        checkTask = Library.checkUpdates()
    }
    Connections {
        target: root.checkTask
        function onFinished(result) {
            if (result.newUnits === 0) Router.toast(qsTr("Everything is up to date"))
        }
        function onFailed(error) { Router.toast(error, "error") }
    }

    function searchIn(section, q) {
        Router.go(section)
        Qt.callLater(() => {
            const stack = Router.shell.stackFor(section)
            if (stack && stack.depth > 1) stack.pop(null)
            const page = stack ? stack.get(0) : null
            if (page && page.search) page.search(q)
        })
    }

    // On a touch screen the keyboard comes once the palette has grown: asked
    // for while it is still the orb at the bottom, Android moved the window
    // up to keep that spot in view and left it there.
    property bool focusPending: false
    onGChanged: if (focusPending && g > 0.9) { focusPending = false; input.forceActiveFocus() }
    onOpened: {
        input.text = ""
        selected = 0
        focusPending = flowing && Theme.touch
        if (!focusPending) input.forceActiveFocus()
        historyTask = Library.history("", 30)
    }
    property var historyTask: null
    // The library's and the history's titles that match, first of all.
    property var found: []
    property var findTask: null
    Timer { id: look; interval: 60; onTriggered: root.findTask = Library.find(input.text, 5) }
    Connections {
        target: root.findTask
        function onFinished(result) { if (input.text.trim()) root.found = Array.from(result) }
    }
    Connections {
        target: root.historyTask
        function onFinished(result) { root.recent = result }
    }

    function runSelected() {
        const action = actions[selected]
        if (!action) return
        close()
        action.run()
    }

    Overlay.modal: Rectangle {
        color: Theme.overlay
        Behavior on opacity { NumberAnimation { duration: Motion.normal } }
    }

    Transition {
        id: popIn
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.95; to: 1; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
        }
    }
    Transition {
        id: popOut
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast }
            NumberAnimation { property: "scale"; to: 0.97; duration: Motion.fast }
        }
    }
    // Flowing: the spring moves it; the transitions only keep it on screen
    // while it flows back, fading out as it reaches the bar.
    Transition {
        id: flowIn
        NumberAnimation { property: "opacity"; from: 1; to: 1; duration: 0 }
    }
    Transition {
        id: flowOut
        SequentialAnimation {
            PauseAnimation { duration: Motion.ms(200) }
            NumberAnimation { property: "opacity"; to: 0; duration: Motion.ms(120) }
        }
    }
    enter: flowing ? flowIn : popIn
    exit: flowing ? flowOut : popOut

    background: SurfacePanel {
        // From the bar's capsule to the panel's rounding as it extends.
        radius: root.flowing ? Math.min(root.height / 2, root.mix(root.fromRadius, Theme.radiusXl)) : Theme.radiusXl
        fill: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
        // It extends from the bar itself: no pour of its own.
        pours: !root.flowing
    }

    contentItem: Column {
        clip: root.flowing
        TextField {
            id: input
            width: parent.width
            height: 60
            leftPadding: 54
            rightPadding: 20
            placeholderText: qsTr("Search comics, novels and shows or jump to a page")
            placeholderTextColor: Theme.textFaint
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textLg
            background: Item {
                Icon {
                    x: 20
                    anchors.verticalCenter: parent.verticalCenter
                    name: "search"
                    size: 19
                    color: Theme.textMuted
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 1
                    color: Theme.border
                }
            }
            onTextChanged: {
                root.selected = 0
                if (text.trim()) look.restart()
                else { look.stop(); root.found = [] }
            }
            Keys.onDownPressed: root.selected = Math.min(root.actions.length - 1, root.selected + 1)
            Keys.onUpPressed: root.selected = Math.max(0, root.selected - 1)
            EnterKey.type: Qt.EnterKeyGo
            Keys.onReturnPressed: root.runSelected()
            Keys.onEnterPressed: root.runSelected()
            Keys.onEscapePressed: root.close()
        }

        ListView {
            // The results come in once the bar has room for them.
            opacity: root.flowing ? Math.max(0, Math.min(1, (root.g - 0.45) / 0.4)) : 1
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            WheelScroll {}
            id: list
            width: parent.width
            height: root.height - input.height
            clip: true
            topMargin: 8
            bottomMargin: 8
            model: root.actions
            currentIndex: root.selected
            highlightMoveDuration: Motion.fast
            highlightFollowsCurrentItem: true
            // Sized to the whole row, header included; only the item part lights up.
            highlight: Item {
                Rectangle {
                    x: 8
                    anchors.bottom: parent.bottom
                    width: list.width - 16
                    height: 46
                    radius: Theme.radiusMd
                    color: Theme.surface3
                }
            }
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                Accessible.role: Accessible.Button
                Accessible.name: modelData.label || ""
                Accessible.description: modelData.detail || modelData.group || ""
                Accessible.onPressAction: {
                    root.selected = index
                    root.runSelected()
                }
                // Each group (Search, Recent, Pages, Commands) starts with its name.
                readonly property bool firstOfGroup: index === 0 || root.actions[index - 1].group !== modelData.group
                width: list.width
                height: 46 + (firstOfGroup ? 30 : 0)
                Text {
                    visible: row.firstOfGroup
                    x: 22
                    y: row.index === 0 ? 6 : 10
                    text: row.modelData.group || ""
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    font.weight: Font.DemiBold
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 1.1
                }
                Item {
                    id: line
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 46
                    Row {
                        x: 22
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 14
                        Item {
                            width: 28
                            height: 28
                            anchors.verticalCenter: parent.verticalCenter
                            Cover {
                                visible: !!modelData.cover
                                anchors.fill: parent
                                radius: 6
                                source: modelData.cover || ""
                            }
                            Icon {
                                visible: !modelData.cover
                                anchors.centerIn: parent
                                name: modelData.icon
                                size: 17
                                color: Theme.textMuted
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            // Clear of the detail on the right (22 + 110 + a gap).
                            width: line.width - 64 - (modelData.detail ? 144 : 22)
                            text: modelData.label
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            elide: Text.ElideRight
                        }
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 22
                        anchors.verticalCenter: parent.verticalCenter
                        width: 110
                        horizontalAlignment: Text.AlignRight
                        text: modelData.detail || ""
                        color: Theme.textFaint
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                        elide: Text.ElideRight
                    }
                }
                MouseArea {
                    anchors.fill: line
                    hoverEnabled: true
                    onEntered: root.selected = index
                    onClicked: {
                        root.selected = index
                        root.runSelected()
                    }
                }
            }
        }
    }
}
