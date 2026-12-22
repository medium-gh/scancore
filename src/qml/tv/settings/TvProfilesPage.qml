import QtQuick
import Scancore

// Settings → Profiles on the TV: who watches here.
TvPage {
    id: page
    readonly property var levels: [qsTr("All titles"), qsTr("No 18+"), qsTr("Kids")]
    groups: [
        { label: qsTr("Who watches here"), rows: Profiles.list.map(p => ({
            kind: "person", label: p.name || qsTr("Main"), person: p, locked: p.locked === true,
            chip: p.maturity === 2 ? page.levels[2] : "",
            sub: [p.active ? qsTr("In use") : "", p.maturity === 2 ? "" : page.levels[p.maturity || 0]].filter(s => s).join(" · "),
            run: () => page.pane.tv?.editProfile(p) }))
            .concat([{ kind: "action", label: qsTr("Add a profile"), icon: "plus",
                       shown: Profiles.list.length < 6 && (!Profiles.restricted || Profiles.canManage),
                       run: () => page.pane.tv?.editProfile(null) }]) },
        { label: qsTr("At start"), rows: [
            { kind: "toggle", label: qsTr("Ask who’s watching"), icon: "users", on: Profiles.askOnStart, set: (v) => Profiles.askOnStart = v }] }
    ]
}
