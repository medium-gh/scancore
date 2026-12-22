import QtQuick
import Scancore

// Settings on the TV: the categories in a card at the left, the one the
// remote is on at the right. Profiles, the look and playback are the TV's
// own rows; the rest are the app's own panes, inside the right side.
TvStage {
    id: settings
    anchors.fill: parent

    property var tv: null
    property string section: "settings"
    readonly property bool ready: true
    readonly property Item remoteBoundary: classicPane ? paneLoader.item : null
    readonly property bool wantsBar: false

    readonly property var tints: ({ violet: "#a78bfa", sky: "#38bdf8", rose: "#fb7185", indigo: "#818cf8", emerald: "#34d399",
                                    green: "#4ade80", amber: "#fbbf24", mono: "#a3a3ab" })
    readonly property var cats: [
        { group: qsTr("You") },
        { key: "profiles", label: qsTr("Profiles"), icon: "users", tint: "violet" },
        { key: "account", label: qsTr("Account"), icon: "user", tint: "violet", pane: "ProfileSettings.qml" },
        { key: "sync", label: qsTr("Sync"), icon: "cloud", tint: "sky", pane: "AccountSettings.qml" },
        { key: "privacy", label: qsTr("Privacy"), icon: "lock", tint: "rose", pane: "PrivacySettings.qml" },
        { group: qsTr("Look and feel") },
        { key: "look", label: qsTr("Look"), icon: "palette", tint: "violet" },
        { group: qsTr("Watching") },
        { key: "shows", label: qsTranslate("ShowsPage", "Shows"), icon: "tv", tint: "rose" },
        { key: "library", label: qsTr("Library"), icon: "library", tint: "green", pane: "LibrarySettings.qml" },
        { group: qsTr("Sources and data") },
        { key: "connections", label: qsTr("Connections"), icon: "link", tint: "emerald", pane: "ConnectionsSettings.qml" },
        { key: "sources", label: qsTr("Sources"), icon: "globe", tint: "amber", pane: "SourcesSettings.qml" },
        { key: "storage", label: qsTr("Storage"), icon: "hard-drive", tint: "mono", pane: "StorageSettings.qml" },
        { key: "about", label: qsTr("About"), icon: "info", tint: "mono", pane: "AboutSettings.qml" }
    ]
    readonly property var navItems: cats.filter(c => c.key)
    property string cat: "profiles"
    readonly property var catInfo: navItems.find(c => c.key === cat) || navItems[0]
    readonly property bool classicPane: !!catInfo.pane

    // ------------------------------------------------------------ rows
    readonly property var levels: [qsTr("All titles"), qsTr("No 18+"), qsTr("Kids")]
    readonly property var accentNames: Theme.accentNames
    function accentColor(name) { const a = Theme.accents[name]; return a ? a.dark : "#f2f2f3" }
    readonly property var subtitleSizes: [{ value: 0.8, label: qsTr("Small"), sample: 20 }, { value: 1, label: qsTr("Normal"), sample: 26 },
                                          { value: 1.25, label: qsTr("Large"), sample: 32 }, { value: 1.5, label: qsTr("Huge"), sample: 38 }]

    readonly property var groups: {
        if (cat !== "profiles") App.dependOn(App.settingsRevision)
        switch (cat) {
        case "profiles":
            return [{ label: qsTr("Who watches here"), rows: Profiles.list.map(p => ({
                        kind: "person", label: p.name || qsTr("Main"), person: p, locked: p.locked === true,
                        chip: p.maturity === 2 ? qsTr("Kids") : "",
                        sub: [p.active ? qsTr("In use") : "", p.maturity === 1 ? settings.levels[1] : p.maturity === 0 ? settings.levels[0] : ""].filter(Boolean).join(" · "),
                        run: () => settings.tv && settings.tv.editProfile(p) }))
                        .concat(Profiles.list.length < 6 && (!Profiles.restricted || Profiles.canManage)
                                ? [{ kind: "action", label: qsTr("Add a profile"), icon: "plus", tint: "mono", run: () => settings.tv && settings.tv.editProfile(null) }] : []) },
                    { label: qsTr("At start"), rows: [{ kind: "toggle", label: qsTr("Ask who’s watching"), icon: "users", tint: "mono",
                        get: () => Profiles.askOnStart, set: (v) => Profiles.askOnStart = v }] }]
        case "look":
            return [{ label: qsTr("Look"), rows: [
                        { kind: "swatches", label: qsTr("Accent"), icon: "star", tint: "mono",
                          colors: settings.accentNames.map(settings.accentColor),
                          get: () => Math.max(0, settings.accentNames.indexOf(App.settings.accent || "mono")),
                          set: (i) => App.setSetting("accent", settings.accentNames[i]) },
                        { kind: "toggle", label: qsTr("Reduce motion"), icon: "sliders-horizontal", tint: "mono",
                          get: () => App.settings.reducedMotion === true, set: (v) => App.setSetting("reducedMotion", v) }] }]
        case "shows":
            return [{ label: qsTr("Playback"), rows: [
                        { kind: "toggle", label: qsTr("Next episode"), icon: "skip-forward", tint: "mono",
                          get: () => App.settings.autoNext !== false, set: (v) => App.setSetting("autoNext", v) },
                        { kind: "segmented", label: qsTr("Countdown"), icon: "clock", tint: "mono", choices: ["3s", "8s", "15s"], values: [3, 8, 15],
                          get: () => Math.max(0, [3, 8, 15].indexOf(Number(App.settings.nextCountdown) || 8)),
                          set: (i) => App.setSetting("nextCountdown", [3, 8, 15][i]) },
                        { kind: "toggle", label: qsTr("Skip intros"), icon: "rotate-cw", tint: "mono",
                          get: () => App.settings.autoSkip === true, set: (v) => App.setSetting("autoSkip", v) },
                        { kind: "toggle", label: qsTr("Skip endings"), icon: "skip-forward", tint: "mono",
                          get: () => App.settings.autoSkipEndings === true, set: (v) => App.setSetting("autoSkipEndings", v) },
                        { kind: "toggle", label: qsTr("Software decoding"), icon: "sliders-horizontal", tint: "mono",
                          get: () => App.settings.playerHwdec === "off", set: (v) => App.setSetting("playerHwdec", v ? "off" : "copy") },
                        { kind: "choice", label: qsTr("Quality"), icon: "layout-grid", tint: "mono", options: VideoPrefs.heights,
                          get: () => Number(App.settings.animeQuality) || 0, set: (v) => App.setSetting("animeQuality", v) },
                        { kind: "choice", label: qsTr("Audio"), icon: "languages", tint: "mono", options: VideoPrefs.languages,
                          get: () => App.settings.animeAudio || "", set: (v) => App.setSetting("animeAudio", v) }] },
                    { label: qsTr("Subtitles"), rows: [
                        { kind: "choice", label: qsTr("Size"), icon: "type", tint: "mono", options: settings.subtitleSizes, preview: true,
                          get: () => Number(App.settings.subtitleScale) || 1, set: (v) => App.setSetting("subtitleScale", v) },
                        { kind: "choice", label: qsTr("Colour"), icon: "palette", tint: "mono",
                          options: [{ value: "#ffffff", label: qsTr("White") }, { value: "#ffe14d", label: qsTr("Yellow") }, { value: "#b8f5ff", label: qsTr("Light blue") }],
                          get: () => App.settings.subtitleColor || "#ffffff", set: (v) => App.setSetting("subtitleColor", v) }] }]
        }
        return []
    }
    readonly property var flatRows: { const out = []; for (const g of groups) for (const r of g.rows) out.push(r); return out }
    function valueLabel(r) {
        if (r.kind !== "choice") return ""
        const v = r.get()
        return ((r.options || []).find(o => o.value === v) || {}).label || ""
    }
    function runRow(r) {
        switch (r.kind) {
        case "toggle": r.set(!r.get()); break
        case "swatches": r.set((r.get() + 1) % r.colors.length); break
        case "segmented": r.set((r.get() + 1) % r.choices.length); break
        case "choice":
            sheet.show({ kicker: catInfo.label, title: r.label, options: r.options, selected: r.get(), light: !!r.preview,
                         preview: r.preview ? (v) => settings.previewScale = v : null,
                         onPick: (v) => { r.set(v); settings.previewScale = 0 } })
            if (r.preview) previewScale = r.get()
            break
        default: if (r.run) r.run()
        }
    }
    // The subtitle size, shown live while it is picked.
    property real previewScale: 0

    // ------------------------------------------------------------ focus
    // "nav" or "pane".
    property string zone: "nav"
    property int navAt: 1
    property int rowAt: 0
    function focusIn() {
        if (zone === "pane") {
            if (classicPane) {
                if (paneLoader.status === Loader.Loading) return
                if (paneLoader.item && Router.shell && Router.shell.focusFirst(paneLoader.item)) return
                zone = "nav"
            } else {
                const r = rowStop(rowAt)
                if (r) { r.forceActiveFocus(); return }
                zone = "nav"
            }
        }
        navStops.itemAt(navAt).focusEntry()
    }
    function rowStop(i) {
        let n = 0
        for (let g = 0; g < groupRepeater.count; ++g) {
            const group = groupRepeater.itemAt(g)
            if (!group) continue
            const rows = group.rowRepeater
            if (i < n + rows.count) return rows.itemAt(i - n)
            n += rows.count
        }
        return null
    }
    function toTop() { zone = "nav"; focusIn() }
    readonly property bool signedIn: Account.signedIn
    onSignedInChanged: {
        if (visible && cat === "account" && zone === "pane" && tv && tv.page === settings)
            Qt.callLater(focusIn)
    }
    function jump() {
        const i = cats.findIndex(c => c.key && c.key === Router.settingsJump)
        if (i < 0 || !visible) return
        Router.settingsJump = ""
        navAt = i
        cat = cats[i].key
        rowAt = 0
        toTop()
    }
    Component.onCompleted: Qt.callLater(jump)
    onVisibleChanged: if (visible) Qt.callLater(jump)
    Connections {
        target: Router
        function onSettingsJumpChanged() { if (Router.settingsJump) Qt.callLater(settings.jump) }
    }
    onGroupsChanged: {
        if (!classicPane && zone === "pane" && tv?.phase === "app" && tv.page === settings)
            Qt.callLater(focusIn)
    }
    function shownAgain() { enter(0); Qt.callLater(focusIn) }
    function enterFromStart() { shownAgain() }
    function back() {
        if (sheet.visible) { sheet.close(); previewScale = 0; return true }
        if (zone === "pane") { zone = "nav"; focusIn(); return true }
        return false
    }

    Keys.onPressed: (event) => {
        if (zone === "nav") {
            switch (event.key) {
            case Qt.Key_Up: case Qt.Key_Down: {
                const d = event.key === Qt.Key_Up ? -1 : 1
                let i = navAt + d
                while (i >= 0 && i < cats.length && !cats[i].key) i += d
                if (i >= 0 && i < cats.length) { navAt = i; cat = cats[i].key; rowAt = 0; focusIn() }
                break
            }
            case Qt.Key_Right: zone = "pane"; focusIn(); break
            default: return
            }
            event.accepted = true
            return
        }
        if (classicPane) {
            // The app's own pane: Left at its edge goes back to the categories.
            // The D-pad stays inside it: searched from the whole shell, Down
            // went to Home's covers under these screens.
            const dirs = { [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down" }
            const dir = dirs[event.key]
            if (dir === undefined || !Router.shell) return
            if (!paneLoader.item) {
                zone = "nav"
                focusIn()
                event.accepted = true
                return
            }
            if (!Router.shell.moveFocus(dir, paneLoader.item) && dir === "left") { zone = "nav"; focusIn() }
            event.accepted = true
            return
        }
        switch (event.key) {
        case Qt.Key_Up: if (rowAt > 0) { rowAt--; focusIn() } break
        case Qt.Key_Down: if (rowAt < flatRows.length - 1) { rowAt++; focusIn() } break
        case Qt.Key_Left: zone = "nav"; focusIn(); break
        default: return
        }
        event.accepted = true
    }

    // ------------------------------------------------------------ nav
    Rectangle {
        x: 96
        y: 56
        width: 470
        height: parent.height - 112
        radius: 30
        color: Tv.surface
        border.width: 1.5
        border.color: Tv.border
        opacity: settings.rise(0)
        transform: Translate { y: settings.lift(0) }

        Column {
            x: 18
            y: 30
            width: parent.width - 36
            Text {
                leftPadding: 14
                bottomPadding: 14
                text: qsTr("Settings")
                color: Tv.text
                font.family: Tv.display
                font.pixelSize: 44
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
            Repeater {
                id: navStops
                model: settings.cats
                Item {
                    id: navEntry
                    required property var modelData
                    required property int index
                    width: parent.width
                    height: modelData.group ? 48 : 54
                    function focusEntry() { navButton.forceActiveFocus() }
                    Text {
                        visible: !!navEntry.modelData.group
                        x: 14
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 8
                        text: String(navEntry.modelData.group || "").toUpperCase()
                        color: Tv.textFaint
                        font.family: Tv.sans
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        font.variableAxes: ({ "wght": 600 })
                        font.letterSpacing: 15 * 0.12
                    }
                    TvControl {
                        id: navButton
                        visible: !navEntry.modelData.group
                        anchors.fill: parent
                        readonly property bool isCurrent: settings.cat === navEntry.modelData.key
                        readonly property bool lit: focused || (isCurrent && settings.zone === "nav" && !settings.activeFocus)
                        readonly property color tint: settings.tints[navEntry.modelData.tint || "mono"] || "#a3a3ab"
                        onActiveFocusChanged: if (activeFocus) { settings.zone = "nav"; settings.navAt = navEntry.index; settings.cat = navEntry.modelData.key }
                        onActivated: { settings.zone = "pane"; settings.focusIn() }
                        Rectangle {
                            anchors.fill: parent
                            radius: 27
                            color: navButton.focused ? Tv.focus : navButton.isCurrent ? Tv.surface3 : "transparent"
                            Behavior on color { ColorAnimation { duration: Tv.quick } }
                        }
                        Row {
                            x: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 16
                            Rectangle {
                                width: 36
                                height: 36
                                radius: 18
                                color: navButton.focused ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(navButton.tint.r, navButton.tint.g, navButton.tint.b, 0.14)
                                Icon { anchors.centerIn: parent; name: navEntry.modelData.icon || "settings"; size: 19; color: navButton.focused ? Tv.focusInk : navButton.tint }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: navEntry.modelData.label || ""
                                color: navButton.focused ? Tv.focusInk : Tv.text
                                font.family: Tv.sans
                                font.pixelSize: 22
                                font.weight: Font.DemiBold
                                font.variableAxes: ({ "wght": 600 })
                            }
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ pane
    Item {
        id: pane
        x: 640
        y: 56
        width: parent.width - 640 - 120
        height: parent.height - 56
        opacity: settings.rise(90)
        transform: Translate { y: settings.lift(90) }

        // A new category: its pane comes in a little from the right.
        property real swap: 1
        Connections {
            target: settings
            function onCatChanged() { paneSwap.restart() }
        }
        NumberAnimation { id: paneSwap; target: pane; property: "swap"; from: 0; to: 1; duration: Tv.ms(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }

        Row {
            id: header
            height: 100
            spacing: 26
            opacity: pane.swap
            transform: Translate { x: 16 * (1 - pane.swap) }
            readonly property color tint: settings.tints[settings.catInfo.tint] || "#a3a3ab"
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 88
                height: 88
                radius: 44
                color: Qt.rgba(header.tint.r, header.tint.g, header.tint.b, 0.14)
                Icon { anchors.centerIn: parent; name: settings.catInfo.icon; size: 40; color: header.tint }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: settings.catInfo.label
                color: Tv.text
                font.family: Tv.display
                font.pixelSize: 48
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
        }

        // The TV's own rows.
        Flickable {
            id: rowsFlick
            visible: !settings.classicPane
            y: 120
            width: parent.width
            height: parent.height - 120
            contentHeight: groupsColumn.height + 60
            interactive: false
            clip: true
            topMargin: 14
            opacity: pane.swap
            transform: Translate { x: 16 * (1 - pane.swap) }
            Behavior on contentY { NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            Column {
                id: groupsColumn
                width: parent.width
                spacing: 34
                Repeater {
                    id: groupRepeater
                    model: settings.groups
                    TvGroup {
                        id: group
                        required property var modelData
                        required property int index
                        property alias rowRepeater: rowRep
                        width: groupsColumn.width
                        label: modelData.label
                        Repeater {
                            id: rowRep
                            model: group.modelData.rows
                            TvRow {
                                id: row
                                required property var modelData
                                required property int index
                                width: groupsColumn.width - 16
                                label: modelData.label
                                sub: modelData.sub || ""
                                icon: modelData.icon || ""
                                tint: settings.tints[modelData.tint || "mono"] || "#a3a3ab"
                                person: modelData.person || null
                                chip: modelData.chip || ""
                                locked: !!modelData.locked
                                kind: modelData.kind === "toggle" || modelData.kind === "swatches" || modelData.kind === "segmented" ? modelData.kind
                                    : modelData.kind === "choice" || modelData.kind === "person" ? "value" : "action"
                                value: settings.valueLabel(modelData)
                                checked: { App.dependOn(App.settingsRevision); return modelData.kind === "toggle" ? modelData.get() : false }
                                swatches: modelData.colors || []
                                swatch: { App.dependOn(App.settingsRevision); return modelData.kind === "swatches" ? modelData.get() : 0 }
                                choices: modelData.choices || []
                                choice: { App.dependOn(App.settingsRevision); return modelData.kind === "segmented" ? modelData.get() : 0 }
                                onStepped: (d) => modelData.set(modelData.get() + d)
                                onActivated: settings.runRow(modelData)
                                onActiveFocusChanged: if (activeFocus) {
                                    settings.zone = "pane"
                                    // By place: the model hands each row a copy of its entry.
                                    let at = row.index
                                    for (let g = 0; g < group.index; ++g) at += settings.groups[g].rows.length
                                    settings.rowAt = at
                                    const p = row.mapToItem(groupsColumn, 0, 0)
                                    if (p.y - 60 < rowsFlick.contentY) rowsFlick.contentY = Math.max(-14, p.y - 60)
                                    else if (p.y + row.height + 60 > rowsFlick.contentY + rowsFlick.height)
                                        rowsFlick.contentY = p.y + row.height + 60 - rowsFlick.height
                                }
                            }
                        }
                    }
                }
            }
        }

        // The app's own pane, at the screen's own size.
        Item {
            visible: settings.classicPane
            y: 120
            width: parent.width
            height: parent.height - 120
            clip: true
            Item {
                width: parent.width * Tv.unit
                height: parent.height * Tv.unit
                scale: 1 / Tv.unit
                transformOrigin: Item.TopLeft
                // Panes are plain columns: scrolled here, by the remote moving
                // down them (the focus scrolls its view).
                Flickable {
                    id: paneFlick
                    anchors.fill: parent
                    contentWidth: width
                    contentHeight: paneLoader.height
                    bottomMargin: 80
                    interactive: false
                    boundsBehavior: Flickable.StopAtBounds
                    Behavior on contentY { NumberAnimation { duration: Tv.move; easing.type: Easing.OutCubic } }
                    Loader {
                        id: paneLoader
                        width: paneFlick.width
                        asynchronous: true
                        active: settings.classicPane
                        source: settings.classicPane ? Qt.resolvedUrl("../settings/" + settings.catInfo.pane) : ""
                        onLoaded: {
                            if (item.showHeader !== undefined) item.showHeader = false
                            paneFlick.contentY = 0
                            if (settings.visible && settings.zone === "pane") Qt.callLater(settings.focusIn)
                        }
                    }
                }
            }
        }
    }

    // The subtitle size picked: a line of subtitles at that size, on a
    // dark screen of its own beside the sheet.
    Rectangle {
        id: subPreview
        visible: opacity > 0
        opacity: settings.previewScale > 0 && sheet.visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tv.move } }
        z: 60
        x: 96
        width: parent.width - 680 - 96
        height: 300
        y: parent.height - height - 56
        radius: 28
        color: "#000000"
        border.width: 1.5
        border.color: Tv.border
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 48
            width: parent.width - 80
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: qsTr("I'll have the medicine ready by dawn.")
            color: App.settings.subtitleColor || "#ffffff"
            style: Text.Outline
            styleColor: "#000000"
            font.family: Tv.sans
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.pixelSize: Math.round(44 * Math.max(0.5, settings.previewScale))
            Behavior on font.pixelSize { NumberAnimation { duration: Tv.move } }
        }
    }

    TvSheet { id: sheet; onDismissed: settings.previewScale = 0 }
}
