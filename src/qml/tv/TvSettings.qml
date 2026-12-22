import QtQuick
import Scancore

// Settings on the TV: the categories in a card at the left, the one the
// remote is on at the right (src/qml/tv/settings, a TvPage each), its own
// pages in its place, and its choices in a sheet over the right side.
TvStage {
    id: settings
    anchors.fill: parent

    property var tv: null
    property string section: "settings"
    readonly property bool ready: true
    readonly property bool wantsBar: false

    readonly property var cats: [
        { key: "profiles", label: qsTr("Profiles"), icon: "users", tint: "#a78bfa", page: "TvProfilesPage" },
        { key: "account", label: qsTr("Account"), icon: "user", tint: "#a78bfa", page: "TvAccountPage" },
        { key: "sync", label: qsTr("Sync"), icon: "cloud", tint: "#38bdf8", page: "TvSyncPage" },
        { key: "privacy", label: qsTr("Privacy"), icon: "lock", tint: "#fb7185", page: "TvPrivacyPage" },
        { key: "look", label: qsTr("Look"), icon: "palette", tint: "#a78bfa", page: "TvLookPage", apart: true },
        { key: "shows", label: qsTranslate("ShowsPage", "Shows"), icon: "tv", tint: "#fb7185", page: "TvShowsPage", apart: true },
        { key: "music", label: qsTr("Music"), icon: "music", tint: "#38bdf8", page: "TvMusicPage" },
        { key: "library", label: qsTr("Library"), icon: "library", tint: "#4ade80", page: "TvLibraryPage" },
        { key: "connections", label: qsTr("Connections"), icon: "link", tint: "#34d399", page: "TvConnectionsPage", apart: true },
        { key: "sources", label: qsTr("Sources"), icon: "globe", tint: "#fbbf24", page: "TvSourcesPage" },
        { key: "storage", label: qsTr("Storage"), icon: "hard-drive", tint: "#a3a3ab", page: "TvStoragePage" },
        { key: "about", label: qsTr("About"), icon: "info", tint: "#a3a3ab", page: "TvAboutPage" }
    ]
    property int navAt: 0
    // The category the pane shows (the remote may be passing others).
    property string cat: ""
    readonly property var catInfo: cats.find(c => c.key === cat) || cats[0]

    // ------------------------------------------------------------- pages
    // Each category's page, kept once made; `depth` holds the ones opened
    // from it.
    property var made: ({})
    property var depth: []
    readonly property TvPage current: depth.length ? depth[depth.length - 1] : made[cat] || null
    readonly property string under: depth.length > 1 ? depth[depth.length - 2].title : depth.length ? catInfo.label : ""

    function categoryPage(key) {
        if (made[key]) return made[key]
        const info = cats.find(c => c.key === key)
        const type = Qt.createComponent(Qt.resolvedUrl("settings/" + info.page + ".qml"))
        if (type.status !== Component.Ready) { console.warn(type.errorString()); return null }
        const page = type.createObject(settings, { pane: settings, title: info.label })
        const all = Object.assign({}, made)
        all[key] = page
        made = all
        return page
    }
    function openCategory(key) {
        if (cat === key) return
        const page = categoryPage(key)
        const old = depth
        depth = []
        cat = key
        turn.go(page, 0, 16, 90)
        page.opened()
        // Its pages went with it.
        for (const p of old) p.destroy(1000)
    }
    // A page of this category's, over it.
    function openPage(component, props) {
        const page = component.createObject(current, Object.assign({ pane: settings }, props || {}))
        depth = depth.concat([page])
        turn.go(page, -40, 56, 100)
        page.opened()
        zone = "pane"
        focusIn()
        return page
    }
    function closePage(count) {
        if (!depth.length) return
        const gone = depth.slice(-(count || 1))
        depth = depth.slice(0, -gone.length)
        turn.go(current, 40, -40, 100)
        current.opened()
        for (const p of gone) p.destroy(1000)
    }
    function closeAll() { if (depth.length) closePage(depth.length) }

    // A category under the remote opens once it rests there.
    Timer { id: rest; interval: 120; onTriggered: settings.openCategory(settings.cats[settings.navAt].key) }
    function goNav(i) {
        if (i < 0 || i >= cats.length || i === navAt) return
        navAt = i
        rest.restart()
    }

    // --------------------------------------------------- what pages ask for
    function ask(opts) {
        list.sheetOpen = zone === "pane"
        sheet.show(Object.assign({ kicker: current.title }, opts))
    }
    function link(title, address) { ask({ title: title, link: address }) }
    // Digits: (pin) => bool or a Task, then what to do with them.
    function askPin(mode, words, check, then) {
        pinAsk.active = true
        pinAsk.then = then || null
        pinAsk.item.pad.open({}, mode, check, words)
    }
    function chooseIn(r) {
        const seen = r.preview || ""
        if (seen) { preview.what = seen; preview.value = r.at }
        ask({ title: r.label, options: r.options, several: r.kind === "several", picked: r.picked || [], excludable: !!r.excludable, excluded: r.excluded || [], selected: r.at,
              preview: seen ? (v) => preview.value = v : null,
              onPick: (v, out) => r.set(v, out) })
    }

    // ------------------------------------------------------------- focus
    // "nav" or "pane".
    property string zone: "nav"
    function focusIn() {
        if (pinAsk.active) { pinAsk.item.pad.forceActiveFocus(); return }
        if (sheet.open) { sheet.focusRow(); return }
        if (zone === "pane" && (depth.length > 0 || list.hasStop)) { list.forceActiveFocus(); return }
        zone = "nav"
        nav.forceActiveFocus()
    }
    function toPane() {
        rest.stop()
        openCategory(cats[navAt].key)
        zone = "pane"
        focusIn()
    }
    function toNav() { zone = "nav"; nav.forceActiveFocus() }
    function toTop() { toNav() }
    // Router.openSettings: a category by name, with the remote on it.
    // ("sources/extensions": a page of it.)
    function jump() {
        const [key, inner] = Router.settingsJump.split("/")
        const i = cats.findIndex(c => c.key === key)
        if (i < 0 || !visible) return
        Router.settingsJump = ""
        navAt = i
        rest.stop()
        closeAll()
        openCategory(cats[i].key)
        if (inner) current.openInner(inner)
        else toNav()
    }
    Component.onCompleted: { openCategory("profiles"); Qt.callLater(jump) }
    onVisibleChanged: if (visible) Qt.callLater(jump)
    Connections {
        target: Router
        function onSettingsJumpChanged() { if (Router.settingsJump) Qt.callLater(settings.jump) }
    }
    function shownAgain() {
        enter(0)
        if (current) current.opened()
        Qt.callLater(focusIn)
    }
    function enterFromStart() { shownAgain() }
    function back() {
        if (pinAsk.active) { pinAsk.shut(); return true }
        if (sheet.open) { if (sheet.preview) sheet.preview(sheet.selected); sheet.close(); return true }
        if (list.back()) return true
        if (zone === "pane" && depth.length) { closePage(1); return true }
        if (zone === "pane") { toNav(); return true }
        return false
    }

    // -------------------------------------------------------- categories
    Rectangle {
        x: 96
        y: 56
        width: 440
        height: parent.height - 112
        radius: 30
        color: Tv.surface
        border.width: 1.5
        border.color: Tv.border
        opacity: settings.rise(0)
        transform: Translate { y: settings.lift(0) }

        Text {
            x: 32
            y: 32
            text: qsTr("Settings")
            color: Tv.text
            font.family: Tv.display
            font.pixelSize: 44
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
        }
        TvControl {
            id: nav
            x: 16
            y: 112
            width: parent.width - 32
            height: navColumn.height
            function rowY(i) { return i * 63 + settings.cats.filter((c, n) => n <= i && c.apart).length * 20 }
            Accessible.role: Accessible.ListItem
            Accessible.name: settings.cats[settings.navAt].label
            onActivated: settings.toPane()
            keys: (event) => {
                switch (event.key) {
                case Qt.Key_Up: settings.goNav(settings.navAt - 1); return true
                case Qt.Key_Down: settings.goNav(settings.navAt + 1); return true
                case Qt.Key_Right: settings.toPane(); return true
                case Qt.Key_Left: return true
                }
                return false
            }
            Rectangle {
                y: nav.rowY(settings.navAt)
                width: parent.width
                height: 60
                radius: 30
                color: nav.activeFocus ? Tv.focus : Tv.surface3
                scale: nav.pressedNow ? 0.98 : 1
                Behavior on y { NumberAnimation { duration: Tv.quick; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                Behavior on color { ColorAnimation { duration: Tv.quick } }
                Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
            }
            Item {
                id: navColumn
                width: parent.width
                height: nav.rowY(settings.cats.length - 1) + 60
                Repeater {
                    model: settings.cats
                    Item {
                        id: entry
                        required property var modelData
                        required property int index
                        readonly property bool here: settings.navAt === index
                        readonly property bool lit: here && nav.activeFocus
                        readonly property color tint: modelData.tint
                        y: nav.rowY(index)
                        width: navColumn.width
                        height: 60
                        opacity: here || settings.zone === "nav" ? 1 : 0.6
                        Behavior on opacity { NumberAnimation { duration: Tv.quick } }
                        Rectangle {
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            width: 40
                            height: 40
                            radius: 20
                            color: entry.lit ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(entry.tint.r, entry.tint.g, entry.tint.b, 0.14)
                            Icon { anchors.centerIn: parent; name: entry.modelData.icon; size: 22; color: entry.lit ? Tv.focusInk : entry.tint }
                        }
                        Text {
                            x: 70
                            width: parent.width - x - 20
                            anchors.verticalCenter: parent.verticalCenter
                            text: entry.modelData.label
                            color: entry.lit ? Tv.focusInk : Tv.text
                            elide: Text.ElideRight
                            font.family: Tv.sans
                            font.pixelSize: 24
                            font.weight: Font.DemiBold
                            font.variableAxes: ({ "wght": 600 })
                            Behavior on color { ColorAnimation { duration: Tv.ms(100) } }
                        }
                        TapHandler { onTapped: { settings.goNav(entry.index); settings.toPane() } }
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------- pane
    // The old page goes out, then the new one comes in: over each other
    // they showed through.
    SequentialAnimation {
        id: turn
        property TvPage next: null
        property real out: 0
        property real from: 0
        property int leave: 100
        function go(page, outX, fromX, leaveMs) {
            stop()
            next = page
            out = outX
            from = fromX
            leave = list.page ? leaveMs : 0
            list.frozen = true
            start()
        }
        ParallelAnimation {
            NumberAnimation { target: pane; property: "fade"; to: 0; duration: Tv.ms(turn.leave) }
            NumberAnimation { target: pane; property: "shift"; to: turn.out; duration: Tv.ms(turn.leave) }
        }
        ScriptAction {
            script: {
                list.show(turn.next)
                pane.title = turn.next ? turn.next.title : ""
                pane.under = settings.under
                pane.shift = turn.from
                list.frozen = false
                // A page with nothing to stop on: back to the categories.
                if (settings.zone === "pane" && !sheet.open && !pinAsk.active) settings.focusIn()
            }
        }
        ParallelAnimation {
            NumberAnimation { target: pane; property: "fade"; to: 1; duration: Tv.ms(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
            NumberAnimation { target: pane; property: "shift"; to: 0; duration: Tv.ms(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
        }
    }
    Item {
        id: pane
        property string title
        property string under
        property real fade: 0
        property real shift: 0
        x: 600
        width: parent.width - 600 - 96
        height: parent.height
        opacity: settings.rise(90) * fade
        transform: Translate { x: pane.shift; y: settings.lift(90) }

        Row {
            visible: pane.under.length > 0
            x: 4
            y: 50
            spacing: 8
            Icon { anchors.verticalCenter: parent.verticalCenter; name: "chevron-left"; size: 24; color: Tv.textMuted }
            Text {
                text: pane.under
                color: Tv.textMuted
                font.family: Tv.sans
                font.pixelSize: 22
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
        }
        Text {
            x: 8
            y: 87
            width: parent.width - 16
            text: pane.title
            color: Tv.text
            elide: Text.ElideRight
            font.family: Tv.display
            font.pixelSize: 48
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
        }
        TvRows {
            id: list
            y: 160
            width: parent.width
            height: parent.height - 160
            onActiveFocusChanged: if (activeFocus) settings.zone = "pane"
            onWentLeft: settings.toNav()
            onChosen: (row) => settings.chooseIn(row)
        }
        // The rows run out under the title.
        Rectangle {
            y: 160
            width: parent.width
            height: 28
            opacity: list.scrolled ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tv.quick } }
            gradient: Gradient {
                GradientStop { position: 0; color: Tv.bg }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }
    readonly property TvRows rows: list

    TvSheet { id: sheet; onDismissed: { list.sheetOpen = false; preview.what = "" } }

    // Subtitles as they will be, while one of their settings is picked.
    Rectangle {
        id: preview
        property string what
        property var value: 0
        readonly property real size: what === "size" ? value : Number(App.settings.subtitleScale) || 1
        readonly property bool shown: what.length > 0 && sheet.open
        visible: opacity > 0
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tv.move } }
        z: 60
        x: 96
        y: 225
        width: 1120
        height: 630
        radius: 28
        color: "#000000"
        border.width: 1.5
        border.color: Tv.border
        Rectangle {
            visible: App.settings.subtitleBox === true
            anchors.centerIn: line
            width: line.contentWidth + 28
            height: line.contentHeight + 12
            color: Qt.rgba(1, 1, 1, 0.14)
        }
        Text {
            id: line
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 56
            width: parent.width - 80
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: qsTr("I'll have the medicine ready by dawn.")
            color: preview.what === "colour" ? preview.value : App.settings.subtitleColor || "#ffffff"
            font.family: Tv.sans
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.pixelSize: Math.round(44 * Math.max(0.5, preview.size))
        }
    }

    Loader {
        id: pinAsk
        property var then: null
        function shut() { active = false; then = null; settings.focusIn() }
        anchors.fill: parent
        active: false
        z: 70
        sourceComponent: Rectangle {
            property alias pad: inner
            color: Tv.bg
            TvPinPad {
                id: inner
                onAccepted: (pin) => { const f = pinAsk.then; pinAsk.shut(); if (f) f(pin) }
                onCancelled: pinAsk.shut()
            }
        }
    }
}
