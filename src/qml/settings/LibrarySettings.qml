import QtQuick
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Library")
    iconName: "library"

    SettingsGroup {
        title: qsTr("Updates")
        SettingRow {
            iconName: "refresh-cw"
            title: qsTr("Check for new chapters and episodes")
            Select {
                model: [{ value: 0, label: qsTr("Never") }, { value: 1, label: qsTr("Every hour") }, { value: 2, label: qsTr("Every 2 hours") },
                        { value: 6, label: qsTr("Every 6 hours") }, { value: 24, label: qsTr("Once a day") }]
                value: App.settings.libraryCheckHours === undefined ? 2 : Number(App.settings.libraryCheckHours)
                onPicked: (v) => App.setSetting("libraryCheckHours", v)
            }
        }
        SettingRow {
            iconName: "bell"
            title: qsTr("Notify me about new chapters and episodes")
            Toggle {
                checked: App.settings.notifyUpdates !== false
                onToggled: {
                    App.setSetting("notifyUpdates", checked)
                    if (checked && !Notifications.systemAllowed()) Notifications.askPermission()
                }
            }
        }
        // Switched on here but not allowed by the system: nothing would show.
        SettingRow {
            readonly property bool blocked: {
                App.dependOn(Qt.application.state)
                return App.platform === "android" && App.settings.notifyUpdates !== false && !Notifications.systemAllowed()
            }
            visible: blocked
            iconName: "bell"
            iconTint: Theme.danger
            title: qsTr("Android is not showing SCANCORE's notifications")
            description: qsTr("Allow them in Android's settings")
            ScButton {
                text: qsTr("Allow")
                variant: "primary"
                compact: true
                onClicked: Notifications.askPermission()
            }
        }
        SettingRow {
            iconName: "list"
            title: qsTr("One notification per check")
            Toggle { checked: App.settings.notifyDigest === true; onToggled: App.setSetting("notifyDigest", checked) }
        }
        SettingRow {
            iconName: "megaphone"
            title: qsTr("Announcements from SCANCORE")
            Toggle { checked: App.settings.announcements !== false; onToggled: App.setSetting("announcements", checked) }
        }
    }

    // Every list in the library's order (issue #9): the built-in ones can
    // be renamed, moved and hidden; the user's own can be removed too.
    readonly property var allLists: Router.libraryCategories("", true)
    readonly property int ownCount: allLists.filter(l => l.custom).length
    // A list made in one part of the library: which.
    readonly property var partNames: ({ comic: qsTr("Comics"), novel: qsTr("Novels"), anime: qsTranslate("ShowsPage", "Shows"), music: qsTr("Music") })
    ConfirmDialog {
        id: listName
        property string listId: ""
        asksText: true
        heading: listId ? qsTr("Rename list") : qsTr("New list")
        placeholder: qsTr("Name, like Isekai or Weekly")
        confirmText: listId ? qsTr("Rename") : qsTr("Add")
        onConfirmed: listId ? Library.renameCategory(listId, value) : Library.addCategory(value)
        function ask(id, name) { listId = id; value = name; open() }
    }
    ConfirmDialog {
        id: listRemove
        property var list: null
        heading: list ? qsTr("Remove the list %1?").arg(list.label) : ""
        message: qsTr("Its series stay in your library.")
        confirmText: qsTr("Remove")
        destructive: true
        onConfirmed: Library.removeCategory(list.value)
    }

    // Live list counts (#49): load entry IDs and refresh when library/lists change.
    property var listIds: []
    property var listEntriesTask: null
    function refreshListCounts() {
        const task = Library.entries("", true)
        listEntriesTask = task
        task.finished.connect((rows) => {
            if (listEntriesTask !== task) return
            const list = Array.isArray(rows) ? rows : []
            pane.listIds = list.map(r => String(r.id || "")).filter(id => id.length > 0)
        })
    }
    readonly property var liveListCounts: {
        App.dependOn(Library.revision, Library.listsRevision)
        if (!pane.listIds.length) return ({})
        return Library.listCounts(pane.listIds)
    }
    Component.onCompleted: refreshListCounts()
    Connections {
        target: Library
        function onChanged() { pane.refreshListCounts() }
        function onListsChanged() { pane.refreshListCounts() }
    }

    SettingsGroup {
        title: qsTr("Lists")
        // Live list-count summary chips.
        Flow {
            x: 16
            width: parent.width - 32
            topPadding: 12
            bottomPadding: 4
            spacing: 6
            visible: pane.allLists.length > 0
            Repeater {
                model: pane.allLists
                Rectangle {
                    required property var modelData
                    readonly property int count: Number(pane.liveListCounts[modelData.value] || 0)
                    width: chipRow.implicitWidth + 16
                    height: 26
                    radius: 13
                    color: count > 0 ? Theme.alpha(Theme.accent, 0.14) : Theme.surface2
                    Row {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: 5
                        Text {
                            text: modelData.label
                            color: parent.parent.count > 0 ? Theme.text : Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs
                            font.weight: Font.Medium
                        }
                        Text {
                            text: String(parent.parent.count)
                            color: parent.parent.count > 0 ? Theme.accent : Theme.textFaint
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.textXs
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
        }
        // Mihon's default category.
        SettingRow {
            iconName: "bookmark-plus"
            title: qsTr("Add new series to")
            Select {
                implicitWidth: 200
                model: pane.allLists
                value: App.settings.newSeriesList || "reading"
                onPicked: (v) => App.setSetting("newSeriesList", v)
            }
        }
        Repeater {
            model: pane.allLists
            SettingRow {
                required property var modelData
                required property int index
                iconName: modelData.custom ? "list" : "bookmark"
                title: modelData.label
                description: modelData.hidden ? qsTr("Hidden from the library")
                    : modelData.renamed ? qsTr("Built-in list, first called %1").arg(modelData.defaultLabel)
                    : pane.partNames[modelData.media] || ""
                opacity: modelData.hidden ? 0.7 : 1
                Row {
                    spacing: 2
                    IconButton { iconName: "pencil"; tip: qsTr("Rename"); onClicked: listName.ask(modelData.value, modelData.label) }
                    IconButton {
                        iconName: modelData.hidden ? "eye-off" : "eye"
                        tip: modelData.hidden ? qsTr("Show in the library") : qsTr("Hide from the library")
                        active: modelData.hidden
                        onClicked: Library.setCategoryHidden(modelData.value, !modelData.hidden)
                    }
                    IconButton { iconName: "chevron-up"; tip: qsTr("Move up"); enabled: index > 0; opacity: enabled ? 1 : 0.35; onClicked: Library.moveCategory(modelData.value, -1) }
                    IconButton { iconName: "chevron-down"; tip: qsTr("Move down"); enabled: index < pane.allLists.length - 1; opacity: enabled ? 1 : 0.35; onClicked: Library.moveCategory(modelData.value, 1) }
                    // Built-in lists cannot go: the space keeps the columns.
                    IconButton {
                        iconName: modelData.custom ? "trash" : "rotate-ccw"
                        tip: modelData.custom ? qsTr("Remove list") : qsTr("Use the name %1").arg(modelData.defaultLabel)
                        enabled: modelData.custom || modelData.renamed
                        opacity: enabled ? 1 : 0
                        onClicked: {
                            if (modelData.custom) { listRemove.list = modelData; listRemove.open() }
                            else Library.renameCategory(modelData.value, "")
                        }
                    }
                }
            }
        }
        SettingRow {
            iconName: "plus"
            title: pane.ownCount ? qsTr("Add another list") : qsTr("Add a list")
            ScButton { text: qsTr("New list"); iconName: "plus"; onClicked: listName.ask("", "") }
        }
    }

    // Library lists as chips that switch a list setting's members.
    component ListChips: Flow {
        id: chips
        property string setting
        property string media: ""
        readonly property var chosen: App.settings[setting] || []
        width: Math.min(520, pane.width - 120)
        spacing: 6
        Repeater {
            model: Router.libraryCategories(chips.media, true)
            Chip {
                required property var modelData
                text: modelData.label
                selected: chips.chosen.indexOf(modelData.value) >= 0
                onClicked: {
                    const next = chips.chosen.filter(v => v !== modelData.value)
                    if (!selected) next.push(modelData.value)
                    App.setSetting(chips.setting, next)
                }
            }
        }
    }

    SettingsGroup {
        title: qsTr("Which series are checked")
        SettingRow {
            iconName: "list-checks"
            title: qsTr("Lists")
            wide: true
            ListChips { setting: "updateLists" }
        }
        SettingRow {
            iconName: "check"
            title: qsTr("Skip finished series")
            Toggle { checked: App.settings.updateSkipFinished !== false; onToggled: App.setSetting("updateSkipFinished", checked) }
        }
        SettingRow {
            iconName: "book-open"
            title: qsTr("Skip series with chapters left to read")
            Toggle { checked: App.settings.updateSkipUnread === true; onToggled: App.setSetting("updateSkipUnread", checked) }
        }
        SettingRow {
            iconName: "clock"
            title: qsTr("Skip series you have not started")
            Toggle { checked: App.settings.updateSkipNotStarted === true; onToggled: App.setSetting("updateSkipNotStarted", checked) }
        }
        SettingRow {
            iconName: "calendar"
            title: qsTr("Skip series not due a chapter yet")
            Toggle { checked: App.settings.updateSkipNotDue !== false; onToggled: App.setSetting("updateSkipNotDue", checked) }
        }
        SettingRow {
            iconName: "wifi-off"
            title: qsTr("Check by itself only on Wi-Fi")
            Toggle { checked: App.settings.updateOnlyUnmetered === true; onToggled: App.setSetting("updateOnlyUnmetered", checked) }
        }
        SettingRow {
            visible: App.platform === "android"
            iconName: "battery-warning"
            title: qsTr("Check by itself only while charging")
            Toggle { checked: App.settings.updateOnlyCharging === true; onToggled: App.setSetting("updateOnlyCharging", checked) }
        }
    }

    SettingsGroup {
        title: qsTr("Downloads")
        SettingRow {
            iconName: "download"
            title: qsTr("Download new chapters")
            wide: true
            ListChips { setting: "autoDownloadLists" }
        }
        SettingRow {
            visible: Anime.nativePlayerAvailable
            iconName: "download"
            title: qsTr("Download new episodes")
            wide: true
            ListChips { setting: "autoDownloadEpisodeLists"; media: "anime" }
        }
        SettingRow {
            visible: Anime.nativePlayerAvailable && Array.from(App.settings.autoDownloadEpisodeLists || []).length > 0
            iconName: "languages"
            title: qsTr("Audio of new episodes")
            Select {
                model: VideoPrefs.downloadVoices
                value: App.settings.autoDownloadAudio || ""
                onPicked: (v) => App.setSetting("autoDownloadAudio", v)
            }
        }
        SettingRow {
            visible: Anime.nativePlayerAvailable
            iconName: "tv"
            title: qsTr("Quality of downloaded episodes")
            Select {
                model: VideoPrefs.downloadHeights
                value: Number(App.settings.downloadHeight) || 0
                onPicked: (v) => App.setSetting("downloadHeight", v)
            }
        }
        SettingRow {
            iconName: "trash"
            title: qsTr("Delete chapters and episodes once finished")
            Select {
                model: VideoPrefs.finishedStay
                value: VideoPrefs.finishedKept
                onPicked: (v) => VideoPrefs.keepFinished(v)
            }
        }
        SettingRow {
            iconName: "layers"
            title: qsTr("Downloads at once")
            Select {
                model: [1, 2, 3, 4, 5].map(n => ({ value: n, label: String(n) }))
                value: Number(App.settings.downloadsAtOnce) || 3
                onPicked: (v) => App.setSetting("downloadsAtOnce", v)
            }
        }
        SettingRow {
            iconName: "gauge"
            title: qsTr("Download speed")
            Select {
                model: VideoPrefs.downloadSpeeds
                value: Number(App.settings.downloadSpeed) || 0
                onPicked: (v) => App.setSetting("downloadSpeed", v)
            }
        }
        SettingRow {
            iconName: "hard-drive"
            title: qsTr("Room for episodes kept downloaded")
            Select {
                model: [2, 5, 10, 20, 50, 100].map(n => ({ value: n, label: qsTr("%1 GB").arg(n) }))
                value: App.settings.keptEpisodesGB || 5
                onPicked: (v) => { App.setSetting("keptEpisodesGB", v); Downloads.tend() }
            }
        }
    }

    SettingsGroup {
        visible: !App.mobile
        title: qsTr("Background")
        SettingRow {
            iconName: "minimize"
            title: qsTr("Keep running in the tray when the window closes")
            Toggle { checked: App.settings.closeToTray === true; onToggled: App.setSetting("closeToTray", checked) }
        }
    }

    SettingsGroup {
        visible: App.platform === "android"
        title: qsTr("Background")
        SettingRow {
            iconName: App.batteryRestricted ? "battery-warning" : "check"
            title: App.batteryRestricted ? qsTr("Battery optimisation stops SCANCORE in the background")
                                         : qsTr("SCANCORE can run in the background")
            description: App.batteryRestricted
                ? qsTr("Android stops it soon after you leave.")
                : qsTr("Update checks, downloads and reading aloud carry on when you leave the app.")
            ScButton {
                visible: App.batteryRestricted
                text: qsTr("Allow")
                onClicked: App.askBatteryUnrestricted()
            }
        }
    }
}
