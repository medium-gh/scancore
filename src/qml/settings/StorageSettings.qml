import QtQuick
import QtQuick.Dialogs
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Storage")
    iconName: "hard-drive"

    property var cacheTask: App.cacheSize()
    // Downloads' size, measured in the background too.
    property var downloadsTask: Downloads.sizeOnDisk()
    readonly property real cacheBytes: cacheTask && cacheTask.ok ? Number(cacheTask.result) : 0
    readonly property real cacheLimit: (App.settings.imageCacheMB || 512) * 1024 * 1024

    function report(task, success) {
        task.finished.connect(() => Router.toast(typeof success === "function" ? success(task.result) : success, "success"))
        task.failed.connect((error) => Router.toast(error, "error"))
    }

    FolderDialog {
        id: animeFolder
        onAccepted: App.setSetting("animeDownloadFolder", App.localPath(selectedFolder))
    }
    SettingsGroup {
        id: anime
        visible: !App.mobile
        title: qsTr("Anime downloads")
        readonly property string folder: App.settings.animeDownloadFolder || ""
        readonly property bool ready: visible && Downloads.hasFfmpeg()
        SettingRow {
            title: qsTr("Download folder")
            description: !anime.ready ? qsTr("Install FFmpeg for MKV files") : anime.folder || qsTr("App storage")
            Row {
                spacing: 6
                ScButton {
                    visible: !!anime.folder
                    text: qsTr("Reset")
                    onClicked: App.setSetting("animeDownloadFolder", "")
                }
                ScButton {
                    enabled: anime.ready
                    text: qsTr("Choose")
                    onClicked: animeFolder.open()
                }
            }
        }
    }

    FolderDialog {
        id: comicFolder
        onAccepted: App.setSetting("comicDownloadFolder", App.localPath(selectedFolder))
    }
    SettingsGroup {
        visible: Qt.platform.os !== "ios" && Downloads.hasFolderPicker()
        title: qsTr("Comic downloads")
        readonly property string folder: App.settings.comicDownloadFolder || ""
        id: comics
        SettingRow {
            title: qsTr("Download folder")
            description: !comics.folder ? qsTr("App storage") : Qt.platform.os === "android"
                ? decodeURIComponent(comics.folder.split("/").pop()) : comics.folder
            Row {
                spacing: 6
                ScButton {
                    visible: !!comics.folder
                    text: qsTr("Reset")
                    onClicked: App.setSetting("comicDownloadFolder", "")
                }
                ScButton {
                    text: qsTr("Choose")
                    onClicked: Qt.platform.os === "android" ? Downloads.pickFolder() : comicFolder.open()
                }
            }
        }
        SettingRow {
            visible: !!comics.folder
            title: qsTr("Format")
            Select {
                model: [{ value: "cbz", label: "CBZ" }, { value: "images", label: qsTr("Images") }]
                value: App.settings.comicDownloadFormat || "cbz"
                onPicked: v => App.setSetting("comicDownloadFormat", v)
            }
        }
    }

    SettingsGroup {
        title: qsTr("On this device")
        SettingRow {
            iconName: "layers"
            title: qsTr("Image cache")
            Row {
                spacing: 8
                Select {
                    model: [{ value: 256, label: qsTr("256 MB") }, { value: 512, label: qsTr("512 MB") }, { value: 1024, label: qsTr("1 GB") },
                            { value: 2048, label: qsTr("2 GB") }, { value: 4096, label: qsTr("4 GB") }]
                    value: App.settings.imageCacheMB || 512
                    onPicked: (v) => {
                        App.setSetting("imageCacheMB", v)
                        refreshCache.start()
                    }
                }
                ScButton {
                    text: qsTr("Clear")
                    onClicked: {
                        App.clearCache()
                        Router.toast(qsTr("Cache cleared"))
                        refreshCache.start()
                    }
                }
            }
        }
        // Usage meter for the cache.
        Item {
            width: parent.width
            height: 46
            Rectangle {
                x: 62
                y: 2
                width: parent.width - x - 16
                height: 6
                radius: 3
                color: Theme.surface3
                Rectangle {
                    width: Math.max(height, parent.width * Math.min(1, pane.cacheBytes / pane.cacheLimit))
                    height: parent.height
                    radius: 3
                    color: Theme.accent
                    Behavior on width { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
                }
            }
            Text {
                x: 62
                y: 16
                text: (pane.cacheTask && pane.cacheTask.ok ? App.formatBytes(pane.cacheBytes) : qsTr("Measuring…"))
                    + qsTr(" of ") + App.formatBytes(pane.cacheLimit)
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs + 1
            }
        }
        SettingRow {
            iconName: "download"
            title: qsTr("Downloaded chapters")
            description: (pane.downloadsTask && pane.downloadsTask.ok ? pane.downloadsTask.result : qsTr("Measuring…"))
                + (!App.mobile ? " · " + Downloads.folder() : "")
            ScButton {
                visible: !App.mobile
                // (Hidden, it still took its room in the row.)
                height: visible ? implicitHeight : 0
                width: visible ? implicitWidth : 0
                text: qsTr("Open folder")
                iconName: "folder-open"
                onClicked: App.openFolder(Downloads.folder())
            }
        }
        SettingRow {
            visible: !App.mobile
            iconName: "hard-drive"
            title: qsTr("App data")
            description: App.dataFolder
            ScButton { text: qsTr("Open folder"); iconName: "folder-open"; onClicked: App.openFolder(App.dataFolder) }
        }
    }
    Timer { id: refreshCache; interval: 800; onTriggered: pane.cacheTask = App.cacheSize() }

    property var recoveryTask: null
    property var copies: App.recoveryFiles()
    property bool scheduled: App.recoveryEnabled()
    function saveCopy() {
        recoveryTask = App.saveRecovery()
        recoveryTask.finished.connect(count => {
            pane.copies = App.recoveryFiles()
            Router.toast(qsTr("Backed up %1 titles").arg(count), "success")
        })
        recoveryTask.failed.connect(error => Router.toast(error, "error"))
    }
    function enableCopies(folder) {
        App.configureRecovery(folder, true)
        scheduled = true
        copies = App.recoveryFiles()
        saveCopy()
    }
    FolderDialog {
        id: destination
        onAccepted: {
            if (selectedFolder.toString().startsWith("file:")) pane.enableCopies(selectedFolder)
            else Router.toast(qsTr("Choose a local folder"), "error")
        }
    }
    SettingsGroup {
        title: qsTr("Library recovery")
        note: qsTr("Three daily copies")
        SettingRow {
            iconName: "shield-check"
            title: qsTr("Daily library copies")
            description: App.mobile ? qsTr("On this device. Uninstalling may erase copies.") : qsTr("Choose a private folder.")
            Toggle {
                checked: pane.scheduled
                onToggled: {
                    if (pane.scheduled) {
                        App.configureRecovery("", false)
                        pane.scheduled = false
                    } else if (App.mobile) pane.enableCopies("")
                    else destination.open()
                }
            }
        }
        // Those inside the app go when it is uninstalled.
        SettingRow {
            id: outside
            readonly property string folder: { App.dependOn(App.settings); return App.recoveryOutside() }
            visible: Qt.platform.os === "android" && pane.scheduled && Downloads.hasFolderPicker()
            iconName: "folder-open"
            title: qsTr("Copies in a folder too")
            description: folder ? Router.folderName(folder) : qsTr("Stay after uninstalling")
            Row {
                spacing: 6
                ScButton { visible: !!outside.folder; text: qsTr("Remove"); variant: "ghost"; onClicked: App.dropRecoveryOutside() }
                ScButton { text: qsTr("Choose"); onClicked: App.pickRecoveryOutside() }
            }
        }
        SettingRow {
            visible: pane.scheduled
            title: qsTr("Save a copy now")
            ScButton { text: qsTr("Save"); loading: !!pane.recoveryTask?.loading; onClicked: pane.saveCopy() }
        }
        Repeater {
            model: pane.copies
            SettingRow {
                required property var modelData
                title: modelData.date
                ScButton {
                    text: qsTr("Restore")
                    variant: "ghost"
                    onClicked: pane.preview(modelData.file)
                }
            }
        }
    }

    SettingsGroup {
        title: qsTr("Backup")
        SettingRow {
            iconName: "shield-check"
            title: qsTr("Back up everything")
            Row {
                spacing: 8
                ScButton { text: qsTr("Export"); iconName: "download"; onClicked: exportDialog.open() }
                ScButton { text: qsTr("Restore"); variant: "ghost"; onClicked: { pane.mergeMode = false; importDialog.open() } }
            }
        }
        SettingRow {
            iconName: "book-open"
            title: qsTr("Merge reading data")
            description: qsTr("Keep newer changes and sign-ins")
            ScButton { text: qsTr("Merge"); variant: "ghost"; onClicked: { pane.mergeMode = true; importDialog.open() } }
        }
    }

    FileDialog {
        id: exportDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "scancore"
        nameFilters: [qsTr("SCANCORE backup (*.scancore)")]
        selectedFile: "scancore-backup-" + Qt.formatDate(new Date(), "yyyy-MM-dd") + ".scancore"
        onAccepted: pane.report(App.exportBackup(selectedFile), qsTr("Backup saved"))
    }
    FileDialog {
        id: importDialog
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("SCANCORE backup (*.scancore *.json)"), qsTr("All files (*)")]
        onAccepted: pane.preview(selectedFile, pane.mergeMode)
    }
    property bool mergeMode: false
    function preview(file, merging = false) {
            const task = App.importBackup(file, true)
            task.finished.connect(info => {
                restore.file = file
                merging = merging || !!info.synced
                restore.merging = merging
                restore.message = info.synced ? qsTr("%1 library entries and %2 progress records. Newer changes here stay.").arg(info.entries).arg(info.progress)
                    : merging ? qsTr("Merge library entries, progress, bookmarks and notes? Newer changes and removals win. Local books and sign-ins stay on this device.")
                    : qsTr("This backup contains %1 library entries and %2 progress records. Restoring replaces all data in this profile, including settings and sign-ins, at the next start.")
                    .arg(info.entries).arg(info.progress)
                restore.open()
            })
            task.failed.connect(error => Router.toast(error, "error"))
    }
    ConfirmDialog {
        id: restore
        property url file
        property bool merging: false
        heading: merging ? qsTr("Merge reading data?") : qsTr("Restore this library?")
        confirmText: merging ? qsTr("Merge") : qsTr("Restore")
        destructive: !merging
        onConfirmed: pane.report(App.importBackup(file, false, merging), r => r)
    }
}
