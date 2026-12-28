import QtQuick
import Scancore

// How the sources asked for something lately have done: those that fail
// first, each with its last requests as bars, when it last worked and where
// it fails, and a test of one or of all of them.
SettingsGroup {
    id: group
    readonly property var health: {
        App.dependOn(Extensions.healthRevision)
        App.dependOn(Extensions.revision)
        const out = {}
        for (const s of Extensions.sourceHealth()) out[s.key] = s
        return out
    }
    readonly property int failing: Object.values(health).filter(s => s.state === "failing").length
    // The order stays while a test runs, though its results change it.
    property var order: []
    onHealthChanged: if (!tester.testing) order = Object.keys(health)
    readonly property int count: order.length
    property int most: 5
    visible: count > 0
    title: qsTr("Sources")

    SourceTester {
        id: tester
        onTestingChanged: if (!testing) group.order = Object.keys(group.health)
    }

    SettingRow {
        iconName: group.failing > 0 ? "triangle-alert" : "circle-check"
        iconTint: group.failing > 0 ? Theme.warning : Theme.success
        title: group.failing === 0 ? qsTr("Your sources work") : group.failing === 1 ? qsTr("1 source fails") : qsTr("%1 sources fail").arg(group.failing)
        description: tester.total > 1 ? qsTr("Testing %1 of %2").arg(Math.min(tester.done + 1, tester.total)).arg(tester.total) : ""
        ScButton {
            text: tester.total > 1 ? qsTranslate("ExtensionsPage", "Stop") : qsTr("Test all")
            onClicked: tester.total > 1 ? tester.stop() : tester.start(group.order.filter(k => group.health[k].media !== "music"))
        }
    }
    Repeater {
        model: Math.min(group.count, group.most)
        SettingRow {
            id: row
            required property int index
            readonly property string key: group.order[index] || ""
            readonly property var info: group.health[key] || ({ name: "", recent: [], state: "good" })
            readonly property bool busy: (tester.testing === key || tester.repairing === key) && key !== ""
            readonly property bool bad: tester.results[key] ? !tester.results[key].ok : info.state === "failing"
            readonly property string outcome: tester.describe(key)
            iconName: info.state === "good" ? "circle-check" : info.state === "failing" ? "circle-alert" : "triangle-alert"
            iconTint: info.state === "good" ? Theme.textMuted : info.state === "failing" ? Theme.danger : Theme.warning
            title: info.name + (info.language ? " · " + info.language : "")
            description: busy ? outcome : [outcome || (info.state === "failing" ? Router.testStep(info.step) + ": " + info.error : ""), Router.workedText(info)].filter(Boolean).join("\n")
            Row {
                spacing: 12
                HealthBars {
                    anchors.verticalCenter: parent.verticalCenter
                    recent: row.info.recent
                    count: Theme.compact ? 10 : 20
                }
                Item {
                    visible: row.info.media !== "music"
                    width: 40
                    height: 40
                    Spinner { anchors.centerIn: parent; visible: row.busy }
                    // One that fails is set right first, then tested.
                    IconButton {
                        anchors.centerIn: parent
                        visible: !row.busy
                        iconName: row.bad ? "wrench" : "gauge"
                        tip: row.bad ? qsTr("Repair and test") : qsTranslate("ExtensionsDiagnostics", "Test")
                        onClicked: row.bad ? tester.repair(row.key) : tester.start([row.key])
                    }
                }
            }
        }
    }
    SettingRow {
        visible: group.count > group.most
        title: qsTr("Show all %1").arg(group.count)
        clickable: true
        onClicked: group.most = group.count
    }
}
