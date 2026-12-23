import QtQuick
import Scancore

// "Watch from" on the TV (WatchFromDialog does the looking): the show
// extensions that have it, or the seasons of the one picked.
TvBox {
    id: box
    required property var core
    kicker: core.media.title || ""
    onAboutToHide: core.leaving()
    onClosed: core.wentAway()
    content: Component {
        TvPage {
            id: page
            readonly property var core: box.core
            readonly property bool looking: core.seasonsOf ? !!core.seasonsTask && core.seasonsTask.loading : !!core.task && core.task.loading
            title: core.seasonsOf ? qsTr("Which season?") : qsTr("Watch from")
            function stepBack() {
                if (!core.seasonsOf) return false
                core.seasonsOf = null
                core.seasonsTask = null
                return true
            }
            text: looking || core.seasonsOf || !core.task ? "" : !core.task.ok ? core.task.error : core.matches.length ? "" : qsTr("None of your show sources has it yet.")
            groups: [
                { shown: page.looking, rows: [{ kind: "info", label: page.core.seasonsOf ? qsTr("Looking for its seasons…") : qsTr("Looking on your show sources…"), icon: "loader-circle", busy: true }] },
                { shown: !!page.core.seasonsOf, rows: page.core.seasons.map(s => ({ kind: "page", label: s.title, sub: s.season >= 0 ? qsTr("Season %1").arg(s.season) : "", icon: "tv",
                    run: () => page.core.choose(Object.assign({}, page.core.seasonsOf, s, { seasons: false, sourceLabel: page.core.seasonsOf.sourceLabel })) })) },
                { shown: !page.core.seasonsOf, rows: page.core.matches.map(m => ({ kind: "page", label: page.core.named(m),
                    sub: m.title + (m.seasons ? " · " + qsTr("in seasons") : ""), icon: "play", value: page.core.current.source === m.source ? qsTr("Last used") : "", run: () => page.core.choose(m) })) },
                { shown: !page.core.seasonsOf, rows: [
                    { kind: "several", label: qsTr("Look in"), icon: "puzzle", shown: page.core.extensionSources.length > 1, none: qsTr("All extensions"), picked: page.core.ticked,
                      options: page.core.extensionSources.map(s => ({ value: s.key, label: s.label })), set: (v) => page.core.lookIn(v) },
                    { kind: "page", label: qsTr("Extensions"), icon: "plus", shown: !page.core.extensionSources.length, run: () => { page.core.close(); Router.openExtensions() } }] }
            ]
        }
    }
}
