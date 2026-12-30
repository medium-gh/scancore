import QtQuick
import QtQuick.Dialogs
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Sources")
    iconName: "globe"

    // Every source's key, for the sources gone from under saved series.
    readonly property var comicKeys: { App.dependOn(Extensions.revision); return Comics.sourceKeys() }
    readonly property var allNovelSources: { App.dependOn(Extensions.revision); return Novels.sources() }

    // Saved series per source, to move them elsewhere.
    readonly property var comicCounts: { App.dependOn(Library.revision); return Library.sourceCounts("comic") }
    readonly property var novelCounts: { App.dependOn(Library.revision); return Library.sourceCounts("novel") }
    // Sources the library still has series on that are not here: switched
    // off for everyone, or (extension) their extension is not installed.
    readonly property var goneSources: {
        const out = []
        const known = new Set(comicKeys.concat(allNovelSources.map(s => s.key)))
        for (const [media, counts] of [["comic", comicCounts], ["novel", novelCounts]])
            for (const key of Object.keys(counts))
                if (!known.has(key) && key !== "local" && !(media === "novel" && Novels.isExtension(key))) {
                    // Named by its site when its links say which.
                    const link = String((Library.seriesOn(media, key)[0] || {}).sourceUrl || "")
                    const host = (link.match(/^https?:\/\/(?:www\.)?([^\/]+)/) || [])[1]
                    const extension = /^[a-z]+:./.test(key)
                    const offer = extension ? Extensions.offering(key) : ({})
                    // Installed, and only kept from this profile.
                    if (offer.installed) continue
                    out.push({ media: media, key: key, extension: extension, offered: !!offer.pkg && offer.ready,
                               label: host || offer.source || (extension ? qsTr("Unknown extension") : key), count: counts[key] })
                }
        return out
    }
    readonly property var goneGroups: [
        { title: qsTr("Not installed"), note: qsTr("Progress is kept. Install them to keep reading."), rows: goneSources.filter(s => s.extension) },
        { title: qsTr("No longer available"), note: qsTr("Progress is kept. Move them to keep reading."), rows: goneSources.filter(s => !s.extension) }]

    function moveFrom(media, key, label) {
        migrate.start(Library.seriesOn(media, key).map(r => Object.assign({ sourceLabel: label }, r)))
    }

    MigrateDialog { id: migrate }

    readonly property int builtinCount: {
        App.dependOn(Extensions.revision)
        return Comics.builtinSources().length
    }
    readonly property int extensionSourceCount: {
        App.dependOn(Extensions.revision)
        return Math.max(0, comicKeys.length - builtinCount)
    }
    property var refreshSourcesTask: null
    function refreshSourceList() {
        if (refreshSourcesTask && refreshSourcesTask.loading) return
        const task = App.refreshSources()
        refreshSourcesTask = task
        task.finished.connect(() => Router.toast(qsTr("Source list refreshed"), "success"))
        task.failed.connect((err) => Router.toast(err || qsTr("Could not refresh sources"), "error"))
    }

    SettingsGroup {
        title: qsTr("Overview")
        SettingRow {
            iconName: "globe"
            title: qsTr("Built-in vs extensions")
            description: qsTr("%1 built-in · %2 extension sources · list v%3")
                .arg(pane.builtinCount).arg(pane.extensionSourceCount).arg(App.manifestVersion)
            ScButton {
                text: qsTr("Refresh")
                iconName: "refresh-cw"
                compact: true
                variant: "tonal"
                loading: !!pane.refreshSourcesTask && pane.refreshSourcesTask.loading
                onClicked: pane.refreshSourceList()
            }
        }
    }

    // Where each page's search looks (the same switch as under its search
    // field), and how several sources' results show.
    SettingsGroup {
        title: qsTr("Search")
        Repeater {
            model: [{ key: "comicSearch", title: qsTr("Comics"), icon: "book-open", catalog: "catalogComic", fallback: "comick" },
                    { key: "novelSearch", title: qsTr("Novels"), icon: "book-text", catalog: "catalogNovel", fallback: "anilist" },
                    { key: "animeSearch", title: qsTranslate("ShowsPage", "Shows"), icon: "tv", catalog: "", fallback: "anilist" }]
            SettingRow {
                id: searchRow
                required property var modelData
                readonly property string catalogue: modelData.catalog ? (App.settings[modelData.catalog] || modelData.fallback) : "anilist"
                iconName: modelData.icon
                title: modelData.title
                wide: Theme.compact
                Segmented {
                    options: (searchRow.catalogue !== "none"
                              ? [{ value: "catalogue", label: ({ comick: "Comick", anilist: "AniList", novelupdates: "Novel Updates", mal: "MyAnimeList" })[searchRow.catalogue] || "Comick" }] : [])
                        .concat([{ value: "global", label: qsTr("Global") }, { value: "picked", label: qsTr("Selected") }])
                    value: App.settings[searchRow.modelData.key] === "global" || App.settings[searchRow.modelData.key] === "picked"
                           ? App.settings[searchRow.modelData.key] : (searchRow.catalogue !== "none" ? "catalogue" : "global")
                    onPicked: (v) => App.setSetting(searchRow.modelData.key, v)
                }
            }
        }
        SettingRow {
            iconName: "rows-3"
            title: qsTr("Results from several sources")
            Segmented {
                options: [{ value: "sources", icon: "rows-3", tip: qsTr("A row per source") },
                          { value: "mixed", icon: "layout-grid", tip: qsTr("All in one grid") }]
                value: App.settings.searchResults === "mixed" ? "mixed" : "sources"
                onPicked: (v) => App.setSetting("searchResults", v)
            }
        }
        SettingRow {
            iconName: "languages"
            title: qsTr("English only")
            Toggle { checked: App.settings.englishOnlySources === true; onToggled: App.setSetting("englishOnlySources", checked) }
        }
        SettingRow {
            iconName: "languages"
            visible: !App.settings.englishOnlySources
            title: qsTr("Languages for “All sources”")
            Select {
                model: {
                    App.dependOn(Extensions.revision)
                    return [{ value: "", label: qsTr("All languages") }].concat(Comics.languages())
                }
                value: App.settings.sourceLanguages || ""
                onPicked: (v) => App.setSetting("sourceLanguages", v)
            }
        }
        SettingRow {
            // A profile kept from adult titles has no such choice.
            visible: !Profiles.restricted
            iconName: "eye"
            title: qsTr("Show adult sources")
            Toggle { checked: App.settings.showNsfwSources === true; onToggled: App.setSetting("showNsfwSources", checked) }
        }
    }

    // The source asked first, alone, for each kind.
    readonly property var choices: {
        App.dependOn(Extensions.revision)
        const on = (list) => list.filter(s => s.enabled && s.key !== "local").map(s => ({ value: s.key, label: s.label + (["", "en", "*", "all"].includes(s.language || "") ? "" : " · " + s.language.toUpperCase()) }))
        return { comic: on(Comics.sources()), novel: on(Novels.sources()), anime: on(Anime.sources()) }
    }
    component Usual: Select {
        required property string kind
        readonly property var usual: App.settings.defaultSources || ({})
        model: [{ value: "", label: qsTranslate("AnimeSettings", "Ask") }].concat(pane.choices[kind === "comic" || kind === "novel" ? kind : "anime"])
        value: usual[kind] || ""
        onPicked: (v) => App.setSetting("defaultSources", Object.assign({}, usual, { [kind]: v }))
    }
    SettingsGroup {
        title: qsTr("Default source")
        visible: pane.choices.comic.length > 1 || pane.choices.novel.length > 1 || pane.choices.anime.length > 1
        SettingRow {
            visible: pane.choices.comic.length > 1
            iconName: "book-open"
            title: qsTr("Comics")
            Usual { kind: "comic"; title: qsTr("Comics") }
        }
        SettingRow {
            visible: pane.choices.novel.length > 1
            iconName: "book-text"
            title: qsTr("Novels")
            Usual { kind: "novel"; title: qsTr("Novels") }
        }
        SettingRow {
            visible: pane.choices.anime.length > 1
            iconName: "tv"
            title: qsTranslate("ShowsPage", "Anime")
            Usual { kind: "anime"; title: qsTranslate("ShowsPage", "Anime") }
        }
        SettingRow {
            visible: pane.choices.anime.length > 1
            iconName: "tv"
            title: qsTranslate("ShowsPage", "Shows")
            Usual { kind: "series"; title: qsTranslate("ShowsPage", "Shows") }
        }
        SettingRow {
            visible: pane.choices.anime.length > 1
            iconName: "circle-play"
            title: qsTranslate("ShowsPage", "Movies")
            Usual { kind: "movie"; title: qsTranslate("ShowsPage", "Movies") }
        }
    }

    // The reader's own Komga, Kavita, Suwayomi, OPDS and Jellyfin servers.
    ServerDialog { id: serverDialog; onClosed: pane.serversChanged() }
    signal serversChanged()
    SettingsGroup {
        title: qsTr("Your servers")
        Repeater {
            // A handful, as many as the reader runs.
            model: { App.dependOn(pane.serversChanged); return Comics.servers().filter(s => s.kind !== "addon") }
            SettingRow {
                required property var modelData
                iconName: "server"
                title: modelData.label
                description: (modelData.kind === "opds" ? "OPDS" : modelData.kind.charAt(0).toUpperCase() + modelData.kind.slice(1)) + " · " + modelData.url
                Row {
                    spacing: 4
                    IconButton { iconName: "pencil"; tip: qsTr("Change"); onClicked: serverDialog.start(modelData) }
                    IconButton { iconName: "external-link"; tip: qsTr("Open in the browser"); onClicked: App.openUrl(modelData.url) }
                    IconButton {
                        iconName: "trash"
                        tip: qsTr("Remove")
                        onClicked: {
                            Comics.removeServer(modelData.id)
                            pane.serversChanged()
                        }
                    }
                }
            }
        }
        SettingRow {
            iconName: "plus"
            title: qsTr("Add your server")
            ScButton { text: qsTr("Add"); onClicked: serverDialog.start(null) }
        }
        SettingRow {
            readonly property var addons: { App.dependOn(Extensions.revision); App.dependOn(pane.visible); return Comics.addons() }
            iconName: "puzzle"
            title: qsTranslate("AddonsPage", "Add-ons")
            description: addons.map(a => a.name).join(", ")
            clickable: true
            onClicked: Router.openAddons("")
        }
    }

    // Extensions from the repositories the user added.
    readonly property var extensionRepos: { App.dependOn(Extensions.revision); return Extensions.repositories() }
    readonly property int extensionCount: { App.dependOn(Extensions.revision); return Extensions.installedCount() }
    SettingsGroup {
        title: qsTr("Extensions")
        SettingRow {
            iconName: "puzzle"
            title: qsTr("Extensions")
            description: pane.extensionCount + qsTr(" installed from ") + pane.extensionRepos.length
                + (pane.extensionRepos.length === 1 ? qsTr(" repository") : qsTr(" repositories"))
                + (Extensions.updateCount > 0 ? " · " + Extensions.updateCount + qsTr(" updates") : "")
            clickable: true
            onClicked: Router.openExtensions()
        }
        SettingRow {
            iconName: "plus"
            title: qsTr("Add a repository")
            ScButton { text: qsTr("Add"); onClicked: Router.addRepository("") }
        }
        SettingRow {
            readonly property int failing: { App.dependOn(Extensions.healthRevision); return Extensions.sourceHealth().filter(s => s.state === "failing").length }
            iconName: "gauge"
            title: qsTr("Diagnostics")
            description: failing === 0 ? "" : failing === 1 ? qsTranslate("SourceHealth", "1 source fails") : qsTranslate("SourceHealth", "%1 sources fail").arg(failing)
            ScButton { text: qsTr("Open"); variant: "ghost"; onClicked: Router.openExtensionsDiagnostics() }
        }
        // For bug reports: what extensions reported (computers).
        SettingRow {
            visible: !App.mobile && pane.hostLog !== ""
            iconName: "file-text"
            title: qsTr("Extension log")
            ScButton { text: qsTr("Open"); variant: "ghost"; onClicked: App.openUrl(pane.hostLog) }
        }
        SettingRow {
            iconName: "refresh-cw"
            title: qsTr("Update extensions automatically")
            Toggle { checked: App.settings.autoUpdateExtensions !== false; onToggled: App.setSetting("autoUpdateExtensions", checked) }
        }
    }

    SettingsGroup {
        title: qsTr("Hidden sources")
        visible: Object.keys(App.settings.hiddenSources || {}).length > 0
        Repeater {
            model: Object.keys(App.settings.hiddenSources || {})
            SettingRow {
                required property string modelData
                title: App.settings.hiddenSources[modelData] || modelData
                ScButton {
                    text: qsTr("Unhide")
                    onClicked: {
                        const hidden = Object.assign({}, App.settings.hiddenSources)
                        delete hidden[modelData]
                        App.setSetting("hiddenSources", hidden)
                    }
                }
            }
        }
    }

    // Android: "content://…/tree/primary%3AMihon" is "Mihon".
    function folderName(path) {
        return (/^content:/.test(path) ? decodeURIComponent(path.replace(/^.*\/(tree|document)\//, "")).replace(/^[^:]*:/, "")
                                       : path).replace(/^.*[\/\\]/, "") || path
    }
    // Comics and books on this device: the folders listed and searched.
    readonly property var folders: Array.from(App.settings.localFolders || [])
    readonly property string hostLog: { App.dependOn(Extensions.revision); return Extensions.hostLog() }
    SettingsGroup {
        title: qsTr("On this device")
        Repeater {
            model: pane.folders
            SettingRow {
                required property string modelData
                iconName: "folder-open"
                title: pane.folderName(modelData)
                // Mihon's folder: its chapters count as downloads (Downloads.relinkMihon).
                description: (Downloads.mihon.roots || {})[modelData] ? qsTr("Linked folder") + " · " + modelData : modelData
                IconButton {
                    iconName: "x"
                    tip: qsTr("Stop listing this folder")
                    onClicked: App.setSetting("localFolders", pane.folders.filter(f => f !== modelData))
                }
            }
        }
        SettingRow {
            iconName: "plus"
            title: pane.folders.length ? qsTr("Add another folder") : qsTr("Add a folder")
            Row {
                spacing: 8
                ScButton { text: qsTr("Add folder"); iconName: "folder-open"; onClicked: localFolderDialog.open() }
                ScButton { text: qsTr("Open a file"); variant: "ghost"; onClicked: localFileDialog.open() }
            }
        }
    }
    // Shows and films from video files, a source of their own on the Shows page.
    readonly property var videoFolders: Array.from(App.settings.videoFolders || [])
    SettingsGroup {
        visible: Anime.nativePlayerAvailable
        title: qsTr("Your videos")
        Repeater {
            model: pane.videoFolders
            SettingRow {
                required property string modelData
                iconName: "folder-open"
                title: pane.folderName(modelData)
                description: modelData
                IconButton {
                    iconName: "x"
                    tip: qsTr("Stop listing this folder")
                    onClicked: App.setSetting("videoFolders", pane.videoFolders.filter(f => f !== modelData))
                }
            }
        }
        SettingRow {
            iconName: "plus"
            title: pane.videoFolders.length ? qsTr("Add another folder") : qsTr("Add a folder")
            Row {
                spacing: 8
                ScButton { text: qsTr("Add folder"); iconName: "folder-open"; onClicked: videoFolderDialog.open() }
                ScButton { text: qsTr("Open a file"); variant: "ghost"; onClicked: videoFileDialog.open() }
            }
        }
        SettingRow {
            visible: pane.videoFolders.length > 0
            iconName: "search"
            title: qsTr("Find covers and episode names")
            Toggle {
                checked: App.settings.matchVideos !== false
                onToggled: App.setSetting("matchVideos", checked)
            }
        }
        SettingRow {
            visible: pane.videoFolders.length > 0
            iconName: "list-checks"
            title: qsTr("What was found")
            description: OwnVideos.open > 0 ? qsTr("%1 to check").arg(OwnVideos.open) : ""
            clickable: true
            onClicked: Router.openVideoMatches()
        }
    }
    FolderDialog {
        id: videoFolderDialog
        onAccepted: {
            const path = App.localPath(selectedFolder)
            if (pane.videoFolders.indexOf(path) < 0) App.setSetting("videoFolders", pane.videoFolders.concat([path]))
        }
    }
    FileDialog {
        id: videoFileDialog
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Videos (*.mkv *.mp4 *.m4v *.webm *.avi *.mov *.ts *.m2ts *.mpg *.mpeg *.wmv *.flv *.ogv *.3gp)"), qsTr("All files (*)")]
        onAccepted: Router.playFile(App.localPath(selectedFile), App.fileName(selectedFile))
    }
    FolderDialog {
        id: localFolderDialog
        onAccepted: {
            const path = App.localPath(selectedFolder)
            if (pane.folders.indexOf(path) < 0) App.setSetting("localFolders", pane.folders.concat([path]))
        }
    }
    FileDialog {
        id: localFileDialog
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Comics and books (*.cbz *.zip *.cbr *.rar *.cb7 *.7z *.pdf *.epub *.fb2 *.mobi *.azw3)"), qsTr("All files (*)")]
        onAccepted: Router.openFile(selectedFile)
    }

    // The Java runtime extensions run in on a computer (phones run them
    // themselves).
    SettingsGroup {
        visible: !App.mobile && Extensions.runtimeAvailable && !Extensions.runtimeBundled
        title: qsTr("Extensions")
        SettingRow {
            iconName: "download"
            title: qsTr("Extensions runtime")
            description: Extensions.busyWith === "runtime" ? Extensions.status
                : Extensions.runtimeInstalled ? qsTr("Installed")
                : qsTr("About 100 MB")
            Row {
                spacing: 8
                ScButton {
                    visible: !Extensions.runtimeInstalled
                    variant: "primary"
                    text: qsTr("Install")
                    iconName: "download"
                    loading: Extensions.busyWith === "runtime"
                    enabled: !Extensions.busy
                    onClicked: {
                        const task = Extensions.installRuntime()
                        task.finished.connect(() => Router.toast(qsTr("Extensions runtime installed"), "success"))
                        task.failed.connect((error) => Router.toast(error, "error"))
                    }
                }
                ScButton {
                    visible: Extensions.runtimeInstalled
                    text: qsTr("Remove")
                    variant: "ghost"
                    enabled: !Extensions.busy
                    onClicked: Extensions.removeRuntime()
                }
            }
        }
    }

    // Series left on sources that are not here.
    Repeater {
        model: pane.goneGroups
        SettingsGroup {
            id: gone
            required property var modelData
            visible: modelData.rows.length > 0
            title: modelData.title
            note: modelData.note
            Repeater {
                model: gone.modelData.rows
                SettingRow {
                    id: goneRow
                    required property var modelData
                    iconName: "triangle-alert"
                    iconTint: Theme.warning
                    title: modelData.label
                    description: (modelData.media === "novel" ? qsTr("Novels") : qsTr("Comics")) + " · "
                        + (modelData.count === 1 ? qsTr("1 series") : qsTr("%1 series").arg(modelData.count))
                    Row {
                        spacing: 8
                        InstallSource {
                            compact: true
                            variant: "primary"
                            sourceKey: goneRow.modelData.key
                        }
                        ScButton {
                            visible: goneRow.modelData.extension && !goneRow.modelData.offered && App.platform !== "ios"
                            compact: true
                            iconName: "puzzle"
                            text: qsTr("Extensions")
                            onClicked: Router.openExtensions()
                        }
                        ScButton {
                            compact: true
                            iconName: "arrow-right-left"
                            text: qsTr("Move them")
                            onClicked: pane.moveFrom(goneRow.modelData.media, goneRow.modelData.key, goneRow.modelData.label)
                        }
                    }
                }
            }
        }
    }
}
