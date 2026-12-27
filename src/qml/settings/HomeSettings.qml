import QtQuick
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Home")
    iconName: "house"

    readonly property var homeSections: [
        { key: "greeting", label: qsTr("Greeting"), hasShelf: false },
        { key: "resume", label: qsTr("Pick up where you left off"), hasShelf: false },
        { key: "continue", label: qsTr("Continue reading"), hasShelf: true },
        { key: "updates", label: qsTr("New updates"), hasShelf: true },
        { key: "today", label: qsTr("Today"), hasShelf: true },
        { key: "comics", label: qsTr("Comics"), hasShelf: true },
        { key: "novels", label: qsTr("Novels"), hasShelf: true },
        { key: "anime", label: qsTranslate("ShowsPage", "Shows"), hasShelf: true },
        { key: "upcoming", label: qsTr("Upcoming"), hasShelf: true },
        { key: "story", label: qsTr("Your story"), hasShelf: false },
        { key: "wtr", label: qsTr("Want to read"), hasShelf: true },
        { key: "recentDownloads", label: qsTr("Recent downloads"), hasShelf: true },
        { key: "offlineReady", label: qsTr("Offline ready"), hasShelf: true }
    ]
    readonly property var homeKeys: homeSections.map(s => s.key)
    readonly property var orderedSections: {
        PageLayout.revision
        const order = PageLayout.order("home", pane.homeKeys)
        return order.map(k => pane.homeSections.find(s => s.key === k)).filter(Boolean)
    }
    property string expandedKey: ""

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
                        Row {
                            width: parent.width
                            spacing: 12
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 110
                                text: qsTr("Title")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            InlineField {
                                width: Math.max(120, parent.width - 122)
                                maximumLength: 60
                                placeholderText: entry.modelData.label
                                text: entry.look.title || ""
                                onEditingFinished: PageLayout.setLook("home", entry.key, "title", text.trim())
                            }
                        }
                        Row {
                            width: parent.width
                            spacing: 12
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 110
                                text: qsTr("Style")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Segmented {
                                options: [{ value: "row", label: qsTr("Row") }, { value: "grid", label: qsTr("Grid") },
                                          { value: "list", label: qsTr("List") }, { value: "chart", label: qsTr("Chart") }]
                                value: entry.look.style || "row"
                                onPicked: (v) => PageLayout.setLook("home", entry.key, "style", v)
                            }
                        }
                        Row {
                            width: parent.width
                            spacing: 12
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 110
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
                        Row {
                            visible: entry.look.style === "grid"
                            width: parent.width
                            spacing: 12
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 110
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
                        Row {
                            width: parent.width
                            spacing: 12
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 110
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
                        Row {
                            width: parent.width
                            spacing: 12
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 110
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
                        Row {
                            width: parent.width
                            spacing: 12
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 110
                                text: qsTr("Background")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Select {
                                width: Math.max(120, parent.width - 122)
                                model: [{ value: "none", label: qsTr("None") }, { value: "tonal", label: qsTr("Tonal") },
                                        { value: "glass", label: qsTr("Glass") }, { value: "accent", label: qsTr("Accent") }]
                                value: entry.look.background || "none"
                                onPicked: (v) => PageLayout.setLook("home", entry.key, "background", v)
                            }
                        }
                    }
                }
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
