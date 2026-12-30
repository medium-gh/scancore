import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtCore as Core
import Scancore

// Other services: lists on AniList and MyAnimeList that follow what you
// finish, Discord showing what you read, and libraries brought in from
// Mihon, AniList or MyAnimeList.
SettingsPane {
    id: pane
    title: qsTr("Connections")
    iconName: "link"

    property var importTask: null
    property string importing: ""
    property var matchTask: null
    property var exportTask: null
    // Rows of the waiting list on screen: a big import leaves thousands,
    // and a page of every one of them took seconds to build and to tear
    // down on phones (#33), so more come 50 at a time.
    property int waitingShown: 6
    readonly property var waiting: Importer.unmatched
    property var positionChoices: Sync.positionChoices()

    function reloadConflicts() {
        pane.positionChoices = Sync.positionChoices()
    }

    function resolveConflict(token, previous) {
        const ok = Sync.choosePosition(token, previous)
        if (!ok) Router.toast(qsTr("Position already changed"), "info")
        else Router.toast(previous ? qsTr("Restored previous position") : qsTr("Kept synced position"), "success")
        pane.reloadConflicts()
    }

    Connections {
        target: Sync
        function onChanged() { if (pane.visible) pane.reloadConflicts() }
    }
    Connections {
        target: Library
        function onChanged() { if (pane.visible) pane.reloadConflicts() }
    }
    onVisibleChanged: if (visible) pane.reloadConflicts()

    function imported(task, what) {
        pane.importTask = task
        pane.importing = what
        task.finished.connect((r) => {
            const parts = [r.imported === 1 ? qsTr("1 series added") : r.imported + qsTr(" series added")]
            if (r.progress > 0) parts.push(r.progress + (r.progress === 1 ? qsTr(" chapter or episode") : qsTr(" chapters and episodes")) + qsTr(" marked"))
            if (r.unmatched > 0) parts.push(r.unmatched + qsTr(" waiting to be found"))
            if (r.downloadsLinked > 0) parts.push(qsTr("%1 downloaded chapters linked").arg(r.downloadsLinked))
            if (r.extensionsInstalled > 0) parts.push(qsTr("%1 extensions installed").arg(r.extensionsInstalled))
            if (r.hiddenLists > 0) parts.push(qsTr("%1 hidden lists stay hidden").arg(r.hiddenLists))
            if (r.merged > 0) parts.push(qsTr("%1 merged entries came in as their main source").arg(r.merged))
            // Komikku / TachiyomiSY extras without a place here.
            if (r.customInfo > 0) parts.push(qsTr("edited titles, covers and descriptions of %1 series stay in the other app").arg(r.customInfo))
            if (r.savedSearches > 0) parts.push(qsTr("%1 saved searches stay in the other app").arg(r.savedSearches))
            Router.toast(parts.join(" · "), "success")
        })
        task.failed.connect((error) => Router.toast(error, "error"))
    }

    // ------------------------------------------------------------ tracking

    SettingsGroup {
        title: qsTr("Tracking")

        // The catalogues the Comics, Novels and Anime pages browse and search.
        SettingRow {
            iconName: "compass"
            title: qsTr("Comics catalogue")
            CataloguePicker { media: "comic" }
        }
        SettingRow {
            iconName: "compass"
            title: qsTr("Novels catalogue")
            Select {
                title: qsTr("Novels catalogue")
                model: [{ value: "anilist", label: "AniList" }, { value: "novelupdates", label: "Novel Updates" }]
                    .concat(Trackers.malAvailable ? [{ value: "mal", label: "MyAnimeList" }] : [])
                    .concat([{ value: "none", label: qsTr("None") }])
                value: App.settings.catalogNovel || "anilist"
                onPicked: v => App.setSetting("catalogNovel", v)
            }
        }
        SettingRow {
            visible: Trackers.malAvailable
            iconName: "compass"
            title: qsTr("Anime catalogue")
            CataloguePicker { media: "anime" }
        }
        Repeater {
            model: Trackers.services
            SettingRow {
                id: trackerRow
                required property var modelData
                readonly property var look: ({
                    anilist: ["brand-anilist", Theme.dark ? "#3db4f2" : "#0b7fc0", ""],
                    mal: ["brand-mal", Theme.dark ? "#6d8fe0" : "#2e51a2", ""],
                    comick: ["book-open", Theme.dark ? "#a78bfa" : "#7c3aed", ""],
                    kitsu: ["brand-kitsu", Theme.dark ? "#f87171" : "#e0533b", ""],
                    mangaupdates: ["book-open", Theme.dark ? "#fb923c" : "#c2410c", ""],
                    shikimori: ["list", Theme.dark ? "#94a3b8" : "#475569", ""],
                    bangumi: ["list", Theme.dark ? "#f472b6" : "#db2777", ""],
                    simkl: ["brand-simkl", Theme.dark ? "#a3a3a3" : "#262626", ""],
                    novellist: ["book-text", Theme.dark ? "#34d399" : "#047857", ""],
                    novelupdates: ["book-text", Theme.dark ? "#60a5fa" : "#1d4ed8", ""],
                    mangabaka: ["book-open", Theme.dark ? "#f59e0b" : "#b45309", ""]
                }[modelData.key] || (modelData.auth === "server"
                    ? ["hard-drive", Theme.textMuted, qsTr("Your server")]
                    : ["link", Theme.textMuted, ""]))
                iconName: look[0]
                iconTint: look[1]
                title: modelData.key === "comick" ? qsTr("Comick") : modelData.label
                description: modelData.auth === "server" ? look[2] : connector.status || look[2]
                TrackerConnect { id: connector; visible: trackerRow.modelData.auth !== "server"; service: trackerRow.modelData.key }
            }
        }
        SettingRow {
            visible: Trackers.anyConnected
            iconName: "refresh-cw"
            title: qsTr("Update trackers with")
            Select {
                title: qsTr("Update trackers with")
                model: [{ value: "all", label: qsTr("Everything") }, { value: "linked", label: qsTr("Only what I link") },
                    { value: "none", label: qsTr("Nothing") }]
                value: App.settings.trackerUpdates || "all"
                onPicked: v => App.setSetting("trackerUpdates", v)
            }
        }
        SettingRow {
            visible: Trackers.anyConnected && App.settings.trackerUpdates !== "none"
            iconName: "cloud"
            title: qsTr("Bring progress back")
            description: qsTr("What you read or watched elsewhere")
            Toggle {
                checked: App.settings.trackerPull === true
                onToggled: { App.setSetting("trackerPull", checked); if (checked) Trackers.pull() }
            }
        }
        SettingRow {
            visible: Trackers.anyConnected
            iconName: "refresh-cw"
            title: qsTr("Sync trackers now")
            description: qsTr("Pulls your latest progress from connected trackers.")
            ScButton {
                text: qsTr("Sync now")
                variant: "tonal"
                compact: true
                onClicked: {
                    Trackers.pull()
                    Router.toast(qsTr("Syncing trackers…"))
                }
            }
        }
        SettingRow {
            visible: Trackers.services.some(s => s.key === "simkl" && s.connected)
            iconName: "brand-simkl"
            title: qsTr("Pull Simkl progress")
            description: qsTr("Fetches watched anime and shows directly from Simkl.")
            ScButton {
                text: qsTr("Pull Simkl")
                variant: "tonal"
                compact: true
                onClicked: {
                    Trackers.pullSimkl()
                    Router.toast(qsTr("Pulling from Simkl…"))
                }
            }
        }
    }

    // ------------------------------------------------------------ sync identity

    SettingsGroup {
        title: qsTr("Sync identity")
        SettingRow {
            iconName: "smartphone"
            title: qsTr("This device")
            description: Sync.deviceName || qsTr("Unnamed device")
        }
        SettingRow {
            iconName: "user-round"
            title: qsTr("Sync account")
            description: Sync.user
                ? Sync.user + (Sync.kind ? " · " + Sync.kind : "")
                : (Sync.kind ? Sync.kind : qsTr("Not signed in"))
        }
        SettingRow {
            iconName: "cloud"
            title: qsTr("Linked devices")
            description: Sync.devices.length === 1
                ? qsTr("1 device synced")
                : qsTr("%1 devices synced").arg(Sync.devices.length)
        }
    }

    // ------------------------------------------------------------ sync conflicts

    SettingsGroup {
        visible: pane.positionChoices.length > 0
        title: qsTr("Sync conflicts · %1").arg(pane.positionChoices.length)
        note: qsTr("Choose which reading or watching position to keep.")
        Repeater {
            model: pane.positionChoices
            SettingRow {
                required property var modelData
                iconName: "link"
                title: (modelData.title || qsTr("Series")) + (modelData.unit ? " · " + modelData.unit : "")
                description: qsTr("Previous %1% · Synced %2%")
                    .arg(Math.round((modelData.before || 0) * 100))
                    .arg(Math.round((modelData.after || 0) * 100))
                wide: Theme.compact
                Flow {
                    width: Theme.compact ? parent.controlLimit : implicitWidth
                    spacing: 6
                    ScButton {
                        text: qsTr("Restore %1%").arg(Math.round((modelData.before || 0) * 100))
                        variant: "tonal"
                        compact: true
                        onClicked: pane.resolveConflict(modelData.token, true)
                    }
                    ScButton {
                        text: qsTr("Keep %1%").arg(Math.round((modelData.after || 0) * 100))
                        variant: "ghost"
                        compact: true
                        onClicked: pane.resolveConflict(modelData.token, false)
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ songs played

    SettingsGroup {
        visible: App.settings.musicSection === true
        title: qsTr("Songs you play")
        Repeater {
            model: Scrobbler.services
            SettingRow {
                id: songsRow
                required property var modelData
                iconName: modelData.key === "lastfm" ? "brand-lastfm" : "music"
                iconTint: modelData.key === "lastfm" ? (Theme.dark ? "#ff5c5c" : "#d51007") : (Theme.dark ? "#f08a4b" : "#c4571b")
                title: modelData.label
                description: scrobbles.status
                ScrobbleConnect { id: scrobbles; service: songsRow.modelData }
            }
        }
    }

    // ------------------------------------------------------------ Discord

    SettingsGroup {
        visible: Presence.available
        title: qsTr("Discord")
        note: qsTr("Needs the Discord app")
        SettingRow {
            iconName: "brand-discord"
            iconTint: Theme.dark ? "#8c9eff" : "#5865f2"
            title: qsTr("Show what you read, watch and play on Discord")
            description: App.settings.discordPresence !== true ? qsTr("Off") : Presence.connected ? qsTr("Connected to Discord") : Presence.missing ? qsTranslate("SourcesSettings", "Not installed") : qsTr("Discord is not running")
            Toggle { checked: App.settings.discordPresence === true; onToggled: App.setSetting("discordPresence", checked) }
        }
        SettingRow {
            visible: App.settings.discordPresence === true
            iconName: "eye-off"
            title: qsTr("Keep titles private")
            description: qsTr("“Reading a comic”")
            Toggle { checked: App.settings.discordHideTitles === true; onToggled: App.setSetting("discordHideTitles", checked) }
        }
    }

    // ------------------------------------------------------------ imports

    SettingsGroup {
        title: qsTr("Bring your library")
        SettingRow {
            iconName: "book-open"
            title: qsTr("Comic and anime backup")
            description: ".tachibk, .proto.gz"
            ScButton {
                text: qsTr("Choose file")
                iconName: "folder-open"
                loading: pane.importing === "mihon" && pane.importTask !== null && pane.importTask.loading
                enabled: !(pane.importTask && pane.importTask.loading)
                onClicked: mihonDialog.open()
            }
        }
        SettingRow {
            iconName: "download"
            title: qsTr("Downloaded chapters")
            description: mihonFolder.summary
            Row {
                spacing: 8
                IconButton {
                    visible: mihonFolder.linked
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "refresh-cw"
                    tip: qsTr("Look again")
                    enabled: !mihonFolder.linking
                    onClicked: Downloads.relinkMihon()
                }
                ScButton {
                    text: mihonFolder.linked ? qsTr("Add folder") : qsTr("Choose folder")
                    iconName: "folder-open"
                    loading: mihonFolder.pending !== "" && mihonFolder.linking
                    onClicked: mihonFolder.open()
                }
            }
        }
        SettingRow {
            iconName: "book-text"
            title: qsTr("Novel backup")
            description: ".zip"
            ScButton {
                text: qsTr("Choose file")
                iconName: "folder-open"
                loading: pane.importing === "lnreader" && pane.importTask !== null && pane.importTask.loading
                enabled: !(pane.importTask && pane.importTask.loading)
                onClicked: lnreaderDialog.open()
            }
        }
        SettingRow {
            iconName: "download"
            title: qsTr("Export comics")
            description: ".tachibk"
            ScButton {
                text: qsTr("Save file")
                iconName: "download"
                loading: pane.exportTask !== null && pane.exportTask.loading
                onClicked: mihonSaveDialog.open()
            }
        }
        SettingRow {
            iconName: "list"
            title: "AniList"
            Row {
                spacing: 8
                InlineField {
                    id: anilistUser
                    width: Theme.compact ? 160 : 190
                    placeholderText: qsTr("User name")
                    inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                    onAccepted: anilistImport.clicked()
                }
                ScButton {
                    id: anilistImport
                    text: qsTr("Import")
                    loading: pane.importing === "anilist" && pane.importTask !== null && pane.importTask.loading
                    enabled: anilistUser.text.trim().length > 0 && !(pane.importTask && pane.importTask.loading)
                    onClicked: pane.imported(Importer.importAniList(anilistUser.text), "anilist")
                }
            }
        }
        SettingRow {
            visible: Trackers.comickAvailable
            iconName: "book-open"
            title: qsTr("Comick")
            description: Trackers.comick.name ? qsTr("Everything ") + Trackers.comick.name + qsTr(" follows on Comick.")
                : qsTr("Connect Comick above to bring in what you follow there.")
            ScButton {
                text: qsTr("Import")
                enabled: !!Trackers.comick.name && !(pane.importTask && pane.importTask.loading)
                loading: pane.importing === "comick" && pane.importTask !== null && pane.importTask.loading
                onClicked: pane.imported(Importer.importComick(), "comick")
            }
        }
        SettingRow {
            iconName: "book-open"
            title: "MangaBaka"
            description: Trackers.account("mangabaka").name ? qsTr("Your MangaBaka library") : qsTr("Connect MangaBaka above first")
            ScButton {
                text: qsTr("Import")
                enabled: !!Trackers.account("mangabaka").name && !(pane.importTask && pane.importTask.loading)
                loading: pane.importing === "mangabaka" && pane.importTask !== null && pane.importTask.loading
                onClicked: pane.imported(Importer.importMangaBaka(), "mangabaka")
            }
        }
        SettingRow {
            iconName: "bookmark"
            title: "MyAnimeList"
            description: qsTr("From MyAnimeList's export page")
            Row {
                spacing: 8
                ScButton {
                    text: qsTr("Export page")
                    iconName: "external-link"
                    variant: "ghost"
                    onClicked: App.openUrl("https://myanimelist.net/panel.php?go=export")
                }
                ScButton {
                    text: qsTr("Choose file")
                    iconName: "folder-open"
                    loading: pane.importing === "mal" && pane.importTask !== null && pane.importTask.loading
                    enabled: !(pane.importTask && pane.importTask.loading)
                    onClicked: malDialog.open()
                }
            }
        }
    }

    FileDialog {
        id: mihonDialog
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Comic and anime backup (*.tachibk *.proto.gz)"), qsTr("All files (*)")]
        onAccepted: {
            mihonImport.start(selectedFile)
            pane.importTask = mihonImport.task
            pane.importing = "mihon"
        }
    }
    MihonFolderPicker { id: mihonFolder }
    MihonImportDialog {
        id: mihonImport
        onImportStarted: (task) => pane.imported(task, "mihon")
    }
    FileDialog {
        id: lnreaderDialog
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Novel backup (*.zip)"), qsTr("All files (*)")]
        onAccepted: pane.imported(Importer.importLNReader(selectedFile), "lnreader")
    }
    FileDialog {
        id: mihonSaveDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "tachibk"
        // Resolve a file URL only after SaveFile mode has been applied.
        Component.onCompleted: {
            const folders = Core.StandardPaths.standardLocations(Core.StandardPaths.DocumentsLocation)
            if (folders.length && folders[0].toString().startsWith("file:") && !App.mobile)
                selectedFile = folders[0].toString().replace(/\/$/, "") + "/scancore.tachibk"
        }
        nameFilters: [qsTr("Comic backup (*.tachibk *.proto.gz)")]
        onAccepted: {
            pane.exportTask = Importer.exportMihon(selectedFile)
            pane.exportTask.finished.connect((r) => Router.toast(qsTr("Saved %1 series").arg(r.exported)
                + (r.skipped > 0 ? qsTr(" · %1 from built-in sources left out").arg(r.skipped) : ""), "success"))
            pane.exportTask.failed.connect((error) => Router.toast(error, "error"))
        }
    }
    FileDialog {
        id: malDialog
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("MyAnimeList export (*.xml *.xml.gz *.gz)"), qsTr("All files (*)")]
        onAccepted: pane.imported(Importer.importMal(selectedFile), "mal")
    }

    // Titles from an import that no source had yet.
    SettingsGroup {
        visible: pane.waiting.length > 0
        title: qsTr("Waiting to be found · ") + pane.waiting.length
        SettingRow {
            iconName: "search"
            title: qsTr("Look for them on every source")
            description: pane.matchTask && pane.matchTask.loading ? qsTr("Searching… this can take a few minutes.")
                : qsTr("Adds the ones a source has under exactly the same title.")
            ScButton {
                variant: "primary"
                text: pane.matchTask && pane.matchTask.loading ? qsTr("Stop") : qsTr("Find them")
                onClicked: {
                    if (pane.matchTask && pane.matchTask.loading) {
                        pane.matchTask.cancel()
                        return
                    }
                    pane.matchTask = Importer.matchAll()
                    pane.matchTask.finished.connect((r) => Router.toast(r.matched > 0
                        ? qsTr("Found ") + r.matched + (r.left > 0 ? " · " + r.left + qsTr(" still waiting") : "") : qsTr("None found yet"), r.matched > 0 ? "success" : "info"))
                    pane.matchTask.failed.connect((error) => { if (error !== "Cancelled") Router.toast(error, "error") })
                }
            }
        }
        Repeater {
            model: pane.waiting.slice(0, pane.waitingShown)
            SettingRow {
                required property var modelData
                iconName: modelData.media === "novel" ? "book-text" : modelData.media === "anime" ? "tv" : "book-open"
                title: modelData.title
                description: (modelData.media === "novel" ? qsTr("Novel") : modelData.media === "anime" ? qsTranslate("ShowsPage", "Shows") : qsTr("Comic"))
                    + (modelData.read > 0 ? " · " + modelData.read + (modelData.media === "anime" ? qsTr(" watched") : qsTr(" read")) : "")
                    + (modelData.source ? qsTr(" · from ") + modelData.source : "")
                IconButton {
                    iconName: "x"
                    tip: qsTr("Forget")
                    onClicked: Importer.forget(modelData.title)
                }
            }
        }
        Item {
            width: parent.width
            height: 56
            Rectangle { x: 16; width: parent.width - 16; height: 1; color: Theme.border }
            ScButton {
                visible: pane.waiting.length > pane.waitingShown
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Show %1 more").arg(Math.min(50, pane.waiting.length - pane.waitingShown))
                variant: "ghost"
                compact: true
                onClicked: pane.waitingShown += 50
            }
            ScButton {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Forget all")
                variant: "ghost"
                compact: true
                onClicked: forgetConfirm.open()
            }
        }
    }

    ConfirmDialog {
        id: forgetConfirm
        heading: qsTr("Forget these titles?")
        message: qsTr("SCANCORE stops looking for them.")
        confirmText: qsTr("Forget all")
        destructive: true
        onConfirmed: Importer.forgetAll()
    }
}
