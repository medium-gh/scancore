import QtQuick
import Scancore

// "Read from" on the TV (ReadFromDialog does the looking): the sources that
// have the title, one's own extensions to look in, other languages.
TvBox {
    id: box
    required property var core
    kicker: core.item.title || ""
    content: Component {
        TvPage {
            id: page
            readonly property var core: box.core
            readonly property bool picking: core.mode === "pick"
            readonly property bool looking: !picking && !!core.task && core.task.loading
            property string query: ""
            title: qsTr("Read from")
            function stepBack() {
                if (core.mode === "extension" || picking && core.sourcesTask) { core.back(); return true }
                return false
            }
            readonly property string said: picking ? (core.extensionList.length ? "" : qsTr("No extension for this is installed and on."))
                : looking || !core.task ? "" : !core.task.ok ? core.task.error
                : core.matches.length ? "" : core.mode === "extension" ? qsTr("%1 does not have it.").arg(core.picked.name || "")
                : core.language ? qsTr("No source in that language has it either.") : qsTr("None of your sources has it yet.")
            text: said
            groups: [
                { shown: page.looking, rows: [{ kind: "info", label: page.core.mode === "extension" ? qsTr("Looking on %1…").arg(page.core.picked.name || "") : qsTr("Looking on your sources…"), icon: "loader-circle", busy: true }] },
                { shown: !page.picking, rows: page.core.matches.map(m => ({ kind: "page", label: page.core.named(m), sub: m.title || "", icon: "book-open", run: () => page.core.show(m) })) },
                { shown: page.picking, label: qsTr("My extensions"), rows: page.core.extensionList.slice(0, 80).map(x => ({ kind: "page", label: x.name, sub: x.languageName, letter: (x.name || "?").slice(0, 1), picture: x.icon || "", run: () => page.core.lookOn(x) })) },
                { shown: page.core.mode === "sources", rows: [
                    { kind: "page", label: qsTr("Details"), icon: "info", shown: !page.core.fromPage, run: () => page.core.details("") },
                    { kind: "page", label: qsTr("My extensions"), icon: "puzzle", shown: page.core.hasExtensions, run: () => page.core.pickExtension() },
                    { kind: "page", label: qsTranslate("FeedPage", "Open Extensions"), icon: "puzzle", shown: !page.core.hasExtensions, run: () => { page.core.close(); Router.openExtensions() } },
                    { kind: "choice", label: qsTr("Look in another language"), icon: "languages", shown: !page.looking && page.core.otherLanguages.length > 0, options: page.core.otherLanguages, at: page.core.language, set: (v) => page.core.lookIn(v) }] }
            ]
        }
    }
}
