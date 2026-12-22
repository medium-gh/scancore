import QtQuick
import Scancore

// "Add a repository" on the TV: reads the link, says what it is, and adds
// it only when the user agrees. With no link it asks for one.
TvPage {
    id: page
    title: qsTr("Add a repository")
    property string link
    property var task: null
    property var addTask: null
    readonly property var found: task && task.ok ? task.result : null
    readonly property bool adding: !!addTask && addTask.loading
    readonly property int offered: found && !found.added ? found.autoInstall.length : 0
    onLinkChanged: read()
    function read() {
        const p = link ? Extensions.repositoryLink(link) : null
        task = !link ? null : Extensions.previewRepository(p && p.url || link, p && p.kind || "")
    }
    readonly property var names: ({ comic: qsTr("Comics"), novel: qsTr("Novels"), anime: qsTranslate("ShowsPage", "Shows"), music: qsTr("Music") })
    function add(install) {
        const t = Extensions.addRepository(found.url, install)
        addTask = t
        const pane = page.pane
        t.finished.connect((r) => {
            // On to the extensions, where the new ones come in.
            pane.closePage(1)
            pane.current.openInner("extensions")
            Router.toast(r.queued > 0 ? qsTr("%1 added; installing %2 in the background").arg(r.name).arg(r.queued) : qsTr("%1 added").arg(r.name), "success")
        })
        t.failed.connect((e) => Router.toast(e, "error"))
    }
    text: found ? qsTr("Extensions are other people's code. Add repositories you trust.") : ""
    groups: [
        { shown: !page.found, rows: [
            { kind: "text", label: qsTr("Address"), icon: "link", value: page.link, maximum: 4000, hints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase, busy: !!page.task && page.task.loading,
              error: page.task && !page.task.loading && !page.task.ok ? page.task.error : "", sub: page.task && page.task.loading ? qsTr("Reading the repository…") : "",
              set: (t) => {
                  const setup = Extensions.readSetupLink(t)
                  if (setup.repos || setup.packages) Router.openExtensionSetup(setup, "link")
                  else page.link = t.trim()
              } },
            { kind: "action", label: qsTr("Try again"), icon: "refresh-cw", shown: !!page.task && !page.task.loading && !page.task.ok, run: () => page.read() }] },
        { shown: !!page.found, rows: !page.found ? [] : [
            { kind: "info", label: page.found.name, icon: "package", sub: page.found.domain, value: page.names[page.found.media] || "" },
            { kind: "info", label: qsTr("Extensions"), icon: "puzzle", value: String(page.found.count), sub: page.found.languages.length > 1 ? qsTr("%1 languages").arg(page.found.languages.length) : "" }] },
        { shown: !!page.found, rows: [
            { kind: "action", label: qsTr("Add and install %1").arg(page.offered), icon: "download", tint: "#4ade80", shown: page.offered > 0, busy: page.adding, off: page.adding,
              sub: page.found ? qsTr("In %1").arg(page.found.languageName) : "", run: () => page.add(true) },
            { kind: "action", label: page.found && page.found.added ? qsTr("Read it again") : page.offered > 0 ? qsTr("Add only") : qsTr("Add"), icon: "plus", busy: page.adding && !page.offered, off: page.adding,
              sub: page.found && page.found.added ? qsTr("Already added") : "", run: () => page.add(false) }] }
    ]
}
