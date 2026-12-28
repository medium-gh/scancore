import QtQuick
import Scancore

// Settings → Library on the TV: update checks and the library's lists.
TvPage {
    id: page
    readonly property var lists: Router.libraryCategories("", true)
    readonly property var names: lists.map(l => ({ value: l.value, label: l.label }))
    function several(label, icon, key, none, media) {
        return { kind: "several", label: label, icon: icon, options: media ? Router.libraryCategories(media, true).map(l => ({ value: l.value, label: l.label })) : page.names,
                 picked: Array.from(App.settings[key] || []), none: none, set: (v) => App.setSetting(key, v) }
    }
    groups: [
        { label: qsTr("Updates"), rows: [
            page.choice(qsTr("Check for new chapters and episodes"), "refresh-cw", "libraryCheckHours", [{ value: 0, label: qsTr("Never") }, { value: 1, label: qsTr("Every hour") },
                { value: 2, label: qsTr("Every 2 hours") }, { value: 6, label: qsTr("Every 6 hours") }, { value: 24, label: qsTr("Once a day") }], App.settings.libraryCheckHours)] },
        { label: qsTr("Lists"), rows: [
            { kind: "page", label: qsTr("Lists"), icon: "list", value: String(page.lists.length), run: () => page.pane.openPage(listsPage) },
            page.choice(qsTr("Add new series to"), "bookmark-plus", "newSeriesList", page.names, App.settings.newSeriesList || "reading")] },
        { label: qsTr("Which series are checked"), rows: [
            page.several(qsTr("Lists checked"), "list-checks", "updateLists", qsTr("None")),
            page.toggle(qsTr("Skip finished series"), "check", "updateSkipFinished", true),
            page.toggle(qsTr("Skip series with chapters left to read"), "book-open", "updateSkipUnread", false),
            page.toggle(qsTr("Skip series you have not started"), "clock", "updateSkipNotStarted", false),
            page.toggle(qsTr("Skip series not due a chapter yet"), "calendar", "updateSkipNotDue", true)] },
        { label: qsTr("Downloads"), rows: [
            page.several(qsTr("Download new chapters"), "download", "autoDownloadLists", qsTr("Off")),
            page.several(qsTr("Download new episodes"), "download", "autoDownloadEpisodeLists", qsTr("Off"), "anime"),
            page.choice(qsTr("Audio of new episodes"), "languages", "autoDownloadAudio", VideoPrefs.downloadVoices, App.settings.autoDownloadAudio || ""),
            page.choice(qsTr("Quality of downloaded episodes"), "tv", "downloadHeight", VideoPrefs.downloadHeights, Number(App.settings.downloadHeight) || 0),
            page.choice(qsTr("Delete chapters and episodes once finished"), "trash", "", VideoPrefs.finishedStay, VideoPrefs.finishedKept, { set: (v) => VideoPrefs.keepFinished(v) }),
            page.choice(qsTr("Downloads at once"), "layers", "downloadsAtOnce", [1, 2, 3, 4, 5].map(n => ({ value: n, label: String(n) })), Number(App.settings.downloadsAtOnce) || 3),
            page.choice(qsTr("Download speed"), "gauge", "downloadSpeed", VideoPrefs.downloadSpeeds, Number(App.settings.downloadSpeed) || 0)] }
    ]

    // The lists in their order: Select opens one, Move picks it up.
    Component {
        id: listsPage
        TvPage {
            id: inner
            title: qsTr("Lists")
            readonly property var lists: Router.libraryCategories("", true)
            readonly property var parts2: ({ comic: qsTr("Comics"), novel: qsTr("Novels"), anime: qsTranslate("ShowsPage", "Shows"), music: qsTr("Music") })
            // The one being renamed, typed into where it is.
            property string renaming: ""
            function act(list, what) {
                switch (what) {
                case "rename": renaming = list.value; Qt.callLater(() => inner.pane.rows.run()); break
                case "move": pane.rows.pickUp(); break
                case "hide": Library.setCategoryHidden(list.value, !list.hidden); break
                case "reset": Library.renameCategory(list.value, ""); break
                case "remove":
                    Qt.callLater(() => inner.confirm(qsTr("Remove the list %1?").arg(list.label),
                        qsTr("Its series stay in your library."),
                        qsTr("Remove"), () => Library.removeCategory(list.value), qsTr("Keep")))
                }
            }
            groups: [
                { rows: inner.lists.map(l => inner.renaming === l.value
                    ? { kind: "text", label: l.label, icon: l.custom ? "list" : "bookmark", value: l.label, maximum: 60, ended: () => inner.renaming = "",
                        set: (t) => { if (t.trim()) Library.renameCategory(l.value, t.trim()) } }
                    : { kind: "order", label: l.label, icon: l.custom ? "list" : "bookmark", dim: l.hidden,
                        sub: l.hidden ? qsTr("Hidden") : inner.parts2[l.media] || "",
                        move: (d) => Library.moveCategory(l.value, d),
                        run: () => inner.pane.ask({ title: l.label, options: [
                            { value: "rename", label: qsTr("Rename"), icon: "pencil" }, { value: "move", label: qsTr("Move"), icon: "arrow-up-down" },
                            { value: "hide", label: l.hidden ? qsTr("Show in the library") : qsTr("Hide from the library"), icon: l.hidden ? "eye" : "eye-off" }]
                            .concat(l.custom ? [{ value: "remove", label: qsTr("Remove"), icon: "trash", danger: true }]
                                : l.renamed ? [{ value: "reset", label: qsTr("Use the name %1").arg(l.defaultLabel), icon: "rotate-ccw" }] : []),
                            onPick: (v) => inner.act(l, v) }) }) },
                { rows: [{ kind: "text", label: qsTr("New list"), icon: "plus", value: "", placeholder: qsTr("Name, like Isekai or Weekly"), maximum: 60,
                           set: (t) => { if (t.trim()) Library.addCategory(t.trim()) } }] }
            ]
        }
    }
}
