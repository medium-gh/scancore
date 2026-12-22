import QtQuick
import Scancore

// Settings → Music on the TV: YouTube Music or one's own sources, in the
// order they are asked, and what plays after the last song.
TvPage {
    id: page
    MusicFeed { id: feed; quiet: true }
    readonly property bool ytm: feed.ytm
    function move(key, d) {
        const keys = feed.ordered.map(s => s.key), i = keys.indexOf(key), to = i + d
        if (i < 0 || to < 0 || to >= keys.length) return
        keys.splice(to, 0, keys.splice(i, 1)[0])
        feed.setOrder(keys)
    }
    function open(s) {
        const on = feed.off.indexOf(s.key) < 0, homeOff = feed.appOff.indexOf(s.key) >= 0
        pane.ask({ title: s.name, options: [
            { value: "on", label: on ? qsTr("Turn off") : qsTr("Turn on"), icon: on ? "eye-off" : "eye" },
            { value: "move", label: qsTr("Move"), icon: "arrow-up-down" },
            s.kind === "extension" ? { value: "home", label: homeOff ? qsTr("Show its own home") : qsTr("Show as a list of songs"), icon: "layout-grid" } : null,
            s.kind === "extension" ? { value: "extension", label: qsTr("Extension settings"), icon: "puzzle" } : null].filter(Boolean),
            onPick: (v) => {
                if (v === "on") feed.setOn(s.key, !on)
                else if (v === "move") page.pane.rows.pickUp()
                else if (v === "home") feed.setAppOn(s.key, homeOff)
                else Router.openExtensions()
            } })
    }
    groups: [
        { rows: [
            page.toggle(qsTr("Music"), "music", "musicSection", true, "", { set: (v) => Router.setMusicShown(v) }),
            page.segmented(qsTr("Music from"), "radio", "musicMode", [{ value: "sources", label: qsTr("Sources") }, { value: "ytm", label: "YouTube Music" }], page.ytm ? "ytm" : "sources"),
            page.toggle(qsTr("Go on with similar songs"), "sparkles", "musicRadio", true)] },
        { label: qsTr("Sources"), shown: !page.ytm, rows: feed.ordered.map(s => ({ kind: "order", label: s.name, icon: s.icon, tint: s.color, dim: feed.off.indexOf(s.key) >= 0,
            sub: feed.off.indexOf(s.key) >= 0 ? qsTr("Off") : s.key === "files" && !feed.folders.length ? qsTr("No folders") : "", move: (d) => page.move(s.key, d), run: () => page.open(s) }))
            .concat([{ kind: "page", label: qsTr("Add a source"), icon: "plus", run: () => Router.openExtensions() }]) }
    ]
}
