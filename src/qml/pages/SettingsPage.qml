import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Settings. Phones: tiles you can use without opening them, and each
// category on its own page (SettingsDetail.qml). Wide windows: the
// categories on a rail, the one chosen beside it, and quick switches with
// what changed lately on the right. Search finds single settings and
// changes simple ones in place; every change can be undone.
Item {
    id: page

    // keywords: what the category list's search also finds it by.
    readonly property var allSections: [
        { key: "account", file: "ProfileSettings.qml", title: qsTr("Account"), icon: "user-round", tint: "violet",
          keywords: "account sign in login password username privacy block plus sign out delete avatar banner" },
        { key: "sync", file: "AccountSettings.qml", title: qsTr("Sync"), icon: "cloud", tint: "sky",
          keywords: "sync scancore.onl website login server self host own database webdav nextcloud owncloud synology folder syncthing dropbox onedrive devices" },
        { key: "profiles", file: "ProfilesSettings.qml", title: qsTr("Profiles"), icon: "users", tint: "violet",
          keywords: "profile profiles family kids children people users switch who is reading separate library" },
        { key: "connections", file: "ConnectionsSettings.qml", title: qsTr("Connections"), icon: "link", tint: "emerald",
          keywords: "anilist myanimelist mal comick tracking tracker list discord rich presence status import tachibk proto.gz zip backup export xml bring library" },
        { key: "theme", file: "ThemeSettings.qml", title: qsTr("Theme"), icon: "palette", tint: "violet",
          keywords: "dark light black system custom colour color accent wheel background picture image gif wallpaper transparency transparent opacity panels export import sct share" },
        { key: "home", file: "HomeSettings.qml", title: qsTr("Home"), icon: "house", tint: "indigo",
          keywords: "home layout sections order hide show greeting title columns spacing cover shape background list grid row reset" },
        { key: "interface", file: "InterfaceSettings.qml", title: qsTr("Interface"), icon: "layout-grid", tint: "indigo",
          keywords: "language translation idioma langue bahasa idioma sidebar dock rail floating navigation left right top bottom text size font cover animation motion speed reduce start page" },
        { key: "accessibility", file: "AccessibilitySettings.qml", title: qsTr("Accessibility"), icon: "hand", tint: "emerald",
          keywords: "accessibility text size font reduced motion speed eink e-ink refresh rate keep awake volume keys highlight read aloud tts" },
        { key: "keyboard", file: "KeyboardSettings.qml", title: qsTr("Keyboard"), icon: "keyboard", tint: "mono",
          keywords: "keys shortcuts keybinds hotkeys bindings key profiles per series", desktop: true },
        { key: "reading", file: "ReadingSettings.qml", title: qsTr("Reading"), icon: "book-open", tint: "ember",
          keywords: "comic novel reader strip pages direction width gap font size line spacing justify sepia paper" },
        { key: "anime", file: "AnimeSettings.qml", title: qsTranslate("ShowsPage", "Shows"), icon: "tv", tint: "rose",
          keywords: "player next episode autoplay countdown skip intro ending recap" },
        { key: "library", file: "LibrarySettings.qml", title: qsTr("Library"), icon: "library", tint: "green",
          keywords: "updates new chapters check notifications tray background" },
        { key: "notifications", file: "NotificationsSettings.qml", title: qsTr("Notifications"), icon: "bell", tint: "amber",
          keywords: "notifications alerts digest announcements update checks wifi unmetered charging android permission" },
        { key: "privacy", file: "PrivacySettings.qml", title: qsTr("Privacy"), icon: "lock", tint: "rose",
          keywords: "anonymous comments replies reviews local-only cloud sync library incognito private history lock pin password fingerprint face biometric security" },
        { key: "sources", file: "SourcesSettings.qml", title: qsTr("Sources"), icon: "globe", tint: "amber",
          keywords: "sites nsfw manifest novel pack extensions search global selected selective catalogue comick anilist pinned" },
        { key: "storage", file: "StorageSettings.qml", title: qsTr("Storage"), icon: "hard-drive", tint: "mono",
          keywords: "cache downloads folder backup restore export data" },
        { key: "advanced", file: "AdvancedSettings.qml", title: qsTr("Advanced"), icon: "settings", tint: "mono",
          keywords: "advanced cache clear preload hwdec video decoding sharpen anime4k stream wait tray data folder downloads version reset layouts visual style" },
        { key: "about", file: "AboutSettings.qml", title: qsTr("About"), icon: "info", tint: "mono",
          keywords: "version updates help licence discord welcome" }
    ]
    readonly property var sections: allSections.filter(s => !s.desktop || !App.mobile)
    // The rail's groups.
    readonly property var railGroups: [
        { title: qsTr("You"), keys: ["account", "sync", "profiles", "privacy"] },
        { title: qsTr("Look and feel"), keys: ["theme", "home", "interface", "accessibility", "keyboard"] },
        { title: qsTr("Reading and watching"), keys: ["reading", "anime", "library", "notifications"] },
        { title: qsTr("Sources and data"), keys: ["connections", "sources", "storage", "advanced", "about"] }
    ]

    function sectionFor(key) {
        for (const s of sections)
            if (s.key === key) return s
        return null
    }

    function tint(name) {
        if (name === "green") return Theme.success
        if (name === "amber") return Theme.warning
        if (name === "mono" || !Theme.accents[name]) return Theme.textMuted
        return Theme.dark ? Theme.accents[name].dark : Theme.accents[name].light
    }
    // Search results carry their category's colour.
    readonly property var searchSections: sections.map(s => Object.assign({}, s, { tint: tint(s.tint) }))

    // One line under each category.
    function summary(key) {
        App.dependOn(App.settingsRevision)
        switch (key) {
        case "theme": {
            const theme = { system: qsTr("System"), light: qsTr("Light"), dark: qsTr("Dark"), black: qsTr("Black"), custom: qsTr("Custom") }[App.settings.theme] || qsTr("Dark")
            const style = Theme.visualStyle === "yugen" ? qsTr("Yugen") : Theme.visualStyle === "editorial" ? qsTr("Editorial") : ""
            return [theme, Router.shade(App.settings.accent), style].filter(Boolean).join(" · ")
        }
        case "home":
            return PageLayout.isArranged("home") ? qsTr("Custom section layout") : qsTr("Sections, greeting and card styles")
        case "interface": {
            const motion = App.settings.reducedMotion === true ? qsTr("Reduced motion") : { relaxed: qsTr("Relaxed motion"), snappy: qsTr("Snappy motion") }[App.settings.motionSpeed] || qsTr("Default motion")
            if (Theme.retro) return qsTr("Retro") + " · " + motion
            // (Phones have the bar along the bottom, whatever a computer has.)
            if (Theme.compact) return motion
            return ({ sidebar: qsTr("Sidebar"), floating: qsTr("Floating sidebar"), rail: qsTr("Icon rail"), dock: qsTr("Dock") }[App.settings.navStyle] || qsTr("Sidebar")) + " · " + motion
        }
        case "accessibility":
            return [App.settings.reducedMotion === true ? qsTr("Reduced motion") : "",
                    App.settings.eink === true ? qsTr("E-ink") : "",
                    Math.round(Theme.textScale * 100) + "%"].filter(Boolean).join(" · ")
        case "keyboard": {
            const changed = Object.keys(Keymap.changed).length
            return changed === 1 ? qsTr("1 shortcut changed") : changed ? qsTr("%1 shortcuts changed").arg(changed) : qsTr("Default shortcuts")
        }
        case "reading":
            return (App.settings.readerMode === "paged" ? qsTr("Pages") : qsTr("Vertical strip")) + " · "
                + ({ "Literata": qsTr("Serif"), "DM Sans": qsTr("Sans"), "Space Grotesk": qsTr("Grotesk") }[App.settings.novelFont] || qsTr("Serif"))
        case "anime": {
            const skin = PlayerLook.skin === "modern" ? qsTr("Modern") : PlayerLook.skin === "minimal" ? qsTr("Minimal") : ""
            return [App.settings.autoNext !== false ? qsTr("Auto-next") : "", App.settings.autoSkip === true || App.settings.autoSkipEndings === true ? qsTr("Auto-skip") : "", skin].filter(Boolean).join(" · ") || qsTr("Playback")
        }
        case "privacy":
            App.dependOn(Lock.enabled)
            return [App.settings.incognito === true ? qsTr("Incognito on") : qsTr("Incognito off"),
                    Lock.enabled ? qsTr("locked with a PIN") : qsTr("no app lock")].join(" · ")
        case "library": {
            const hours = App.settings.libraryCheckHours
            return hours > 0 ? qsTr("Checks every %1 h").arg(hours) : qsTr("Update checks off")
        }
        case "notifications":
            return App.settings.notifyUpdates === false ? qsTr("Update alerts off")
                : App.settings.notifyDigest === true ? qsTr("Digest alerts on") : qsTr("Update alerts on")
        case "connections": {
            const on = connected()
            return on.length ? on.map(s => s.label).join(" · ") : qsTr("Tracking and imports")
        }
        case "sources": return qsTr("Source list version ") + App.manifestVersion
        case "storage": return qsTr("Cache, downloads and backup")
        case "advanced": return qsTr("Cache, decoding and resets")
        case "about": return qsTr("Version ") + App.version
        }
        return ""
    }
    function connected() {
        return Trackers.services.filter(s => s.connected).map(s => ({ key: s.key, label: s.key === "comick" ? qsTr("Comick") : s.label, avatar: s.avatar || "" }))
            .concat(Presence.available && App.settings.discordPresence === true ? [{ key: "discord", label: qsTr("Discord"), avatar: "" }] : [])
    }

    // Quick switches (both layouts).
    readonly property var quick: {
        App.dependOn(App.settingsRevision)
        return [
            { label: qsTr("Dark theme"), icon: "moon", on: Theme.dark, run: () => App.setSetting("theme", Theme.dark ? "light" : "dark") },
            { label: qsTr("Incognito"), icon: "eye-off", on: App.settings.incognito === true, run: () => {
                const on = App.settings.incognito !== true
                App.setSetting("incognito", on)
                if (on) Presence.clear()
            } },
            { label: qsTr("Reduce motion"), icon: "zap", on: App.settings.reducedMotion === true, run: () => App.setSetting("reducedMotion", App.settings.reducedMotion !== true) },
            { label: qsTr("Auto-next"), icon: "skip-forward", on: App.settings.autoNext !== false, run: () => App.setSetting("autoNext", App.settings.autoNext === false) }
        ]
    }
    readonly property var textSizes: [0.92, 1, 1.1, 1.2]
    function stepText(by) {
        const at = textSizes.findIndex(v => Math.abs(v - Theme.textScale) < 0.01)
        const next = textSizes[Math.max(0, Math.min(textSizes.length - 1, (at < 0 ? 1 : at) + by))]
        if (Math.abs(next - Theme.textScale) > 0.001) App.setSetting("textScale", next)
    }
    function syncNow() {
        if (Sync.kind !== "") Sync.sync()
        else if (Account.signedIn) Account.sync()
    }
    readonly property bool syncing: Sync.kind !== "" ? Sync.syncing : Account.syncing
    readonly property string syncText: Sync.kind !== "" ? (Sync.syncing ? qsTr("Syncing…") : Sync.lastSync ? qsTr("Synced ") + Router.ago(Number(Sync.lastSync)) : Sync.location)
        : Account.signedIn ? (Account.syncing ? qsTr("Syncing…") : Account.lastSync ? qsTr("Synced ") + Router.ago(Number(Account.lastSync)) : String(Account.site).replace(/^https?:\/\//, "") + qsTr(" account"))
        : qsTr("Sync, friends and shared lists")

    // Storage, measured when Settings opens.
    property var cacheTask: App.cacheSize()
    property var downloadsTask: Downloads.sizeOnDisk()
    readonly property real cacheBytes: cacheTask && cacheTask.ok ? Number(cacheTask.result) : 0
    readonly property real cacheLimit: (App.settings.imageCacheMB || 1024) * 1024 * 1024
    property bool cacheCleared: false
    function clearCache() {
        App.clearCache()
        cacheCleared = true
        Router.toast(qsTr("Cache cleared"), "success")
        remeasure.start()
    }
    Timer { id: remeasure; interval: 800; onTriggered: page.cacheTask = App.cacheSize() }

    SettingsIndex { id: index }
    SettingsJournal {
        id: journal
        entries: index.entries
        active: Router.section === "settings"
        onRecorded: (entry) => {
            if (!page.showsLog)
                Router.toast(entry.title + " · " + entry.now, "info", { label: qsTr("Undo"), run: () => journal.undo(entry) })
        }
    }
    // The wide layout lists changes itself.
    property bool showsLog: false

    // Phones, tablets held upright and small windows: tiles, and a page each.
    readonly property bool tiled: Theme.compact || (width > 0 && width < 900)
    // From: the tile it opens from, which the page grows out of.
    function open(section, group, from) {
        Router.shell.push("pages/SettingsDetail.qml", { section: section, tint: page.tint(section.tint), focusGroup: group || "" }, null, null, from || null)
    }
    // Router.openSettings(category) on a phone: straight to that category,
    // once this page is the one showing (its stack is still being made on
    // the first visit).
    function jump() {
        const s = page.tiled && Router.settingsJump ? sectionFor(Router.settingsJump) : null
        Router.settingsJump = ""
        // Its own stack: Router.shell.push goes to the section showing, and
        // on the first visit this stack is not the section's item yet.
        if (s && page.StackView.view) Qt.callLater(() => page.StackView.view.push(Qt.resolvedUrl("SettingsDetail.qml"), { section: s, tint: page.tint(s.tint) }))
        else if (s) open(s)
    }
    StackView.onActivated: jump()
    Connections {
        target: Router
        function onSettingsJumpChanged() {
            if (!Router.settingsJump) return
            if (page.StackView.status === StackView.Active || !page.tiled) page.jump()
            // Under another category: back to the list, which then opens it.
            else if (page.StackView.view) page.StackView.view.pop(page)
        }
    }

    Loader {
        anchors.fill: parent
        sourceComponent: page.tiled ? phoneLayout : wideLayout
    }

    // ------------------------------------------------------------ pieces

    // A small heading over a group of tiles.
    component Heading: Text {
        topPadding: 24
        bottomPadding: 10
        leftPadding: 4
        color: Theme.text
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd + 1
        font.weight: Font.DemiBold
    }

    // A tile that opens its category; what is on it can be used in place.
    component Tile: Rectangle {
        id: tile
        required property string actionName
        signal opened()
        property alias pressed: cover.pressed
        radius: Math.round(22 * Theme.roundness)
        // The card a page grows out of (PageStack.pushFrom).
        readonly property color growColor: Theme.glass ? Theme.alpha(Theme.surface, 0.5) : Theme.surface
        color: Theme.glass ? "transparent" : cover.pressed ? Theme.surface2 : Theme.surface
        border.width: Theme.glass ? 0 : 1
        border.color: Theme.border
        Behavior on color { ColorAnimation { duration: Motion.fast } }
        GlassCard { radius: tile.radius; tint: 0.5 }
        AbstractButton {
            id: cover
            Accessible.name: tile.actionName
            focusPolicy: Qt.StrongFocus
            anchors.fill: parent
            onClicked: tile.opened()
        }
    }

    component TileTitle: Text {
        color: Theme.text
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd + 1
        font.weight: Font.DemiBold
        elide: Text.ElideRight
    }
    component TileNote: Text {
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textXs + 1
        elide: Text.ElideRight
    }

    // A quick switch: lit when on.
    component QuickTile: AbstractButton {
        id: qt
        property var item: ({})
        property bool small: false
        readonly property bool on: !!item.on
        height: small ? 64 : 76
        Accessible.name: item.label || ""
        Accessible.checkable: true
        Accessible.checked: on
        onClicked: item.run()
        scale: pressed ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: Motion.fast } }
        background: Rectangle {
            radius: Math.round((qt.small ? 18 : 22) * Theme.roundness)
            color: qt.on ? Theme.accent : Theme.glass ? "transparent" : Theme.surface
            border.width: qt.on || Theme.glass ? 0 : 1
            border.color: Theme.border
            Behavior on color { ColorAnimation { duration: Motion.normal } }
            GlassCard { visible: Theme.glass && !qt.on; radius: parent.radius; tint: 0.5 }
        }
        contentItem: Item {
            Icon {
                x: qt.small ? 12 : 14
                y: qt.small ? 10 : 12
                name: qt.item.icon || ""
                size: qt.small ? 18 : 20
                color: qt.on ? Theme.accentInk : Theme.text
            }
            Rectangle {
                visible: !qt.small
                x: parent.width - 22
                y: 18
                width: 8
                height: 8
                radius: 4
                color: qt.on ? Theme.accentInk : Theme.surface3
            }
            Text {
                x: qt.small ? 12 : 14
                anchors.bottom: parent.bottom
                anchors.bottomMargin: qt.small ? 10 : 12
                width: parent.width - 2 * x
                text: qt.item.label || ""
                color: qt.on ? Theme.accentInk : Theme.text
                font.family: Theme.fontSans
                font.pixelSize: qt.small ? Theme.textSm : Theme.textMd
                font.weight: Font.DemiBold
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Theme.textXs
                elide: Text.ElideRight
            }
        }
    }

    // The account's picture (or its first letter).
    component Avatar: Rectangle {
        id: avatar
        radius: width / 2
        color: Account.signedIn ? Theme.accent : Theme.alpha(page.tint("sky"), 0.14)
        Text {
            anchors.centerIn: parent
            visible: Account.signedIn
            text: String(Account.user.username || Account.user.email || "?").slice(0, 1).toUpperCase()
            color: Theme.accentInk
            font.family: Theme.fontDisplay
            font.pixelSize: avatar.width * 0.42
            font.weight: Font.Bold
        }
        Icon { anchors.centerIn: parent; visible: !Account.signedIn; name: "user-round"; size: avatar.width * 0.4; color: page.tint("sky") }
        Cover {
            anchors.fill: parent
            readonly property string url: String(Account.user.avatar || "")
            visible: Account.signedIn && url.length > 0 && ready
            source: Account.signedIn && url.length > 0 ? (url.startsWith("/") ? Account.site + url : url) : ""
            radius: avatar.radius
        }
        ProfileAvatar {
            anchors.fill: parent
            visible: Account.signedIn && !!Account.user.frame
            url: String(Account.user.avatar || "")
            name: Account.user.username || Account.user.email || ""
            frame: Account.user.frame || ""
            tint: Theme.accent
        }
    }

    // Recent changes, each with Undo.
    component ChangeLog: Column {
        id: changes
        Repeater {
            model: journal.log
            Item {
                id: change
                required property var modelData
                required property int index
                width: changes.width
                height: 54
                Rectangle { visible: change.index > 0; width: parent.width; height: 1; color: Theme.border }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - undo.width - 10
                    spacing: 2
                    Text {
                        width: parent.width
                        text: change.modelData.title
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: change.modelData.change
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs + 1
                        elide: Text.ElideRight
                    }
                }
                ScButton {
                    id: undo
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Undo")
                    onClicked: journal.undo(change.modelData)
                }
            }
        }
        Text {
            visible: journal.log.length === 0
            topPadding: 6
            text: qsTr("Nothing yet")
            color: Theme.textFaint
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }
    }

    // ------------------------------------------------------------ wide

    Component {
        id: wideLayout
        Item {
            id: wide
            readonly property bool roomy: width >= 1080
            readonly property int railWidth: width >= 1240 ? 268 : width >= 1000 ? 240 : 220
            readonly property int sideWidth: 276
            readonly property string currentKey: page.sectionFor(App.settings.settingsCategory) ? App.settings.settingsCategory : "account"
            readonly property var current: page.sectionFor(currentKey) || page.sections[0]
            property string query: ""
            property string focusGroup: ""
            readonly property bool searching: query.trim().length > 0
            Component.onCompleted: page.showsLog = Qt.binding(() => wide.roomy)
            Component.onDestruction: page.showsLog = false

            function show(key, group) {
                focusGroup = group || ""
                if (searchField.text) searchField.text = ""
                if (key === currentKey) { if (focusGroup) chips.show(focusGroup); return }
                App.setSetting("settingsCategory", key)
            }

            // The rail.
            Rectangle {
                id: rail
                x: 20
                y: 20
                width: wide.railWidth
                height: wide.height - 40
                radius: Math.round(26 * Theme.roundness)
                color: Theme.glass ? "transparent" : Theme.sidebar
                border.width: Theme.glass ? 0 : 1
                border.color: Theme.border
                GlassCard { radius: rail.radius; tint: 0.6 }

                Column {
                    id: railHead
                    x: 18
                    y: 22
                    width: rail.width - 36
                    spacing: 14
                    Row {
                        width: parent.width
                        spacing: 8
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Settings")
                            color: Theme.text
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.text2xl + 2
                            font.weight: Font.DemiBold
                            font.letterSpacing: -0.5
                        }
                        Rectangle {
                            visible: journal.log.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(22, railBadgeText.implicitWidth + 12)
                            height: 22
                            radius: 11
                            color: Theme.alpha(Theme.accent, 0.16)
                            Accessible.role: Accessible.StaticText
                            Accessible.name: qsTr("%1 recent changes").arg(journal.log.length)
                            Text {
                                id: railBadgeText
                                anchors.centerIn: parent
                                text: String(journal.log.length)
                                color: Theme.accent
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                    SearchField {
                        id: searchField
                        width: parent.width
                        placeholderText: qsTr("Find any setting")
                        onTextChanged: wide.query = text
                        onSubmitted: if (results.results.length > 0) {
                            results.saveRecent(wide.query)
                            const r = results.results[0]
                            wide.show(r.e.cat, r.e.group ? qsTranslate(r.e.groupCtx, r.e.group) : "")
                        }
                    }
                }

                // Scrolls when the categories do not fit (a TV's screen is
                // only about 540 points high).
                SmoothFlickable {
                    id: navFlick
                    x: 10
                    y: railHead.y + railHead.height + 8
                    width: rail.width - 20
                    height: rail.height - y - 10
                    contentHeight: nav.height + 14
                    clip: true

                    Column {
                        id: nav
                        width: navFlick.width
                        Repeater {
                            model: page.railGroups
                            Column {
                                id: railGroup
                                required property var modelData
                                width: nav.width
                                readonly property var items: modelData.keys.map(k => page.sectionFor(k)).filter(s => s)
                                visible: items.length > 0
                                Text {
                                    topPadding: 10
                                    bottomPadding: 4
                                    leftPadding: 10
                                    text: railGroup.modelData.title
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textXs + 1
                                    font.weight: Font.DemiBold
                                }
                                Repeater {
                                    model: railGroup.items
                                    AbstractButton {
                                        id: item
                                        required property var modelData
                                        readonly property bool active: wide.currentKey === modelData.key && !wide.searching
                                        readonly property color tint: page.tint(modelData.tint)
                                        width: nav.width
                                        height: 38
                                        hoverEnabled: true
                                        Accessible.name: modelData.title
                                        onClicked: wide.show(modelData.key)
                                        background: Rectangle {
                                            radius: 19
                                            color: item.active ? Theme.accent : item.hovered ? Theme.alpha(Theme.text, 0.05) : Theme.alpha(Theme.text, 0)
                                            Behavior on color { ColorAnimation { duration: Motion.normal } }
                                        }
                                        contentItem: Row {
                                            leftPadding: 8
                                            spacing: 11
                                            Rectangle {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 26
                                                height: 26
                                                radius: 13
                                                color: item.active ? Qt.rgba(0, 0, 0, 0.14) : Theme.alpha(item.tint, 0.14)
                                                Icon { anchors.centerIn: parent; name: item.modelData.icon; size: 15; color: item.active ? Theme.accentInk : item.tint }
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: nav.width - 60
                                                elide: Text.ElideRight
                                                text: item.modelData.title
                                                color: item.active ? Theme.accentInk : Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.textMd
                                                font.weight: Font.DemiBold
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // The category, or what search found.
            SmoothFlickable {
                id: flick
                x: rail.x + rail.width + 24
                width: wide.width - x - (wide.roomy ? wide.sideWidth + 40 : 20)
                height: wide.height
                contentHeight: (wide.searching ? found.y + found.height : pane.y + pane.height) + 80

                Column {
                    id: found
                    visible: wide.searching || (searchField.activeFocus && results.recentSearches.length > 0)
                    x: 8
                    y: 40
                    width: Math.min(flick.width - 16, 660)
                    spacing: 18
                    Text {
                        visible: wide.searching
                        width: parent.width
                        text: results.count ? qsTr("%1 settings match “%2”").arg(results.count).arg(wide.query.trim()) : qsTr("Nothing matches “%1”").arg(wide.query.trim())
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.text2xl
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    SettingsSearch {
                        id: results
                        width: parent.width
                        query: wide.query
                        entries: index.entries
                        sections: page.searchSections
                        onOpened: (cat, group) => wide.show(cat, group ? qsTranslate(results.entries.find(e => e.cat === cat && e.group === group)?.groupCtx || "", group) : "")
                        onSearchRequested: (text) => { searchField.text = text; searchField.forceActiveFocus() }
                        onClearRequested: { searchField.text = ""; searchField.forceActiveFocus() }
                    }
                }

                Item {
                    id: browse
                    visible: !wide.searching && !(searchField.activeFocus && results.recentSearches.length > 0)
                    width: flick.width
                    height: pane.y + pane.height

                    // Over a background picture: a panel behind the category.
                    Rectangle {
                        visible: Theme.layered && !Theme.glass
                        x: head.x - 20
                        y: head.y - 20
                        width: pane.width + 40
                        height: pane.y + pane.height - head.y + 40
                        radius: Theme.radiusXl
                        color: Theme.sidebar
                        border.width: 1
                        border.color: Theme.border
                    }

                    Text {
                        id: head
                        x: 8
                        y: 38
                        text: wide.current.title
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.text3xl - 2
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.5
                    }

                    Item {
                        id: chipSlot
                        y: head.y + head.height + 6
                        width: 1
                        height: chips.implicitHeight
                    }

                    Loader {
                        id: pane
                        x: 8
                        y: chipSlot.y + chipSlot.height + 8
                        width: Math.min(flick.width - 16, 660)
                        property string key: ""
                        onLoaded: {
                            reveal.restart()
                            if (wide.focusGroup) landing.restart()
                        }
                        Component.onCompleted: load()
                        function load() {
                            key = wide.current.key
                            setSource(Qt.resolvedUrl("../settings/" + wide.current.file), { tint: page.tint(wide.current.tint) })
                        }
                        Connections {
                            target: wide
                            function onCurrentKeyChanged() {
                                flick.scrollTo(0, false)
                                pane.load()
                            }
                        }
                        transform: Translate { id: shift }
                        ParallelAnimation {
                            id: reveal
                            NumberAnimation { target: pane; property: "opacity"; from: 0; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
                            NumberAnimation { target: shift; property: "y"; from: 14; to: 0; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
                        }
                    }
                }
            }
            Timer {
                id: landing
                interval: 260
                onTriggered: chips.show(wide.focusGroup)
            }

            SettingsChips {
                id: chips
                visible: !wide.searching && groups.length > 1
                x: flick.x + 8
                width: Math.min(flick.width - 16, 660)
                height: implicitHeight
                y: Math.max(0, chipSlot.y - flick.contentY)
                pane: pane.item
                flick: flick
            }

            // Quick switches and recent changes.
            Column {
                visible: wide.roomy
                x: wide.width - wide.sideWidth - 20
                y: 20
                width: wide.sideWidth
                height: wide.height - 40
                spacing: 14

                Rectangle {
                    id: quickCard
                    width: parent.width
                    height: quickColumn.height + 32
                    radius: Math.round(26 * Theme.roundness)
                    color: Theme.glass ? "transparent" : Theme.sidebar
                    border.width: Theme.glass ? 0 : 1
                    border.color: Theme.border
                    GlassCard { radius: quickCard.radius; tint: 0.6 }
                    Column {
                        id: quickColumn
                        x: 16
                        y: 16
                        width: parent.width - 32
                        Heading { topPadding: 0; leftPadding: 2; text: qsTr("Quick") }
                        Grid {
                            columns: 2
                            spacing: 8
                            Repeater {
                                model: page.quick
                                QuickTile {
                                    required property var modelData
                                    width: (quickColumn.width - 8) / 2
                                    small: true
                                    item: modelData
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    id: logCard
                    visible: journal.log.length > 0
                    width: parent.width
                    height: parent.height - quickCard.height - parent.spacing
                    radius: Math.round(26 * Theme.roundness)
                    color: Theme.glass ? "transparent" : Theme.sidebar
                    border.width: Theme.glass ? 0 : 1
                    border.color: Theme.border
                    GlassCard { radius: logCard.radius; tint: 0.6 }
                    Item {
                        id: logHead
                        x: 16
                        width: parent.width - 32
                        height: 44
                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Heading {
                                topPadding: 0
                                bottomPadding: 0
                                leftPadding: 2
                                anchors.verticalCenter: parent.verticalCenter
                                text: qsTr("Recently changed")
                            }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(20, logBadgeText.implicitWidth + 10)
                                height: 20
                                radius: 10
                                color: Theme.alpha(Theme.accent, 0.16)
                                Text {
                                    id: logBadgeText
                                    anchors.centerIn: parent
                                    text: String(journal.log.length)
                                    color: Theme.accent
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textXs
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                        ScButton {
                            visible: journal.log.length > 1
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            variant: "ghost"
                            text: qsTr("Undo all")
                            onClicked: {
                                journal.undoAll()
                                Router.toast(qsTr("All session changes undone"), "info")
                            }
                        }
                    }
                    SmoothFlickable {
                        x: 16
                        y: logHead.y + logHead.height
                        width: parent.width - 32
                        height: parent.height - y - 12
                        contentHeight: log.height
                        clip: true
                        ChangeLog { id: log; width: parent.width }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ phone

    Component {
        id: phoneLayout
        Item {
            id: phone
            property string query: ""
            readonly property bool searching: query.trim().length > 0
            readonly property real half: (list.width - 10) / 2

            SmoothFlickable {
                id: flick
                anchors.fill: parent
                contentHeight: list.height + 130

                Column {
                    id: list
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(720, parent.width - 2 * Theme.gutter)
                    spacing: 0

                    PageHeader {
                        x: -Theme.gutter
                        width: list.width + 2 * Theme.gutter
                        title: qsTr("Settings")
                    }

                    Row {
                        visible: journal.log.length > 0 && !phone.searching
                        width: parent.width
                        bottomPadding: 10
                        spacing: 8
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: phoneLogBadge.implicitWidth + 18
                            height: 26
                            radius: 13
                            color: Theme.alpha(Theme.accent, 0.14)
                            Accessible.role: Accessible.StaticText
                            Accessible.name: qsTr("%1 recent changes").arg(journal.log.length)
                            Text {
                                id: phoneLogBadge
                                anchors.centerIn: parent
                                text: journal.log.length === 1 ? qsTr("1 recent change") : qsTr("%1 recent changes").arg(journal.log.length)
                                color: Theme.accent
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs + 1
                                font.weight: Font.DemiBold
                            }
                        }
                        ScButton {
                            anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            variant: "ghost"
                            text: qsTr("Undo all")
                            onClicked: {
                                journal.undoAll()
                                Router.toast(qsTr("All session changes undone"), "info")
                            }
                        }
                    }

                    SearchField {
                        id: field
                        width: parent.width
                        large: true
                        placeholderText: qsTr("Find any setting")
                        onTextChanged: phone.query = text
                        onSubmitted: if (results.results.length > 0) results.saveRecent(phone.query)
                    }

                    // Ideas while the field is empty.
                    Flow {
                        visible: field.activeFocus && !phone.searching
                        width: parent.width
                        topPadding: 12
                        spacing: 8
                        Repeater {
                            model: [{ label: qsTranslate("ReadingSettings", "Page direction"), icon: "book-open" },
                                    { label: qsTr("Skip intros"), icon: "tv" },
                                    { label: qsTr("Wi-Fi"), icon: "library" },
                                    { label: qsTr("Font"), icon: "layout-grid" },
                                    { label: qsTr("Lock"), icon: "lock" }]
                            Chip {
                                required property var modelData
                                height: 36
                                text: modelData.label
                                iconName: modelData.icon
                                onClicked: field.text = modelData.label.toLowerCase()
                            }
                        }
                    }

                    // What search found (or recent searches while focused and empty).
                    Column {
                        visible: phone.searching || (field.activeFocus && results.recentSearches.length > 0)
                        width: parent.width
                        topPadding: 18
                        spacing: 10
                        Heading {
                            visible: phone.searching
                            topPadding: 0
                            bottomPadding: 0
                            text: results.count === 1 ? qsTr("1 setting") : qsTr("%1 settings").arg(results.count)
                        }
                        SettingsSearch {
                            id: results
                            width: parent.width
                            query: phone.query
                            entries: index.entries
                            sections: page.searchSections
                            onOpened: (cat, group) => {
                                const s = page.sectionFor(cat)
                                const e = results.entries.find(e => e.cat === cat && e.group === group)
                                if (s) page.open(s, group && e ? qsTranslate(e.groupCtx, group) : "")
                            }
                            onSearchRequested: (text) => { field.text = text; field.forceActiveFocus() }
                            onClearRequested: { field.text = ""; field.forceActiveFocus() }
                        }
                    }

                    Column {
                        id: tiles
                        visible: !phone.searching
                        width: parent.width
                        topPadding: 14

                        // The account, and syncing it.
                        Tile {
                            width: parent.width
                            height: 80
                            radius: Math.round(24 * Theme.roundness)
                            actionName: page.sectionFor("account")?.title || ""
                            onOpened: page.open(page.sectionFor("account"), "", this)
                            Rectangle {
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                width: 56
                                height: 56
                                radius: 28
                                color: "transparent"
                                border.width: 2
                                border.color: page.syncing ? Theme.accent : (Account.signedIn || Sync.kind !== "") ? Theme.success : "transparent"
                                Avatar { anchors.centerIn: parent; width: 48; height: 48 }
                            }
                            Column {
                                x: 82
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x - (Account.signedIn || Sync.kind !== "" ? 64 : 18)
                                spacing: 3
                                Text {
                                    width: parent.width
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: Theme.textSm
                                    text: Sync.kind === "webdav" ? qsTr("Syncing with WebDAV") : Sync.kind === "folder" ? qsTr("Syncing with a folder")
                                        : Account.signedIn ? (Account.user.username || Account.user.email) : qsTr("Sign in or create an account")
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textLg
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                TileNote { width: parent.width; text: page.syncText; font.pixelSize: Theme.textSm }
                            }
                            IconButton {
                                id: syncButton
                                visible: Account.signedIn || Sync.kind !== ""
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                diameter: 44
                                filled: true
                                iconName: "refresh-cw"
                                tip: qsTr("Sync now")
                                Accessible.name: tip
                                onClicked: page.syncNow()
                                RotationAnimator on rotation {
                                    running: page.syncing
                                    from: 0; to: 360; duration: 900
                                    loops: Animation.Infinite
                                    onRunningChanged: if (!running) syncButton.rotation = 0
                                }
                            }
                        }

                        Grid {
                            topPadding: 10
                            columns: 2
                            spacing: 10
                            Repeater {
                                model: page.quick
                                QuickTile {
                                    required property var modelData
                                    width: phone.half
                                    item: modelData
                                }
                            }
                        }

                        Heading { text: qsTr("Look and feel") }
                        Tile {
                            width: parent.width
                            height: themeCol.height + 28
                            actionName: page.sectionFor("theme")?.title || ""
                            onOpened: page.open(page.sectionFor("theme"), "", this)
                            Column {
                                id: themeCol
                                x: 14
                                y: 14
                                width: parent.width - 28
                                spacing: 12
                                Row {
                                    spacing: 10
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 32; height: 32; radius: 11
                                        color: Theme.alpha(page.tint("violet"), 0.14)
                                        Icon { anchors.centerIn: parent; name: "palette"; size: 17; color: page.tint("violet") }
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        TileTitle { text: qsTr("Theme") }
                                        TileNote { text: page.summary("theme") }
                                    }
                                }
                                Flow {
                                    width: parent.width
                                    spacing: 8
                                    Repeater {
                                        model: Theme.retro ? Theme.retroAccentNames : Theme.accentNames
                                        AbstractButton {
                                            id: swatch
                                            required property string modelData
                                            readonly property bool selected: (App.settings.accent || "mono") === modelData
                                            width: 30
                                            height: 30
                                            Accessible.name: Router.shade(modelData)
                                            onClicked: App.setSetting("accent", modelData)
                                            scale: selected ? 1.08 : 1
                                            Behavior on scale { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutBack } }
                                            background: Rectangle {
                                                radius: Theme.retro ? 0 : 15
                                                color: Theme.retro ? Theme.retroAccents[swatch.modelData]
                                                    : Theme.dark ? Theme.accents[swatch.modelData].dark : Theme.accents[swatch.modelData].light
                                                border.width: swatch.selected ? 2 : 0
                                                border.color: Theme.text
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        Row {
                            topPadding: 10
                            spacing: 10
                            Tile {
                                width: phone.half
                                height: 138
                                actionName: page.sectionFor("interface")?.title || ""
                                onOpened: page.open(page.sectionFor("interface"), "", this)
                                TileTitle { x: 14; y: 14; width: parent.width - 28; text: qsTr("Interface") }
                                Rectangle {
                                    x: 14
                                    y: 44
                                    width: navDots.width + 10
                                    height: 24
                                    radius: 12
                                    color: Theme.surface3
                                    Row {
                                        id: navDots
                                        anchors.centerIn: parent
                                        spacing: 5
                                        Rectangle { width: 26; height: 14; radius: 7; color: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
                                        Repeater { model: 3; Rectangle { width: 6; height: 6; radius: 3; color: Theme.textMuted; anchors.verticalCenter: parent.verticalCenter } }
                                    }
                                }
                                TileNote {
                                    x: 14
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 14
                                    width: parent.width - 28
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    text: page.summary("interface")
                                }
                            }
                            Tile {
                                width: phone.half
                                height: 138
                                actionName: qsTranslate("InterfaceSettings", "Size")
                                onOpened: page.open(page.sectionFor("interface"), qsTranslate("InterfaceSettings", "Size"), this)
                                TileTitle { x: 14; y: 14; width: parent.width - 28; text: qsTranslate("InterfaceSettings", "Text size") }
                                Text {
                                    x: 14
                                    y: 40
                                    text: Math.round(Theme.textScale * 100) + "%"
                                    color: Theme.text
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: 26
                                    font.weight: Font.DemiBold
                                }
                                Row {
                                    x: 14
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 14
                                    spacing: 8
                                    Repeater {
                                        model: [{ label: "A−", by: -1, name: qsTr("Smaller text") }, { label: "A+", by: 1, name: qsTr("Larger text") }]
                                        AbstractButton {
                                            id: step
                                            required property var modelData
                                            width: (phone.half - 36) / 2
                                            height: 32
                                            Accessible.name: modelData.name
                                            onClicked: page.stepText(modelData.by)
                                            background: Rectangle { radius: Math.round(16 * Theme.roundness); color: step.pressed ? Theme.surface3 : Theme.surface2 }
                                            contentItem: Text {
                                                text: step.modelData.label
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                                color: Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: step.modelData.by > 0 ? 15 : 13
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Heading { text: qsTr("Reading and watching") }
                        Row {
                            spacing: 10
                            Tile {
                                id: readingTile
                                width: phone.half
                                height: 266
                                readonly property bool paged: App.settings.readerMode === "paged"
                                actionName: page.sectionFor("reading")?.title || ""
                                onOpened: page.open(page.sectionFor("reading"), "", this)
                                Row {
                                    x: 14
                                    y: 14
                                    spacing: 8
                                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "book-open"; size: 17; color: page.tint("ember") }
                                    TileTitle { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Reading") }
                                }
                                Rectangle {
                                    x: 14
                                    y: 46
                                    width: parent.width - 28
                                    height: parent.height - y - 64
                                    radius: Math.round(14 * Theme.roundness)
                                    color: Theme.alpha(Theme.text, 0.04)
                                    Column {
                                        visible: !readingTile.paged
                                        anchors.centerIn: parent
                                        spacing: 3
                                        Rectangle { width: 44; height: 30; radius: 4; color: Theme.alpha(page.tint("ember"), 0.35) }
                                        Rectangle { width: 44; height: 18; radius: 4; color: Theme.alpha(page.tint("ember"), 0.2) }
                                        Rectangle { width: 44; height: 26; radius: 4; color: Theme.alpha(page.tint("ember"), 0.35) }
                                        Rectangle { width: 44; height: 12; radius: 4; color: Theme.alpha(page.tint("ember"), 0.2) }
                                    }
                                    Row {
                                        visible: readingTile.paged
                                        anchors.centerIn: parent
                                        spacing: 4
                                        Rectangle { width: 34; height: 50; radius: 4; color: Theme.alpha(page.tint("ember"), 0.2) }
                                        Rectangle { width: 34; height: 50; radius: 4; color: Theme.alpha(page.tint("ember"), 0.4) }
                                    }
                                }
                                Segmented {
                                    x: 14
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 14
                                    width: parent.width - 28
                                    fill: true
                                    options: [{ value: "strip", label: qsTr("Strip") }, { value: "paged", label: qsTr("Pages") }]
                                    value: readingTile.paged ? "paged" : "strip"
                                    onPicked: (v) => App.setSetting("readerMode", v)
                                }
                            }
                            Column {
                                spacing: 10
                                Tile {
                                    width: phone.half
                                    height: 128
                                    actionName: page.sectionFor("anime")?.title || ""
                                    onOpened: page.open(page.sectionFor("anime"), "", this)
                                    Column {
                                        x: 14
                                        y: 14
                                        width: parent.width - 28
                                        spacing: 8
                                        TileTitle { width: parent.width; text: qsTranslate("ShowsPage", "Shows") }
                                        Repeater {
                                            model: [{ label: qsTr("Auto-next"), key: "autoNext", on: App.settings.autoNext !== false },
                                                    { label: qsTr("Auto-skip"), key: "autoSkip", on: App.settings.autoSkip === true }]
                                            Item {
                                                required property var modelData
                                                width: parent.width
                                                height: 28
                                                TileNote { anchors.verticalCenter: parent.verticalCenter; text: modelData.label; font.pixelSize: Theme.textSm }
                                                Toggle {
                                                    anchors.right: parent.right
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    scale: 0.85
                                                    transformOrigin: Item.Right
                                                    checked: modelData.on
                                                    onToggled: App.setSetting(modelData.key, checked)
                                                }
                                            }
                                        }
                                    }
                                }
                                Tile {
                                    width: phone.half
                                    height: 128
                                    actionName: page.sectionFor("library")?.title || ""
                                    onOpened: page.open(page.sectionFor("library"), "", this)
                                    readonly property int hours: Number(App.settings.libraryCheckHours) || 0
                                    Canvas {
                                        id: ring
                                        x: 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 56
                                        height: 56
                                        readonly property real share: parent.hours > 0 ? Math.max(0.08, Math.min(1, parent.hours / 24)) : 0
                                        readonly property color track: Theme.surface3
                                        readonly property color fill: Theme.success
                                        onShareChanged: requestPaint()
                                        onTrackChanged: requestPaint()
                                        onPaint: {
                                            const c = getContext("2d")
                                            c.reset()
                                            c.lineWidth = 6
                                            c.lineCap = "round"
                                            c.strokeStyle = track
                                            c.beginPath(); c.arc(28, 28, 23, 0, 2 * Math.PI); c.stroke()
                                            if (share > 0) {
                                                c.strokeStyle = fill
                                                c.beginPath(); c.arc(28, 28, 23, -Math.PI / 2, -Math.PI / 2 + 2 * Math.PI * share); c.stroke()
                                            }
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            text: parent.parent.hours > 0 ? parent.parent.hours + "h" : "—"
                                            color: Theme.text
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.textXs + 1
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                    Column {
                                        x: 78
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - x - 10
                                        spacing: 2
                                        TileTitle { width: parent.width; text: qsTr("Library") }
                                        TileNote {
                                            width: parent.width
                                            wrapMode: Text.Wrap
                                            maximumLineCount: 3
                                            text: Library.unreadUpdates > 0 ? qsTr("%1 with new chapters").arg(Library.unreadUpdates) : page.summary("library")
                                        }
                                    }
                                }
                            }
                        }

                        Heading { text: qsTr("Sources and data") }
                        Row {
                            spacing: 10
                            Tile {
                                width: phone.half
                                height: 120
                                readonly property var on: page.connected()
                                actionName: page.sectionFor("connections")?.title || ""
                                onOpened: page.open(page.sectionFor("connections"), "", this)
                                TileTitle { x: 14; y: 14; width: parent.width - 28; text: qsTr("Connections") }
                                Row {
                                    x: 14
                                    y: 44
                                    spacing: -8
                                    Repeater {
                                        model: parent.parent.on.slice(0, 3)
                                        Rectangle {
                                            required property var modelData
                                            width: 32; height: 32; radius: 16
                                            color: Theme.accent
                                            border.width: 2
                                            border.color: Theme.surface
                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData.label.slice(0, modelData.label.length > 6 ? 2 : 3).toUpperCase()
                                                color: Theme.accentInk
                                                font.family: Theme.fontSans
                                                font.pixelSize: 10
                                                font.weight: Font.Bold
                                            }
                                            Cover {
                                                anchors.fill: parent
                                                anchors.margins: 2
                                                visible: modelData.avatar.length > 0 && ready
                                                source: modelData.avatar
                                                radius: Math.round(14 * Theme.roundness)
                                            }
                                        }
                                    }
                                    Rectangle {
                                        width: 32; height: 32; radius: 16
                                        color: Theme.surface2
                                        border.width: 2
                                        border.color: Theme.surface
                                        Icon { anchors.centerIn: parent; name: "plus"; size: 14; color: Theme.textMuted }
                                    }
                                }
                                TileNote {
                                    x: 14
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 14
                                    width: parent.width - 28
                                    text: parent.on.length ? qsTr("%1 connected").arg(parent.on.length === 1 ? parent.on[0].label : parent.on.length) : qsTr("Tracking and imports")
                                }
                            }
                            Tile {
                                width: phone.half
                                height: 120
                                readonly property int count: { App.dependOn(Extensions.revision); return Extensions.installedCount() }
                                actionName: page.sectionFor("sources")?.title || ""
                                onOpened: page.open(page.sectionFor("sources"), "", this)
                                TileTitle { x: 14; y: 14; width: parent.width - 28; text: qsTr("Sources") }
                                Row {
                                    x: 14
                                    y: 40
                                    spacing: 6
                                    Text {
                                        text: parent.parent.count
                                        color: Theme.text
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: 28
                                        font.weight: Font.DemiBold
                                    }
                                    TileNote { anchors.baseline: parent.children[0].baseline; text: qsTr("extensions"); font.pixelSize: Theme.textSm }
                                }
                                Rectangle {
                                    visible: Extensions.updateCount > 0
                                    x: 14
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 14
                                    width: updates.implicitWidth + 18
                                    height: 22
                                    radius: 11
                                    color: Theme.accent
                                    Text {
                                        id: updates
                                        anchors.centerIn: parent
                                        text: Extensions.updateCount === 1 ? qsTr("1 update") : qsTr("%1 updates").arg(Extensions.updateCount)
                                        color: Theme.accentInk
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.textXs
                                        font.weight: Font.Bold
                                    }
                                }
                            }
                        }
                        Item { width: 1; height: 10 }
                        Tile {
                            width: parent.width
                            height: storageCol.height + 28
                            actionName: page.sectionFor("storage")?.title || ""
                            onOpened: page.open(page.sectionFor("storage"), "", this)
                            Column {
                                id: storageCol
                                x: 14
                                y: 14
                                width: parent.width - 28
                                spacing: 10
                                Item {
                                    width: parent.width
                                    height: 22
                                    TileTitle { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Storage") }
                                    TileNote {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: page.cacheTask && page.cacheTask.ok ? App.formatBytes(page.cacheBytes) + qsTr(" of ") + App.formatBytes(page.cacheLimit) : qsTr("Measuring…")
                                        font.pixelSize: Theme.textSm
                                    }
                                }
                                Rectangle {
                                    width: parent.width
                                    height: 12
                                    radius: 6
                                    color: Theme.surface3
                                    clip: true
                                    Rectangle {
                                        width: Math.max(page.cacheBytes > 0 ? height : 0, parent.width * Math.min(1, page.cacheBytes / page.cacheLimit))
                                        height: parent.height
                                        radius: 6
                                        color: Theme.warning
                                        Behavior on width { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
                                    }
                                }
                                Item {
                                    width: parent.width
                                    height: 30
                                    Row {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 10
                                        Row {
                                            spacing: 5
                                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: Theme.warning }
                                            TileNote { text: qsTr("Cache") }
                                        }
                                        Row {
                                            spacing: 5
                                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: page.tint("sky") }
                                            TileNote { text: qsTr("Downloads ") + (page.downloadsTask && page.downloadsTask.ok ? page.downloadsTask.result : "…") }
                                        }
                                    }
                                    ScButton {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: qsTr("Clear cache")
                                        onClicked: page.clearCache()
                                    }
                                }
                            }
                        }

                        Heading { text: qsTr("You") }
                        Row {
                            spacing: 10
                            Tile {
                                width: phone.half
                                height: 116
                                readonly property var people: Profiles.list
                                actionName: page.sectionFor("profiles")?.title || ""
                                onOpened: page.open(page.sectionFor("profiles"), "", this)
                                TileTitle { x: 14; y: 14; width: parent.width - 28; text: qsTr("Profiles") }
                                Row {
                                    x: 14
                                    y: 42
                                    spacing: 6
                                    Repeater {
                                        model: Array.from(parent.parent.people).slice(0, 3)
                                        Rectangle {
                                            required property var modelData
                                            width: 30; height: 30; radius: 15
                                            color: modelData.color ? modelData.color : Theme.accent
                                            Text {
                                                anchors.centerIn: parent
                                                text: String(modelData.name || Account.user.username || "?").slice(0, 1).toUpperCase()
                                                color: modelData.color ? "#ffffff" : Theme.accentInk
                                                font.family: Theme.fontSans
                                                font.pixelSize: 13
                                                font.weight: Font.Bold
                                            }
                                        }
                                    }
                                    Rectangle {
                                        width: 28; height: 28; radius: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: "transparent"
                                        border.width: 1
                                        border.color: Theme.textMuted
                                        Icon { anchors.centerIn: parent; name: "plus"; size: 13; color: Theme.textMuted }
                                    }
                                }
                                TileNote {
                                    x: 14
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 14
                                    width: parent.width - 28
                                    text: parent.people.length > 1 ? qsTr("%1 profiles").arg(parent.people.length) : qsTr("Just you")
                                }
                            }
                            Tile {
                                width: phone.half
                                height: 116
                                actionName: page.sectionFor("privacy")?.title || ""
                                onOpened: page.open(page.sectionFor("privacy"), "", this)
                                TileTitle { x: 14; y: 14; width: parent.width - 28; text: qsTr("Privacy") }
                                Column {
                                    x: 14
                                    y: 46
                                    width: parent.width - 28
                                    spacing: 6
                                    Repeater {
                                        model: [{ on: App.settings.incognito === true, text: App.settings.incognito === true ? qsTr("Incognito on") : qsTr("Incognito off") },
                                                { on: Lock.enabled, text: Lock.enabled ? qsTr("Locked with a PIN") : qsTr("No app lock") }]
                                        Row {
                                            required property var modelData
                                            spacing: 6
                                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: modelData.on ? Theme.accent : Theme.surface3 }
                                            TileNote { text: modelData.text }
                                        }
                                    }
                                }
                            }
                        }
                        Item { width: 1; height: 10 }
                        Tile {
                            width: parent.width
                            height: 64
                            actionName: page.sectionFor("sync")?.title || ""
                            onOpened: page.open(page.sectionFor("sync"), "", this)
                            Rectangle {
                                x: 14
                                anchors.verticalCenter: parent.verticalCenter
                                width: 32; height: 32; radius: 11
                                color: Theme.alpha(page.tint("sky"), 0.14)
                                Icon { anchors.centerIn: parent; name: "cloud"; size: 17; color: page.tint("sky") }
                            }
                            Column {
                                x: 58
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - x - 40
                                TileTitle { width: parent.width; text: qsTr("Sync") }
                                TileNote { width: parent.width; text: Sync.kind !== "" || Account.signedIn ? page.syncText : qsTr("scancore.onl, your server, WebDAV or a folder") }
                            }
                            Icon {
                                anchors.right: parent.right
                                anchors.rightMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                name: "chevron-right"
                                size: 18
                                color: Theme.textFaint
                            }
                        }

                        Heading { text: qsTr("More settings") }
                        Grid {
                            width: parent.width
                            columns: 2
                            columnSpacing: phone.gap
                            rowSpacing: phone.gap
                            Repeater {
                                model: [
                                    { key: "home", title: qsTr("Home"), icon: "house", hue: "indigo" },
                                    { key: "accessibility", title: qsTr("Accessibility"), icon: "hand", hue: "emerald" },
                                    { key: "notifications", title: qsTr("Notifications"), icon: "bell", hue: "amber" },
                                    { key: "advanced", title: qsTr("Advanced"), icon: "settings", hue: "mono" }
                                ]
                                Tile {
                                    id: moreTile
                                    required property var modelData
                                    width: phone.half
                                    height: 82
                                    actionName: modelData.title
                                    onOpened: page.open(page.sectionFor(modelData.key), "", moreTile)
                                    Rectangle {
                                        x: 14
                                        y: 12
                                        width: 28
                                        height: 28
                                        radius: 9
                                        color: Theme.alpha(page.tint(moreTile.modelData.hue), 0.14)
                                        Icon {
                                            anchors.centerIn: parent
                                            name: moreTile.modelData.icon
                                            size: 15
                                            color: page.tint(moreTile.modelData.hue)
                                        }
                                    }
                                    TileTitle {
                                        x: 14
                                        y: 44
                                        width: parent.width - 28
                                        elide: Text.ElideRight
                                        text: moreTile.modelData.title
                                    }
                                    TileNote {
                                        x: 14
                                        y: 62
                                        width: parent.width - 28
                                        maximumLineCount: 1
                                        elide: Text.ElideRight
                                        text: page.summary(moreTile.modelData.key)
                                    }
                                }
                            }
                        }

                        Item { width: 1; height: 22 }
                        AbstractButton {
                            id: about
                            width: parent.width
                            height: 52
                            onClicked: page.open(page.sectionFor("about"), "", about.background)
                            background: Rectangle {
                                radius: 26
                                color: about.pressed ? Theme.surface2 : "transparent"
                                border.width: 1
                                border.color: Theme.border
                            }
                            contentItem: Text {
                                text: qsTr("SCANCORE %1 · About and help").arg(App.version)
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                        }
                    }
                }
            }

            // The title, small, once the big one has scrolled away.
            Rectangle {
                width: parent.width
                height: 52
                opacity: flick.contentY > 70 ? 1 : 0
                visible: opacity > 0
                color: Theme.alpha(Theme.base, 0.92)
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.border }
                Text {
                    anchors.centerIn: parent
                    text: qsTr("Settings")
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textLg + 1
                    font.weight: Font.DemiBold
                }
                MouseArea { anchors.fill: parent; onClicked: flick.scrollTo(0, true) }
            }
        }
    }
}
