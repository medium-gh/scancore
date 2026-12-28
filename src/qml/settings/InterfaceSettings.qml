import QtQuick
import QtQuick.Controls.Basic
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Interface")
    iconName: "layout-grid"

    readonly property string navStyle: ["sidebar", "floating", "rail", "dock"].indexOf(App.settings.navStyle) >= 0
        ? App.settings.navStyle : "sidebar"
    readonly property bool rightSide: App.settings.navSide === "right"
    readonly property bool topSide: App.settings.dockSide === "top"
    readonly property int tileWidth: Theme.compact || width < 600 ? Math.floor((width - 36) / 2)
                                                                 : Math.min(168, Math.floor((width - 60) / 4))

    // A small window showing where navigation sits.
    component LayoutPreview: Item {
        id: preview
        property string kind: "sidebar"
        anchors.fill: parent
        readonly property color panel: Theme.surface3
        readonly property color line: Theme.borderStrong
        readonly property bool mirrored: pane.rightSide
        Rectangle { anchors.fill: parent; color: Theme.surface2 }
        // Content lines.
        Column {
            x: preview.kind === "dock" ? 14 : preview.mirrored ? 10 : (preview.kind === "rail" ? 30 : 52)
            y: preview.kind === "dock" && pane.topSide ? 30 : 12
            spacing: 6
            Rectangle { width: 46; height: 6; radius: 3; color: preview.line }
            Row {
                spacing: 5
                Repeater {
                    model: preview.kind === "dock" ? 5 : 3
                    Rectangle { width: 18; height: 26; radius: 3; color: preview.panel }
                }
            }
        }
        // Sidebars.
        Rectangle {
            visible: preview.kind !== "dock"
            readonly property int inset: preview.kind === "floating" ? 5 : 0
            x: preview.mirrored ? parent.width - width - inset : inset
            y: inset
            width: preview.kind === "rail" ? 18 : 40
            height: parent.height - 2 * inset
            radius: preview.kind === "floating" ? 6 : 0
            color: preview.panel
            border.width: preview.kind === "floating" ? 1 : 0
            border.color: preview.line
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 8
                spacing: 5
                Repeater {
                    model: 4
                    Rectangle {
                        width: preview.kind === "rail" ? 8 : 26 - index * 3
                        height: preview.kind === "rail" ? 8 : 4
                        radius: preview.kind === "rail" ? 4 : 2
                        color: index === 0 ? Theme.text : preview.line
                    }
                }
            }
        }
        // Dock.
        Rectangle {
            visible: preview.kind === "dock"
            anchors.horizontalCenter: parent.horizontalCenter
            y: pane.topSide ? 5 : parent.height - height - 5
            width: parent.width * 0.62
            height: 14
            radius: 7
            color: preview.panel
            border.width: 1
            border.color: preview.line
            Row {
                anchors.centerIn: parent
                spacing: 5
                Repeater {
                    model: 6
                    Rectangle { width: 5; height: 5; radius: 2.5; color: index === 1 ? Theme.text : preview.line }
                }
            }
        }
    }

    // A page of a comic or a novel, small.
    component DetailsPreview: Item {
        id: small
        property string kind: "corner"
        readonly property bool soft: kind === "depth" || kind === "middle"
        readonly property color line: Theme.borderStrong
        width: 96
        height: parent.height
        anchors.horizontalCenter: parent.horizontalCenter
        clip: true
        Rectangle { anchors.fill: parent; color: Theme.base }
        Rectangle {
            visible: small.soft
            width: parent.width
            height: small.kind === "middle" ? 68 : 58
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(Theme.text, 0.3) }
                GradientStop { position: 1; color: Theme.alpha(Theme.text, 0) }
            }
        }
        Rectangle {
            readonly property bool corner: small.kind === "corner"
            x: corner ? parent.width - width : small.kind === "depth" ? parent.width - width - 7 : small.kind === "middle" ? (parent.width - width) / 2 : 0
            y: small.soft ? 7 : 0
            width: small.kind === "cover" ? parent.width : small.kind === "middle" ? 32 : corner ? 38 : 33
            height: small.kind === "cover" ? 54 : small.kind === "middle" ? 42 : corner ? 50 : 44
            radius: small.soft ? 4 : 0
            bottomLeftRadius: small.kind === "corner" ? 7 : radius
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.textMuted }
                GradientStop { position: small.kind === "cover" ? 0.35 : 1; color: Theme.textMuted }
                GradientStop { position: 1; color: small.kind === "cover" ? Theme.base : Theme.textMuted }
            }
        }
        // Its name, and the line under it.
        Rectangle {
            x: small.kind === "middle" ? (parent.width - width) / 2 : 7
            y: small.kind === "middle" ? 54 : small.kind === "cover" ? 45 : 33
            width: small.kind === "cover" ? 52 : 38
            height: 5
            radius: 2.5
            color: Theme.text
        }
        Rectangle {
            x: small.kind === "middle" ? (parent.width - width) / 2 : 7
            y: small.kind === "middle" ? 62 : small.kind === "cover" ? 53 : 41
            width: 27
            height: 3
            radius: 1.5
            color: small.line
        }
        Repeater {
            model: 3
            Rectangle {
                required property int index
                x: 7
                y: (small.kind === "middle" ? 73 : small.kind === "cover" ? 64 : 60) + index * 9
                width: parent.width - 14
                height: 4
                radius: 2
                color: small.line
                opacity: 0.6
            }
        }
    }

    SettingsGroup {
        title: qsTr("Language")
        SettingRow {
            iconName: "globe"
            title: qsTr("Language")
            Select {
                model: [{ value: "system", label: qsTr("System") }].concat(Customize.languages)
                value: Customize.language
                onPicked: (v) => Customize.setLanguage(v)
            }
        }
    }

    // Classic (made of glass, when that is on) or Retro, drawn small.
    component LookPreview: Item {
        id: look
        property bool retro: false
        property bool glass: false
        anchors.fill: parent
        Rectangle { anchors.fill: parent; color: look.retro ? "#101012" : Theme.surface2 }
        // Glass: colour behind, and the sidebar lets it through.
        Rectangle {
            visible: look.glass
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#2c4a5e" }
                GradientStop { position: 0.55; color: "#7d95a3" }
                GradientStop { position: 1; color: "#3a4452" }
            }
        }
        // Standard: a sidebar and covers.
        Rectangle {
            visible: !look.retro
            width: Math.min(40, parent.width * 0.3)
            height: parent.height
            color: look.glass ? "#40ffffff" : Theme.surface3
            Rectangle { visible: look.glass; anchors.right: parent.right; width: 1; height: parent.height; color: "#80ffffff" }
        }
        Row {
            visible: !look.retro
            x: Math.min(40, parent.width * 0.3) + 10; y: 22; spacing: 5
            Repeater { model: look.width < 120 ? 2 : 3; Rectangle { width: 18; height: 26; radius: 3; color: look.glass ? "#70ffffff" : Theme.borderStrong } }
        }
        // Retro: the big thin title, a header and tiles in the accent.
        Text {
            visible: look.retro
            x: 6; y: -8
            text: "scancore"
            color: Theme.tile
            font.family: App.bundledFont("Selawik")
            font.pixelSize: Math.min(30, look.width * 0.23)
            font.weight: Font.Light
        }
        Grid {
            visible: look.retro
            x: 8; y: 34; columns: 4; spacing: 3
            Repeater {
                model: [1, 0, 1, 1, 0, 1, 1, 0]
                Rectangle { width: 15; height: 15; color: modelData ? Theme.tile : "#3a3a40" }
            }
        }
    }

    SettingsGroup {
        title: qsTr("Look")
        Flow {
            x: 12
            width: parent.width - 24
            topPadding: 12
            bottomPadding: 12
            spacing: 12
            Repeater {
                model: [{ value: "standard", label: qsTr("Classic") }, { value: "retro", label: qsTr("Retro") }]
                ChoiceTile {
                    required property var modelData
                    // Side by side, on phones too.
                    width: Math.min(168, Math.floor((parent.width - parent.spacing) / 2))
                    label: modelData.label
                    selected: Theme.retro === (modelData.value === "retro")
                    onClicked: if (!selected) App.setSetting("uiMode", modelData.value)
                    LookPreview { retro: modelData.value === "retro"; glass: !retro && Theme.glass }
                }
            }
        }
        SettingRow {
            visible: !Theme.retro && !Theme.eink
            iconName: "layers"
            title: qsTr("Glass")
            Toggle { checked: App.settings.uiMode === "glass"; onToggled: App.setSetting("uiMode", checked ? "glass" : "standard") }
        }
    }

    SettingsGroup {
        visible: Theme.retro
        title: qsTr("Retro")
        SettingRow {
            iconName: "type"
            title: qsTr("Hub title")
            InlineField {
                width: 180
                text: Retro.title
                placeholderText: "scancore"
                maximumLength: 24
                onEditingFinished: App.setSetting("retroTitle", text.trim())
            }
        }
        SettingRow {
            iconName: "palette"
            title: qsTr("Title colour")
            Segmented {
                options: [{ value: "gradient", label: qsTr("Accent blend") }, { value: "plain", label: qsTr("Plain") }]
                value: Retro.gradientTitle ? "gradient" : "plain"
                onPicked: (v) => App.setSetting("retroTitleColor", v)
            }
        }
        SettingRow {
            iconName: "layers"
            title: qsTr("Background")
            Segmented {
                options: [{ value: "recent", label: qsTr("Last read") }, { value: "theme", label: qsTr("Theme picture") },
                          { value: "none", label: qsTr("None") }]
                value: Retro.background
                onPicked: (v) => App.setSetting("retroBackground", v)
            }
        }
        SettingRow {
            iconName: "type"
            title: qsTr("Headers")
            Segmented {
                options: [{ value: "upper", label: qsTr("UPPERCASE") }, { value: "lower", label: qsTr("lowercase") }]
                value: Retro.upperCase ? "upper" : "lower"
                onPicked: (v) => App.setSetting("retroCase", v)
            }
        }
        SettingRow {
            iconName: "refresh-cw"
            title: qsTr("Live tiles")
            Toggle { checked: Retro.liveTiles; onToggled: App.setSetting("retroLiveTiles", checked) }
        }
        SettingRow {
            iconName: "columns-2"
            title: qsTr("Hub sections")
        }
        Repeater {
            model: (Retro.sectionList, Retro.sectionKeys.filter(k => k !== "music" || Retro.musicOn).sort((a, b) => {
                const order = Retro.sectionList.map(s => s.key)
                const ia = order.indexOf(a), ib = order.indexOf(b)
                return (ia < 0 ? 99 : ia) - (ib < 0 ? 99 : ib)
            }))
            SettingRow {
                id: sectionRow
                required property string modelData
                readonly property var shown: Retro.sectionList.map(s => s.key)
                readonly property int at: shown.indexOf(modelData)
                title: Retro.sectionLabel(modelData)
                Row {
                    spacing: 4
                    IconButton {
                        iconName: "chevron-up"
                        tip: qsTr("Earlier")
                        enabled: sectionRow.at > 0
                        onClicked: {
                            const list = sectionRow.shown.slice()
                            list.splice(sectionRow.at, 1)
                            list.splice(sectionRow.at - 1, 0, sectionRow.modelData)
                            Retro.setSections(list)
                        }
                    }
                    IconButton {
                        iconName: "chevron-down"
                        tip: qsTr("Later")
                        enabled: sectionRow.at >= 0 && sectionRow.at < sectionRow.shown.length - 1
                        onClicked: {
                            const list = sectionRow.shown.slice()
                            list.splice(sectionRow.at, 1)
                            list.splice(sectionRow.at + 1, 0, sectionRow.modelData)
                            Retro.setSections(list)
                        }
                    }
                    Toggle {
                        anchors.verticalCenter: parent.verticalCenter
                        checked: sectionRow.at >= 0
                        enabled: !(checked && sectionRow.shown.length <= 1)
                        onToggled: {
                            const list = sectionRow.shown.filter(k => k !== sectionRow.modelData)
                            if (checked) list.push(sectionRow.modelData)
                            Retro.setSections(list)
                        }
                    }
                }
            }
        }
    }

    SettingsGroup {
        title: qsTr("Sections")
        SettingRow {
            iconName: "layers"
            title: qsTr("What you read and watch")
            Row {
                spacing: 6
                Repeater {
                    model: [{ key: "comic", label: qsTr("Comics") }, { key: "novel", label: qsTr("Novels") }, { key: "anime", label: qsTranslate("ShowsPage", "Shows") }]
                    Chip {
                        required property var modelData
                        readonly property var shown: { const s = Array.from(App.settings.shownMedia || []); return s.length ? s : ["comic", "novel", "anime"] }
                        text: modelData.label
                        selected: shown.indexOf(modelData.key) >= 0
                        iconName: selected ? "check" : ""
                        // One always stays.
                        enabled: !(selected && shown.length === 1)
                        onClicked: Router.setShownMedia(selected ? shown.filter(m => m !== modelData.key) : shown.concat([modelData.key]))
                    }
                }
            }
        }
        SettingRow {
            iconName: "volume-2"
            title: qsTr("Music (preview)")
            Toggle {
                checked: App.settings.musicSection === true
                onToggled: Router.setMusicShown(checked)
            }
        }
        SettingRow {
            visible: App.settings.musicSection === true
            iconName: "music"
            title: qsTr("Music from")
            Segmented {
                options: [{ value: "sources", label: qsTr("Sources") }, { value: "ytm", label: "YouTube Music" }]
                value: App.settings.musicMode === "ytm" ? "ytm" : "sources"
                onPicked: (v) => App.setSetting("musicMode", v)
            }
        }
        SettingRow {
            visible: App.settings.musicSection === true && !!Music.ytmAccount.name
            iconName: "history"
            title: qsTr("Add to your YouTube Music history")
            Toggle {
                checked: App.settings.ytmHistory !== false
                onToggled: App.setSetting("ytmHistory", checked)
            }
        }
        SettingRow {
            visible: App.settings.musicSection === true
            iconName: "sliders-horizontal"
            title: qsTr("Sound")
            clickable: true
            onClicked: Router.openSound()
        }
        SettingRow {
            visible: App.settings.musicSection === true
            iconName: "volume-2"
            title: qsTr("Even volume")
            Toggle {
                checked: App.settings.musicEvenVolume !== false
                onToggled: App.setSetting("musicEvenVolume", checked)
            }
        }
        SettingRow {
            visible: App.settings.musicSection === true
            iconName: "arrow-right-left"
            title: qsTr("Fade between songs")
            Segmented {
                options: [{ value: 0, label: qsTr("Off") }].concat([3, 6, 10].map(s => ({ value: s, label: qsTr("%1 s").arg(s) })))
                value: Number(App.settings.musicFade || 0)
                onPicked: (v) => App.setSetting("musicFade", v)
            }
        }
    }

    SettingsGroup {
        SettingRow {
            iconName: "book-open"
            title: qsTr("Comic and novel pages")
        }
        Flow {
            x: 12
            width: parent.width - 24
            topPadding: 12
            bottomPadding: 12
            spacing: 12
            Repeater {
                model: [{ value: "corner", label: qsTr("Corner") }, { value: "depth", label: qsTr("Soft background") },
                        { value: "middle", label: qsTr("Whole cover") }, { value: "cover", label: qsTr("Large cover") }]
                ChoiceTile {
                    required property var modelData
                    width: pane.tileWidth
                    label: modelData.label
                    selected: (App.settings.detailsLook || "corner") === modelData.value
                    onClicked: App.setSetting("detailsLook", modelData.value)
                    DetailsPreview { kind: modelData.value }
                }
            }
        }
    }

    SettingsGroup {
        visible: !App.mobile && !Theme.retro
        title: qsTr("Navigation")
        Flow {
            x: 12
            width: parent.width - 24
            topPadding: 12
            bottomPadding: 12
            spacing: 12
            Repeater {
                model: [{ value: "sidebar", label: qsTr("Sidebar"), detail: qsTr("Full height") },
                        { value: "floating", label: qsTr("Floating"), detail: qsTr("Inset panel") },
                        { value: "rail", label: qsTr("Rail"), detail: qsTr("Icons only") },
                        { value: "dock", label: qsTr("Dock"), detail: qsTr("A bar of icons") }]
                ChoiceTile {
                    required property var modelData
                    width: pane.tileWidth
                    label: modelData.label
                    detail: modelData.detail
                    selected: pane.navStyle === modelData.value
                    onClicked: App.setSetting("navStyle", modelData.value)
                    LayoutPreview { kind: modelData.value }
                }
            }
        }
        SettingRow {
            iconName: "panel-left"
            title: pane.navStyle === "dock" ? qsTr("Dock position") : qsTr("Sidebar position")
            Segmented {
                visible: pane.navStyle !== "dock"
                options: [{ value: "left", label: qsTr("Left") }, { value: "right", label: qsTr("Right") }]
                value: pane.rightSide ? "right" : "left"
                onPicked: (v) => App.setSetting("navSide", v)
            }
            Segmented {
                visible: pane.navStyle === "dock"
                options: [{ value: "bottom", label: qsTr("Bottom") }, { value: "top", label: qsTr("Top") }]
                value: pane.topSide ? "top" : "bottom"
                onPicked: (v) => App.setSetting("dockSide", v)
            }
        }
    }

    SettingsGroup {
        title: qsTr("Size")
        SettingRow {
            iconName: "type"
            title: qsTr("Text size")
            Segmented {
                options: [{ value: 0.92, label: qsTr("Small") }, { value: 1, label: qsTr("Default") },
                          { value: 1.1, label: qsTr("Large") }, { value: 1.2, label: qsTr("Larger") }]
                value: Theme.textScale
                onPicked: (v) => App.setSetting("textScale", v)
            }
        }
        SettingRow {
            iconName: "type"
            title: qsTr("Font")
            Select {
                // The app's own, then every font on this device.
                readonly property var own: ["DM Sans", "Space Grotesk", App.bundledFont("Literata"), App.bundledFont("Selawik")]
                model: [{ value: "", label: qsTr("Default") }]
                    .concat(own.map(f => ({ value: f, label: f, font: f })))
                    .concat(Qt.fontFamilies().filter(f => own.indexOf(f) < 0 && !f.startsWith(".") && !f.startsWith("@"))
                    .map(f => ({ value: f, label: f, font: f })))
                value: Theme.uiFont
                onPicked: (v) => App.setSetting("uiFont", v)
            }
        }
        SettingRow {
            iconName: "layout-grid"
            title: qsTr("Cover size")
            Segmented {
                options: [{ value: "small", label: qsTr("Small") }, { value: "default", label: qsTr("Default") }, { value: "large", label: qsTr("Large") }]
                value: App.settings.coverSize || "default"
                onPicked: (v) => App.setSetting("coverSize", v)
            }
        }
    }

    SettingsGroup {
        title: qsTr("Pages")
        // Home's greeting: the time of day's, with a name, or your own words.
        SettingRow {
            iconName: "user"
            title: qsTr("Your name on Home")
            InlineField {
                width: 180
                text: App.settings.homeName || ""
                placeholderText: qsTr("No name")
                maximumLength: 32
                onEditingFinished: App.setSetting("homeName", text.trim())
            }
        }
        SettingRow {
            iconName: "type"
            title: qsTr("Your own greeting")
            description: qsTr("{time} and {name} work here")
            InlineField {
                width: 220
                text: App.settings.homeGreeting || ""
                placeholderText: qsTr("Time of day")
                maximumLength: 60
                onEditingFinished: App.setSetting("homeGreeting", text.trim())
            }
        }
        SettingRow {
            visible: Theme.compact
            iconName: "rows-3"
            title: qsTr("Space above the Home greeting")
            Segmented {
                options: [{ value: "compact", label: qsTr("Compact") }, { value: "default", label: qsTr("Balanced") }, { value: "spacious", label: qsTr("Spacious") }]
                value: App.settings.homeSpacing || "default"
                onPicked: (v) => App.setSetting("homeSpacing", v)
            }
        }
        SettingRow {
            iconName: "rows-3"
            title: qsTr("Spacing")
            Segmented {
                options: [{ value: "compact", label: qsTr("Compact") }, { value: "default", label: qsTr("Default") }, { value: "spacious", label: qsTr("Spacious") }]
                value: App.settings.pageSpacing || "default"
                onPicked: (v) => App.setSetting("pageSpacing", v)
            }
        }
        SettingRow {
            iconName: "square"
            title: qsTr("Corners")
            Segmented {
                options: [{ value: "square", label: qsTr("Square") }, { value: "subtle", label: qsTr("Subtle") },
                          { value: "default", label: qsTr("Default") }, { value: "round", label: qsTr("Round") }]
                value: App.settings.roundness || "default"
                onPicked: (v) => App.setSetting("roundness", v)
            }
        }
        // The phone's floating tab bar can have its own corners.
        SettingRow {
            visible: Theme.compact && !Theme.retro
            iconName: "panel-bottom"
            title: qsTr("Tab bar corners")
            Select {
                model: [{ value: "auto", label: qsTr("Match corners") }, { value: "square", label: qsTr("Square") },
                        { value: "subtle", label: qsTr("Subtle") }, { value: "default", label: qsTr("Default") },
                        { value: "round", label: qsTr("Round") }]
                value: App.settings.barRoundness || "auto"
                onPicked: (v) => App.setSetting("barRoundness", v)
            }
        }
        SettingRow {
            iconName: "rotate-ccw"
            title: qsTr("Page arrangements")
            ScButton {
                text: qsTr("Reset all")
                variant: "ghost"
                onClicked: Router.arrangedPages.forEach(p => PageLayout.reset(p))
            }
        }
    }

    SettingsGroup {
        title: qsTr("Motion")
        SettingRow {
            iconName: "gauge"
            title: qsTr("Animation speed")
            enabled: !Motion.reduced
            opacity: enabled ? 1 : 0.45
            Segmented {
                options: [{ value: "relaxed", label: qsTr("Relaxed") }, { value: "default", label: qsTr("Default") }, { value: "snappy", label: qsTr("Snappy") }]
                value: App.settings.motionSpeed || "default"
                onPicked: (v) => App.setSetting("motionSpeed", v)
            }
        }
        SettingRow {
            visible: !App.mobile
            iconName: "move-vertical"
            title: qsTr("Scroll speed")
            Segmented {
                options: [{ value: 0.7, label: qsTr("Slow") }, { value: 1, label: qsTr("Default") },
                          { value: 1.5, label: qsTr("Fast") }, { value: 2.2, label: qsTr("Faster") }]
                value: Number(App.settings.scrollSpeed) || 1
                onPicked: (v) => App.setSetting("scrollSpeed", v)
            }
        }
        SettingRow {
            visible: App.platform === "android"
            iconName: "gauge"
            title: qsTr("Highest refresh rate")
            description: qsTr("Uses a little more battery")
            Toggle { checked: App.settings.highRefresh !== false; onToggled: App.setSetting("highRefresh", checked) }
        }
        SettingRow {
            iconName: "hand"
            title: qsTr("Fling glide")
            description: App.mobile ? qsTr("How long lists keep moving after a swipe.")
                                                    : qsTr("How long lists keep moving after a touchpad or touch screen swipe.")
            Segmented {
                options: [{ value: "short", label: qsTr("Short") }, { value: "default", label: qsTr("Default") }, { value: "long", label: qsTr("Long") }]
                value: App.settings.flingGlide || "default"
                onPicked: (v) => App.setSetting("flingGlide", v)
            }
        }
        SettingRow {
            iconName: "gauge"
            title: qsTr("Lighter for slow devices")
            description: qsTr("No motion or glass, fewer pages ahead")
            Toggle { checked: App.settings.lighter === true; onToggled: App.setSetting("lighter", checked) }
        }
        SettingRow {
            visible: App.settings.lighter !== true
            iconName: "sparkles"
            title: qsTr("Reduce motion")
            Toggle { checked: App.settings.reducedMotion === true; onToggled: App.setSetting("reducedMotion", checked) }
        }
        SettingRow {
            iconName: "book-open"
            title: qsTr("E-ink screen")
            description: qsTr("For e-paper devices")
            Toggle {
                checked: App.settings.eink === true
                onToggled: {
                    App.setSetting("eink", checked)
                    if (checked) App.setSetting("readerMode", "paged")
                }
            }
        }
        SettingRow {
            visible: App.settings.eink === true
            iconName: "square"
            title: qsTr("Flash on page turns")
            description: qsTr("Clears ghosting")
            Toggle { checked: App.settings.einkFlash !== false; onToggled: App.setSetting("einkFlash", checked) }
        }
    }

    SettingsGroup {
        title: qsTr("Start")
        SettingRow {
            iconName: "house"
            title: qsTr("Open SCANCORE on")
            Select {
                model: [{ value: "home", label: qsTr("Home") }, { value: "comics", label: qsTr("Comics") }, { value: "novels", label: qsTr("Novels") },
                        { value: "anime", label: qsTranslate("ShowsPage", "Shows") }, { value: "library", label: qsTr("Library") }, { value: "history", label: qsTr("History") }]
                value: App.settings.startSection || "home"
                onPicked: (v) => App.setSetting("startSection", v)
            }
        }
    }
}
