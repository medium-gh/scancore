import QtQuick
import Scancore

// Settings → Sources → Add-ons: the ones added by their address, each in a
// card of its own (AddonCard). A new one is asked what it offers before it is
// added, so one SCANCORE cannot use is turned down with the reason.
Item {
    id: page
    // An address to begin with (an add-on's link opened with SCANCORE).
    property string link: ""
    property int revision: 0
    property var addons: Comics.addons()
    onRevisionChanged: addons = Comics.addons()
    readonly property var health: {
        App.dependOn(Extensions.healthRevision)
        App.dependOn(revision)
        const out = {}
        for (const s of Extensions.sourceHealth()) out[s.key] = s
        return out
    }
    property string open: ""
    // By id: why it did not answer just now.
    property var troubles: ({})

    // The new one.
    property var task: null
    property string said: ""
    property bool wrong: false
    property var unready: null
    function add() {
        const address = field.text.trim()
        if (!address || (task && task.loading)) return
        said = ""
        unready = null
        const asked = Comics.askAddon(address)
        task = asked
        asked.finished.connect((a) => {
            if (page.task !== asked) return
            page.wrong = true
            if (page.addons.some(x => x.address === a.address)) page.said = qsTr("You have this one already.")
            else if (a.needsSetup) {
                page.unready = a
                page.said = qsTr("Set %1 up on its own page first, then paste the address it gives you.").arg(a.name)
            } else if (!a.usable) page.said = qsTr("%1 has nothing SCANCORE can use.").arg(a.name)
            else {
                page.wrong = false
                field.clear()
                page.open = Comics.saveServer({ kind: "addon", label: a.name, url: a.address })
                page.revision++
                Router.toast(qsTr("%1 added").arg(a.name), "success")
            }
        })
        asked.failed.connect((error) => {
            if (page.task !== asked) return
            page.wrong = true
            page.said = error
        })
    }
    function trouble(id, words) { troubles = Object.assign({}, troubles, { [id]: words }) }
    // What it offers can change: asked again when it is not known, and when
    // its card opens.
    function refresh(id) {
        const asked = Comics.askAddon(id)
        asked.finished.connect(() => { trouble(id, ""); revision++ })
        asked.failed.connect((error) => { if (error !== "Cancelled") trouble(id, error) })
    }
    Component.onCompleted: {
        for (const a of addons) if (!a.known) refresh(a.id)
        if (link) { field.text = link; add() }
    }

    property bool linked: Anime.hasTorBox()
    property var linking: null
    TorBoxPairing {
        id: pairing
        onLinked: page.linked = Anime.hasTorBox()
        onManual: account.open()
    }
    ConfirmDialog {
        id: account
        heading: "TorBox"
        asksText: !page.linked
        secret: true
        textLimit: 256
        placeholder: qsTranslate("TvSourcesPage", "API key")
        message: page.linked ? qsTranslate("TvConnectionsPage", "Disconnect %1?").arg("TorBox")
                             : qsTranslate("Debrid", "Enter your TorBox API key. It stays on this device.")
        confirmText: page.linked ? qsTranslate("TvConnectionsPage", "Disconnect") : qsTranslate("TvSyncPage", "Connect")
        onRejected: value = ""
        onConfirmed: {
            if (page.linked) {
                if (Anime.disconnectTorBox()) page.linked = false
                else Router.toast(qsTranslate("Debrid", "TorBox request failed."), "error")
                return
            }
            page.linking = Anime.connectTorBox(value)
            value = ""
            page.linking.finished.connect(() => { page.linked = Anime.hasTorBox() })
            page.linking.failed.connect(error => Router.toast(error, "error"))
        }
    }

    SourceTester { id: tests }
    ConfirmDialog {
        id: removal
        property var addon: ({})
        heading: qsTr("Remove %1?").arg(addon.name || "")
        message: qsTr("Titles you saved from it stay in your library.")
        confirmText: qsTr("Remove")
        destructive: true
        onConfirmed: { Comics.removeServer(addon.id); page.revision++ }
    }

    SmoothFlickable {
        anchors.fill: parent
        contentHeight: column.height + 60
        Column {
            id: column
            width: parent.width
            spacing: 14
            PageHeader {
                title: qsTr("Add-ons")
                note: page.addons.length > 0 ? String(page.addons.length) : ""
                showBack: true
                keepBeside: true
                ScButton {
                    readonly property var usable: page.addons.filter(a => a.usable)
                    visible: usable.length > 1
                    text: tests.total > 1 ? qsTranslate("ExtensionsPage", "Stop") : qsTranslate("SourceHealth", "Test all")
                    iconName: tests.total > 1 ? "x" : "gauge"
                    onClicked: tests.total > 1 ? tests.stop() : tests.start(usable.map(a => a.source))
                }
            }
            Column {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 14
                Row {
                    width: parent.width
                    spacing: 8
                    InlineField {
                        id: field
                        width: parent.width - addButton.width - 8
                        height: addButton.height
                        placeholderText: qsTr("Paste an add-on's address")
                        inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                        onAccepted: page.add()
                    }
                    ScButton {
                        id: addButton
                        text: qsTr("Add")
                        iconName: "plus"
                        variant: "primary"
                        loading: !!page.task && page.task.loading
                        enabled: field.text.trim().length > 0 && !loading
                        onClicked: page.add()
                    }
                }
                Text {
                    width: parent.width
                    visible: page.said.length > 0
                    text: page.said
                    color: page.wrong ? Theme.danger : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    wrapMode: Text.Wrap
                }
                ScButton {
                    visible: page.unready !== null
                    text: qsTr("Set it up")
                    iconName: "external-link"
                    onClicked: App.openUrl(page.unready.setup)
                }
                ScButton {
                    visible: !Profiles.restricted
                    text: "TorBox · " + account.confirmText
                    iconName: "key"
                    loading: !!page.linking && page.linking.loading
                    enabled: !loading
                    onClicked: page.linked ? account.open() : pairing.open()
                }
                Repeater {
                    model: page.addons.length
                    AddonCard {
                        required property int index
                        width: parent.width
                        addon: page.addons[index] || ({})
                        health: page.health[addon.source] || null
                        tester: tests
                        trouble: page.troubles[addon.id] || ""
                        open: page.open !== "" && page.open === addon.id
                        onToggled: {
                            page.open = open ? "" : addon.id
                            if (page.open) page.refresh(addon.id)
                        }
                        onChanged: { page.revision++; page.refresh(addon.id) }
                        place: index
                        among: page.addons.length
                        onMoved: (by) => { Comics.moveAddon(addon.id, by); page.revision++ }
                        onRemoved: { removal.addon = addon; removal.open() }
                    }
                }
            }
        }
    }
}
