import QtQuick
import QtQuick.Dialogs
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Sources")
    subtitle: qsTr("The sites SCANCORE reads from")
    iconName: "globe"

    // Every source's key, for the sources gone from under saved series.
    readonly property var comicKeys: { App.dependOn(Extensions.revision); return Comics.sourceKeys() }
    readonly property var allNovelSources: { App.dependOn(Extensions.novelPackInstalled, Extensions.revision); return Novels.sources() }
    readonly property int extendedCount: allNovelSources.filter(s => s.extended).length

    // Saved series per source, to move them elsewhere.
    readonly property var comicCounts: { App.dependOn(Library.revision); return Library.sourceCounts("comic") }
    readonly property var novelCounts: { App.dependOn(Library.revision); return Library.sourceCounts("novel") }
    // Sources the library still has series on that are gone (switched off
    // for everyone, or their extension removed).
    readonly property var goneSources: {
        const out = []
        const known = new Set(comicKeys.concat(allNovelSources.map(s => s.key)))
        for (const [media, counts] of [["comic", comicCounts], ["novel", novelCounts]])
            for (const key of Object.keys(counts))
                if (!known.has(key) && key !== "local") {
                    // Named by its site when its links say which.
                    const link = String((Library.seriesOn(media, key)[0] || {}).sourceUrl || "")
                    const host = (link.match(/^https?:\/\/(?:www\.)?([^\/]+)/) || [])[1]
                    out.push({ media: media, key: key, label: host || key, count: counts[key] })
                }
        return out
    }

    function moveFrom(media, key, label) {
        migrate.start(Library.seriesOn(media, key).map(r => Object.assign({ sourceLabel: label }, r)))
    }

    MigrateDialog { id: migrate }

    // Where each page's search looks (the same switch as under its search
    // field), and how several sources' results show.
    SettingsGroup {
        title: qsTr("Search")
        Repeater {
            model: [{ key: "comicSearch", title: qsTr("Comics"), icon: "book-open", catalog: "catalogComic", fallback: "comick" },
                    { key: "novelSearch", title: qsTr("Novels"), icon: "book-text", catalog: "catalogNovel", fallback: "anilist" },
                    { key: "animeSearch", title: qsTr("Anime"), icon: "tv", catalog: "", fallback: "anilist" }]
            SettingRow {
                id: searchRow
                required property var modelData
                readonly property string catalogue: modelData.catalog ? (App.settings[modelData.catalog] || modelData.fallback) : "anilist"
                iconName: modelData.icon
                title: modelData.title
                wide: Theme.compact
                Segmented {
                    options: (searchRow.catalogue !== "none"
                              ? [{ value: "catalogue", label: ({ comick: "Comick", anilist: "AniList", mal: "MyAnimeList" })[searchRow.catalogue] || "Comick" }] : [])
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
            title: qsTr("Languages for “All sources”")
            Select {
                model: [{ value: "", label: qsTr("All languages") }].concat(Comics.languages())
                value: App.settings.sourceLanguages || ""
                onPicked: (v) => App.setSetting("sourceLanguages", v)
            }
        }
        SettingRow {
            iconName: "eye"
            title: qsTr("Show adult sources")
            Toggle { checked: App.settings.showNsfwSources === true; onToggled: App.setSetting("showNsfwSources", checked) }
        }
    }

    // The reader's own Komga, Kavita, Suwayomi, OPDS and Jellyfin servers.
    ServerDialog { id: serverDialog; onClosed: pane.serversChanged() }
    signal serversChanged()
    SettingsGroup {
        title: qsTr("Your servers")
        note: qsTr("Komga, Kavita and Suwayomi servers you run, and OPDS catalogues: their comics and books are a source like the others, searched with them and saved to the library. A Jellyfin server's shows and films play under Anime.")
        Repeater {
            // A handful, as many as the reader runs.
            model: { App.dependOn(pane.serversChanged); return Comics.servers() }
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
    }

    // Extensions from the repositories the user added.
    readonly property var extensionRepos: { App.dependOn(Extensions.revision); return Extensions.repositories() }
    readonly property int extensionCount: { App.dependOn(Extensions.revision); return Extensions.installedCount() }
    SettingsGroup {
        title: qsTr("Extensions")
        note: qsTr("Extensions come from repositories you add. SCANCORE has none of its own.")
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
            description: qsTr("Paste a repository link, or open one from a repository's page with SCANCORE.")
            ScButton { text: qsTr("Add"); onClicked: Router.addRepository("") }
        }
        SettingRow {
            iconName: "gauge"
            title: qsTr("Diagnostics")
            description: qsTr("Whether the extensions runtime answers, a quick test of a source, and the sites each extension contacted.")
            ScButton { text: qsTr("Open"); variant: "ghost"; onClicked: Router.openExtensionsDiagnostics() }
        }
        // For bug reports: what extensions reported (computers).
        SettingRow {
            visible: !App.mobile && pane.hostLog !== ""
            iconName: "file-text"
            title: qsTr("Extension log")
            description: qsTr("What the extensions reported since they last started, errors included. Attach it to a bug report.")
            ScButton { text: qsTr("Open"); variant: "ghost"; onClicked: App.openUrl(pane.hostLog) }
        }
        SettingRow {
            iconName: "refresh-cw"
            title: qsTr("Update extensions automatically")
            description: qsTr("Installs updates signed by keys you already trust when SCANCORE checks its repositories.")
            Toggle { checked: App.settings.autoUpdateExtensions !== false; onToggled: App.setSetting("autoUpdateExtensions", checked) }
        }
    }

    // Comics and books on this device: the folders listed and searched.
    readonly property var folders: Array.from(App.settings.localFolders || [])
    readonly property string hostLog: { App.dependOn(Extensions.revision); return Extensions.hostLog() }
    SettingsGroup {
        title: qsTr("On this device")
        note: qsTr("Each folder or file in these folders is a series: folders of images, CBZ, CBR, 7z and PDF files for comics, and EPUB, FB2 and MOBI books for novels. ")
            + qsTr("Comics and Novels list them under On this device. CBR and 7z files need 7-Zip, unrar or bsdtar installed.")
            + " " + qsTr("Mihon's storage folder works too: the chapters it downloaded open from your library.")
        Repeater {
            model: pane.folders
            SettingRow {
                required property string modelData
                iconName: "folder-open"
                // Android: "content://…/tree/primary%3AMihon" is "Mihon".
                title: (/^content:/.test(modelData) ? decodeURIComponent(modelData.replace(/^.*\/(tree|document)\//, "")).replace(/^[^:]*:/, "")
                                                    : modelData).replace(/^.*[\/\\]/, "") || modelData
                // Mihon's folder: its chapters count as downloads (Downloads.relinkMihon).
                description: (Downloads.mihon.roots || {})[modelData] ? qsTr("Mihon's downloads · ") + modelData : modelData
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
            description: qsTr("Nothing is copied: SCANCORE reads the files where they are.")
            Row {
                spacing: 8
                ScButton { text: qsTr("Add folder"); iconName: "folder-open"; onClicked: localFolderDialog.open() }
                ScButton { text: qsTr("Open a file"); variant: "ghost"; onClicked: localFileDialog.open() }
            }
        }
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
                : Extensions.runtimeInstalled ? qsTr("Installed. Extensions from the repositories you add run in it.")
                : qsTr("About 100 MB. Needed to run extensions on this computer; SCANCORE downloads it into the app data folder.")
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

    SettingsGroup {
        visible: !App.mobile && Extensions.novelPackAvailable
        title: qsTr("Extended novel sources")
        SettingRow {
            iconName: "book-text"
            title: !Extensions.novelPackAvailable ? qsTr("Not available in this build")
                : Extensions.novelPackInstalled ? pane.extendedCount + qsTr(" more novel sites installed")
                : qsTr("About 260 more novel sites")
            description: !Extensions.novelPackAvailable ? qsTr("The downloadable Python novel-source pack is turned off in this build.")
                : Extensions.busyWith === "novels" ? Extensions.status
                : Extensions.novelPackInstalled ? qsTr("Pick them from “More sources” on the Novels page; pasted book links from any of them open directly.")
                : qsTr("Downloads a private copy of Python and a crawler (about 400 MB) into the app data folder.")
                  + (Extensions.status ? qsTr(" Last attempt: ") + Extensions.status : "")
            Row {
                spacing: 8
                ScButton {
                    visible: Extensions.novelPackAvailable && !Extensions.novelPackInstalled
                    variant: "primary"
                    text: qsTr("Install")
                    iconName: "download"
                    loading: Extensions.busyWith === "novels"
                    enabled: !Extensions.busy
                    onClicked: {
                        const task = Extensions.installNovelPack()
                        task.finished.connect(() => Router.toast(qsTr("Extended novel sources installed"), "success"))
                        task.failed.connect((error) => Router.toast(error, "error"))
                    }
                }
                ScButton {
                    visible: Extensions.novelPackAvailable && Extensions.novelPackInstalled
                    text: qsTr("Remove")
                    variant: "ghost"
                    onClicked: Extensions.removeNovelPack()
                }
            }
        }
    }

    // Series left on sources that are gone.
    SettingsGroup {
        visible: pane.goneSources.length > 0
        title: qsTr("No longer available")
        note: qsTr("Your progress on these series is kept. Move them to a source you have to read new chapters.")
        Repeater {
            model: pane.goneSources
            SettingRow {
                required property var modelData
                iconName: "triangle-alert"
                iconTint: Theme.warning
                title: modelData.label
                description: (modelData.media === "novel" ? qsTr("Novels") : qsTr("Comics")) + " · "
                    + (modelData.count === 1 ? qsTr("1 series") : qsTr("%1 series").arg(modelData.count))
                ScButton {
                    compact: true
                    iconName: "arrow-right-left"
                    text: qsTr("Move them")
                    onClicked: pane.moveFrom(modelData.media, modelData.key, modelData.label)
                }
            }
        }
    }
}
