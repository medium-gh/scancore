import QtQuick
import QtQuick.Controls.Basic
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Home")
    iconName: "house"

    readonly property var homeSections: [
        { key: "greeting", label: qsTr("Greeting"), hasShelf: false },
        { key: "resume", label: qsTr("Pick up where you left off"), hasShelf: false },
        { key: "continue", label: qsTr("Continue"), hasShelf: true },
        { key: "updates", label: qsTr("New in your library"), hasShelf: true },
        { key: "today", label: qsTr("Out today"), hasShelf: true },
        { key: "comics", label: qsTr("Comics"), hasShelf: true },
        { key: "novels", label: qsTr("Novels"), hasShelf: true },
        { key: "anime", label: qsTranslate("ShowsPage", "Shows"), hasShelf: true },
        { key: "upcoming", label: qsTr("Coming up"), hasShelf: true },
        { key: "story", label: qsTr("Continue the story"), hasShelf: false },
        { key: "wtr", label: qsTr("Want to read"), hasShelf: true },
        { key: "recentDownloads", label: qsTr("Recently downloaded"), hasShelf: true },
        { key: "offlineReady", label: qsTr("Available offline"), hasShelf: true }
    ]
    readonly property var homeKeys: homeSections.map(s => s.key)
    readonly property var orderedSections: {
        PageLayout.revision
        const order = PageLayout.order("home", pane.homeKeys)
        return order.map(k => pane.homeSections.find(s => s.key === k)).filter(Boolean)
    }
    property string expandedKey: ""
    property string pendingRenameLayout: ""

    function applyLookPreset(lookMap, hiddenMap) {
        const cur = PageLayout.stored("home")
        const next = Object.assign({}, cur)
        if (lookMap && typeof lookMap === "object") {
            const nextLook = Object.assign({}, cur.look || {})
            for (const k in lookMap)
                nextLook[k] = Object.assign({}, nextLook[k] || {}, lookMap[k])
            next.look = nextLook
        }
        if (hiddenMap && typeof hiddenMap === "object") {
            const nextHidden = Object.assign({}, cur.hidden || {})
            for (const k in hiddenMap) {
                if (hiddenMap[k] === PageLayout.startsHidden("home", k)) delete nextHidden[k]
                else nextHidden[k] = hiddenMap[k]
            }
            if (Object.keys(nextHidden).length) next.hidden = nextHidden
            else delete next.hidden
        }
        PageLayout.save("home", next)
    }

    SettingsGroup {
        title: qsTr("Greeting")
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
            iconName: "rows-3"
            title: qsTr("Space above the Home greeting")
            Segmented {
                options: [{ value: "compact", label: qsTr("Compact") }, { value: "default", label: qsTr("Balanced") }, { value: "spacious", label: qsTr("Spacious") }]
                value: App.settings.homeSpacing || "default"
                onPicked: (v) => App.setSetting("homeSpacing", v)
            }
        }
    }

    SettingsGroup {
        title: qsTr("Sections")
        Repeater {
            model: pane.orderedSections
            delegate: Column {
                id: entry
                required property var modelData
                required property int index
                readonly property string key: modelData.key
                readonly property bool isRemoved: (PageLayout.revision, PageLayout.isRemoved("home", key))
                readonly property bool isHidden: (PageLayout.revision, PageLayout.isHidden("home", key))
                readonly property bool isVisible: !isRemoved && !isHidden
                readonly property var look: (PageLayout.revision, PageLayout.look("home", key))
                readonly property bool expanded: pane.expandedKey === key
                width: parent ? parent.width : 300

                SettingRow {
                    iconName: entry.isVisible ? "eye" : "eye-off"
                    title: (entry.look && entry.look.title) ? entry.look.title : entry.modelData.label
                    description: entry.isRemoved ? qsTr("Removed from Home")
                        : entry.isHidden ? qsTr("Hidden")
                        : entry.modelData.hasShelf ? ({ row: qsTr("Row"), grid: qsTr("Grid"), list: qsTr("List"), chart: qsTr("Chart"), tiles: qsTr("Tiles") }[entry.look.style] || qsTr("Row"))
                        : qsTr("Shown on Home")
                    Row {
                        spacing: 4
                        IconButton {
                            visible: entry.modelData.hasShelf
                            iconName: "sliders-horizontal"
                            tip: qsTr("Customize section")
                            active: entry.expanded
                            onClicked: pane.expandedKey = entry.expanded ? "" : entry.key
                        }
                        IconButton {
                            iconName: "chevron-up"
                            tip: qsTr("Move up")
                            enabled: entry.index > 0
                            onClicked: PageLayout.move("home", pane.homeKeys, entry.key, -1)
                        }
                        IconButton {
                            iconName: "chevron-down"
                            tip: qsTr("Move down")
                            enabled: entry.index < pane.orderedSections.length - 1
                            onClicked: PageLayout.move("home", pane.homeKeys, entry.key, 1)
                        }
                        Toggle {
                            checked: entry.isVisible
                            onToggled: {
                                if (checked) {
                                    if (entry.isRemoved) PageLayout.setRemoved("home", entry.key, false)
                                    PageLayout.setHidden("home", entry.key, false)
                                } else {
                                    PageLayout.setHidden("home", entry.key, true)
                                }
                            }
                        }
                    }
                }

                Reveal {
                    open: entry.expanded && entry.modelData.hasShelf
                    Rectangle {
                        width: parent.width
                        height: editor.implicitHeight + 24
                        color: Theme.surface2
                        Column {
                        id: editor
                        x: 16
                        y: 12
                        width: parent.width - 32
                        spacing: 12
                        Flow {
                            width: parent.width
                            spacing: Theme.compact ? 6 : 12
                            Text {
                                width: Theme.compact ? parent.width : 110
                                height: Theme.compact ? implicitHeight : 36
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Title")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            InlineField {
                                width: Theme.compact ? parent.width : Math.max(120, parent.width - 122)
                                maximumLength: 60
                                placeholderText: entry.modelData.label
                                text: entry.look.title || ""
                                onEditingFinished: PageLayout.setLook("home", entry.key, "title", text.trim())
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: Theme.compact ? 6 : 12
                            Text {
                                width: Theme.compact ? parent.width : 110
                                height: Theme.compact ? implicitHeight : 36
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Style")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Segmented {
                                options: [{ value: "row", label: qsTr("Row") }, { value: "grid", label: qsTr("Grid") },
                                          { value: "list", label: qsTr("List") }, { value: "chart", label: qsTr("Chart") },
                                          { value: "tiles", label: qsTr("Tiles") }]
                                value: entry.look.style || "row"
                                onPicked: (v) => PageLayout.setLook("home", entry.key, "style", v)
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: Theme.compact ? 6 : 12
                            Text {
                                width: Theme.compact ? parent.width : 110
                                height: Theme.compact ? implicitHeight : 36
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Card size")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Segmented {
                                options: [{ value: "small", label: qsTr("Small") }, { value: "medium", label: qsTr("Medium") },
                                          { value: "large", label: qsTr("Large") }]
                                value: entry.look.size || "medium"
                                onPicked: (v) => PageLayout.setLook("home", entry.key, "size", v)
                            }
                        }
                        Flow {
                            visible: entry.look.style === "grid"
                            width: parent.width
                            spacing: Theme.compact ? 6 : 12
                            Text {
                                width: Theme.compact ? parent.width : 110
                                height: Theme.compact ? implicitHeight : 36
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Columns")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Segmented {
                                options: [{ value: 0, label: qsTr("Auto") }, { value: 2, label: "2" }, { value: 3, label: "3" },
                                          { value: 4, label: "4" }, { value: 5, label: "5" }, { value: 6, label: "6" }]
                                value: Number(entry.look.columns) || 0
                                onPicked: (v) => PageLayout.setLook("home", entry.key, "columns", v)
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: Theme.compact ? 6 : 12
                            Text {
                                width: Theme.compact ? parent.width : 110
                                height: Theme.compact ? implicitHeight : 36
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Spacing")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Segmented {
                                options: [{ value: "compact", label: qsTr("Compact") }, { value: "default", label: qsTr("Default") },
                                          { value: "spacious", label: qsTr("Spacious") }]
                                value: entry.look.spacing || "default"
                                onPicked: (v) => PageLayout.setLook("home", entry.key, "spacing", v)
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: Theme.compact ? 6 : 12
                            Text {
                                width: Theme.compact ? parent.width : 110
                                height: Theme.compact ? implicitHeight : 36
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Cover shape")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Segmented {
                                options: [{ value: "portrait", label: qsTr("Portrait") }, { value: "square", label: qsTr("Square") },
                                          { value: "wide", label: qsTr("Wide") }]
                                value: entry.look.coverShape || "portrait"
                                onPicked: (v) => PageLayout.setLook("home", entry.key, "coverShape", v)
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: Theme.compact ? 6 : 12
                            Text {
                                width: Theme.compact ? parent.width : 110
                                height: Theme.compact ? implicitHeight : 36
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Background")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Select {
                                width: Theme.compact ? parent.width : Math.max(120, parent.width - 122)
                                model: [{ value: "none", label: qsTr("None") }, { value: "tonal", label: qsTr("Tonal") },
                                        { value: "glass", label: qsTr("Glass") }, { value: "accent", label: qsTr("Accent") }]
                                value: entry.look.background || "none"
                                onPicked: (v) => PageLayout.setLook("home", entry.key, "background", v)
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: Theme.compact ? 6 : 12
                            Text {
                                width: Theme.compact ? parent.width : 110
                                height: Theme.compact ? implicitHeight : 36
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Max items")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Segmented {
                                width: Theme.compact ? parent.width : implicitWidth
                                fill: Theme.compact
                                options: [{ value: 0, label: qsTr("Auto") }, { value: 6, label: "6" },
                                          { value: 12, label: "12" }, { value: 20, label: "20" }, { value: 30, label: "30" }]
                                value: Number(entry.look.count) || 0
                                onPicked: (v) => PageLayout.setLook("home", entry.key, "count", v)
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: Theme.compact ? 6 : 12
                            Text {
                                width: Theme.compact ? Math.max(120, parent.width - 56) : 110
                                height: 32
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Subtitles")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Toggle {
                                Accessible.name: qsTr("Show subtitles for %1").arg(entry.modelData.label)
                                checked: entry.look.subtitles !== false
                                onToggled: PageLayout.setLook("home", entry.key, "subtitles", checked)
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: Theme.compact ? 6 : 12
                            Text {
                                width: Theme.compact ? Math.max(120, parent.width - 56) : 110
                                height: 32
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("Progress bars")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Toggle {
                                Accessible.name: qsTr("Show progress bars for %1").arg(entry.modelData.label)
                                checked: entry.look.progress !== false
                                onToggled: PageLayout.setLook("home", entry.key, "progress", checked)
                            }
                        }
                    }
                }
                }
            }
        }
    }

    SettingsGroup {
        title: qsTr("Saved layouts")
        note: qsTr("Save multiple Home arrangements or share them as JSON.")

        SettingRow {
            iconName: "layout-grid"
            title: qsTr("Quick presets")
            wide: Theme.compact
            Flow {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                spacing: 6
                ScButton {
                    text: qsTr("Balanced")
                    compact: true
                    variant: "ghost"
                    onClicked: {
                        PageLayout.reset("home")
                        Router.toast(qsTr("Applied Balanced layout"), "success")
                    }
                }
                ScButton {
                    text: qsTr("Compact grid")
                    compact: true
                    variant: "ghost"
                    onClicked: {
                        pane.applyLookPreset({
                            continue: { style: "grid", size: "small", columns: 3, spacing: "compact" },
                            updates: { style: "grid", size: "small", columns: 3, spacing: "compact" },
                            comics: { style: "grid", size: "small", columns: 3, spacing: "compact" },
                            novels: { style: "grid", size: "small", columns: 3, spacing: "compact" },
                            anime: { style: "grid", size: "small", columns: 3, spacing: "compact" }
                        })
                        Router.toast(qsTr("Applied Compact grid layout"), "success")
                    }
                }
                ScButton {
                    text: qsTr("Showcase")
                    compact: true
                    variant: "ghost"
                    onClicked: {
                        pane.applyLookPreset({
                            continue: { style: "tiles", size: "large", spacing: "spacious", background: "tonal" },
                            comics: { style: "row", size: "large", spacing: "spacious", background: "tonal" },
                            novels: { style: "row", size: "large", spacing: "spacious" },
                            anime: { style: "row", size: "large", spacing: "spacious", coverShape: "wide" }
                        })
                        Router.toast(qsTr("Applied Showcase layout"), "success")
                    }
                }
                ScButton {
                    text: qsTr("Library First")
                    compact: true
                    variant: "ghost"
                    Accessible.name: qsTr("Apply Library First layout preset")
                    onClicked: {
                        pane.applyLookPreset({
                            continue: { style: "tiles", size: "medium", progress: true, subtitles: true },
                            updates: { style: "grid", size: "small", columns: 3, progress: true },
                            upcoming: { style: "row", size: "small" }
                        }, {
                            continue: false,
                            updates: false,
                            today: false,
                            upcoming: false,
                            comics: true,
                            novels: true,
                            anime: true
                        })
                        Router.toast(qsTr("Applied Library First layout"), "success")
                    }
                }
            }
        }

        SettingRow {
            iconName: "bookmark"
            title: qsTr("Save current layout")
            wide: Theme.compact
            Flow {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                spacing: 8
                InlineField {
                    id: layoutNameField
                    width: Theme.compact ? Math.max(120, parent.width - 88) : 160
                    maximumLength: 40
                    placeholderText: qsTr("Layout name")
                    onAccepted: {
                        if (PageLayout.saveNamedLayout("home", text)) {
                            Router.toast(qsTr("Saved layout “%1”").arg(text.trim()), "success")
                            text = ""
                        }
                    }
                }
                ScButton {
                    text: qsTr("Save")
                    compact: true
                    enabled: layoutNameField.text.trim().length > 0
                    onClicked: {
                        const name = layoutNameField.text.trim()
                        if (PageLayout.saveNamedLayout("home", name)) {
                            Router.toast(qsTr("Saved layout “%1”").arg(name), "success")
                            layoutNameField.text = ""
                        }
                    }
                }
            }
        }

        Repeater {
            model: (PageLayout.revision, PageLayout.savedLayouts("home"))
            SettingRow {
                required property var modelData
                iconName: "layout-dashboard"
                title: modelData.name
                description: qsTr("Saved Home layout")
                wide: Theme.compact
                Flow {
                    width: Theme.compact ? parent.controlLimit : implicitWidth
                    spacing: 6
                    ScButton {
                        text: qsTr("Apply")
                        compact: true
                        variant: "ghost"
                        Accessible.name: qsTr("Apply layout %1").arg(modelData.name)
                        onClicked: {
                            if (PageLayout.applyNamedLayout("home", modelData.name))
                                Router.toast(qsTr("Applied “%1”").arg(modelData.name), "success")
                        }
                    }
                    ScButton {
                        text: qsTr("Update")
                        compact: true
                        variant: "ghost"
                        Accessible.name: qsTr("Update layout %1").arg(modelData.name)
                        onClicked: {
                            PageLayout.saveNamedLayout("home", modelData.name)
                            Router.toast(qsTr("Updated “%1”").arg(modelData.name), "success")
                        }
                    }
                    ScButton {
                        text: qsTr("Rename")
                        compact: true
                        variant: "ghost"
                        Accessible.name: qsTr("Rename layout %1").arg(modelData.name)
                        onClicked: {
                            pane.pendingRenameLayout = modelData.name
                            renameLayoutField.text = modelData.name
                            renameLayoutDialog.open()
                        }
                    }
                    ScButton {
                        text: qsTr("Duplicate")
                        compact: true
                        variant: "ghost"
                        Accessible.name: qsTr("Duplicate layout %1").arg(modelData.name)
                        onClicked: {
                            const copyName = PageLayout.duplicateNamedLayout("home", modelData.name)
                            if (copyName)
                                Router.toast(qsTr("Duplicated as “%1”").arg(copyName), "success")
                        }
                    }
                    ScButton {
                        text: qsTr("Delete")
                        compact: true
                        variant: "ghost"
                        Accessible.name: qsTr("Delete layout %1").arg(modelData.name)
                        onClicked: {
                            PageLayout.deleteNamedLayout("home", modelData.name)
                            Router.toast(qsTr("Deleted “%1”").arg(modelData.name), "info")
                        }
                    }
                }
            }
        }

        Text {
            visible: (PageLayout.revision, PageLayout.savedLayouts("home").length === 0)
            x: 16
            topPadding: 10
            bottomPadding: 10
            width: parent.width - 32
            wrapMode: Text.Wrap
            text: qsTr("No saved layouts yet. Name your current Home arrangement above to switch back anytime.")
            color: Theme.textFaint
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }

        SettingRow {
            iconName: "share-2"
            title: qsTr("Export or import")
            description: qsTr("Copy your Home layout as JSON or paste a shared layout.")
            wide: Theme.compact
            Flow {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                spacing: 8
                ScButton {
                    text: qsTr("Copy JSON")
                    compact: true
                    variant: "ghost"
                    onClicked: {
                        App.copy(PageLayout.exportLayout("home"))
                        Router.toast(qsTr("Home layout copied as JSON"), "success")
                    }
                }
                ScButton {
                    text: qsTr("Import…")
                    compact: true
                    variant: "ghost"
                    onClicked: { importLayoutField.text = ""; importLayoutDialog.open() }
                }
            }
        }
    }

    SettingsGroup {
        title: qsTr("Reset")
        SettingRow {
            iconName: "rotate-ccw"
            title: qsTr("Reset Home layout")
            description: qsTr("Restores default section order, visibility and appearance.")
            ScButton {
                text: qsTr("Reset Home")
                variant: "ghost"
                onClicked: resetHomeDialog.open()
            }
        }
        SettingRow {
            iconName: "rotate-ccw"
            title: qsTr("Reset all page layouts")
            description: qsTr("Resets Home, Comics, Novels and Shows.")
            ScButton {
                text: qsTr("Reset all")
                variant: "ghost"
                onClicked: resetAllLayoutsDialog.open()
            }
        }
    }

    Dialog {
        id: importLayoutDialog
        parent: Overlay.overlay
        x: Math.round(((parent ? parent.width : 420) - width) / 2)
        y: Keyboard.dialogY(parent, height)
        width: Math.min(460, (parent ? parent.width : 460) - 32)
        modal: true
        focus: true
        padding: 24
        title: ""
        Overlay.modal: Rectangle { color: Theme.overlay }
        onOpened: importLayoutField.forceActiveFocus()

        background: SurfacePanel {
            radius: Theme.radiusXl
            fill: Theme.surface
            border.width: 1
            border.color: Theme.borderStrong
        }

        contentItem: Column {
            spacing: 14
            Text {
                width: parent.width
                text: qsTr("Import Home layout")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textLg
                font.weight: Font.DemiBold
            }
            Text {
                width: parent.width
                text: qsTr("Paste exported Home layout JSON below. Only safe layout properties are kept.")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                wrapMode: Text.Wrap
            }
            ScrollView {
                width: parent.width
                height: 140
                clip: true
                background: Rectangle {
                    radius: Theme.radiusMd
                    color: Theme.surface2
                    border.width: 1
                    border.color: importLayoutField.activeFocus ? Theme.accent : Theme.border
                }
                ScTextArea {
                    id: importLayoutField
                    placeholderText: "{\"version\":1,\"page\":\"home\",\"layout\":{}}"
                    placeholderTextColor: Theme.textFaint
                    color: Theme.text
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.textXs
                    wrapMode: TextEdit.WrapAnywhere
                    selectByMouse: true
                    padding: 10
                    background: null
                }
            }
            DialogActions {
                ScButton {
                    text: qsTr("Cancel")
                    onClicked: importLayoutDialog.close()
                }
                ScButton {
                    text: qsTr("Import")
                    variant: "primary"
                    enabled: importLayoutField.text.trim().length > 0
                    onClicked: {
                        const res = PageLayout.importLayout("home", importLayoutField.text)
                        if (res.ok) {
                            Router.toast(qsTr("Home layout imported"), "success")
                            importLayoutDialog.close()
                        } else {
                            Router.toast(res.error, "error")
                        }
                    }
                }
            }
        }
    }

    Dialog {
        id: renameLayoutDialog
        parent: Overlay.overlay
        x: Math.round(((parent ? parent.width : 420) - width) / 2)
        y: Keyboard.dialogY(parent, height)
        width: Math.min(400, (parent ? parent.width : 400) - 32)
        modal: true
        focus: true
        padding: 24
        title: ""
        Overlay.modal: Rectangle { color: Theme.overlay }
        onOpened: renameLayoutField.forceActiveFocus()
        onClosed: pane.pendingRenameLayout = ""

        background: SurfacePanel {
            radius: Theme.radiusXl
            fill: Theme.surface
            border.width: 1
            border.color: Theme.borderStrong
        }

        contentItem: Column {
            spacing: 14
            Text {
                width: parent.width
                text: qsTr("Rename Home layout")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textLg
                font.weight: Font.DemiBold
            }
            InlineField {
                id: renameLayoutField
                width: parent.width
                maximumLength: 40
                placeholderText: qsTr("Layout name")
                Accessible.name: qsTr("New layout name")
                onAccepted: {
                    const nextName = text.trim()
                    if (!nextName) return
                    if (PageLayout.renameNamedLayout("home", pane.pendingRenameLayout, nextName)) {
                        Router.toast(qsTr("Renamed to “%1”").arg(nextName), "success")
                        renameLayoutDialog.close()
                    } else {
                        Router.toast(qsTr("A layout with that name already exists"), "error")
                    }
                }
            }
            DialogActions {
                ScButton {
                    text: qsTr("Cancel")
                    onClicked: renameLayoutDialog.close()
                }
                ScButton {
                    text: qsTr("Rename")
                    variant: "primary"
                    enabled: renameLayoutField.text.trim().length > 0
                    onClicked: {
                        const nextName = renameLayoutField.text.trim()
                        if (PageLayout.renameNamedLayout("home", pane.pendingRenameLayout, nextName)) {
                            Router.toast(qsTr("Renamed to “%1”").arg(nextName), "success")
                            renameLayoutDialog.close()
                        } else {
                            Router.toast(qsTr("A layout with that name already exists"), "error")
                        }
                    }
                }
            }
        }
    }

    ConfirmDialog {
        id: resetHomeDialog
        heading: qsTr("Reset Home layout?")
        message: qsTr("This restores default section order, visibility and appearance on Home.")
        confirmText: qsTr("Reset Home")
        destructive: true
        onConfirmed: {
            pane.expandedKey = ""
            PageLayout.reset("home")
            Router.toast(qsTr("Home layout reset"), "success")
        }
    }
    ConfirmDialog {
        id: resetAllLayoutsDialog
        heading: qsTr("Reset all page layouts?")
        message: qsTr("This resets section order, visibility and appearance for Home, Comics, Novels and Shows.")
        confirmText: qsTr("Reset all")
        destructive: true
        onConfirmed: {
            pane.expandedKey = ""
            Router.arrangedPages.forEach(p => PageLayout.reset(p))
            Router.toast(qsTr("All page layouts reset"), "success")
        }
    }
}
