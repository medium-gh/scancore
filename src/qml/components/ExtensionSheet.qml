import QtQuick
import QtQuick.Controls.Basic
import Scancore

// One extension: what it is, its sources, and all that can be done with it.
SheetDialog {
    id: sheet
    // The Extensions page.
    property Item owner
    property string ext: ""
    property var info: ({})
    readonly property bool here: info.installed === true || info.trusted !== undefined
    readonly property bool busy: owner.installing(ext)
    property var sources: []
    readonly property var single: here && sources.length === 1 ? sources[0] : null
    property bool all: false
    readonly property int first: 10
    readonly property bool plays: info.media === "music"

    function show(item) {
        ext = item.id
        info = item
        all = false
        read()
        open()
    }
    function read() {
        const now = Extensions.extension(ext)
        if (!now.id) return close()
        info = now
        // The languages the reader's sources are in first.
        sources = now.installed ? Array.from(Extensions.installedSources(ext)).sort((a, b) => (b.preferred ? 1 : 0) - (a.preferred ? 1 : 0)) : []
    }
    Connections {
        target: Extensions
        enabled: sheet.visible
        function onExtensionsChanged() { sheet.read() }
    }
    function host(url) { return String(url || "").replace(/^https?:\/\/(www\.)?/, "").replace(/\/.*$/, "") }
    function browse(source) { close(); Router.openSource(source.key) }
    function openSite(source) { close(); Router.openSiteCheck(source.baseUrl + "/") }

    heading: info.name || ""
    panelWidth: 480
    gap: 14

    Row {
        width: parent.width
        spacing: 16
        Cover {
            id: icon
            width: 60
            height: 60
            radius: Math.round(15 * Theme.roundness)
            tint: Theme.surface2
            source: sheet.info.icon || ""
            title: (sheet.info.name || "?").slice(0, 1)
        }
        Column {
            width: parent.width - icon.width - 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            Text {
                width: parent.width
                text: [sheet.info.media ? sheet.owner.kindLook[sheet.info.media][0] : "", sheet.info.languageName === "Multi" ? qsTr("Several languages") : sheet.info.languageName,
                       sheet.info.nsfw ? "18+" : ""].filter(Boolean).join(" · ")
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.Medium
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: [sheet.info.update ? sheet.info.version + " → " + sheet.info.update : sheet.info.version, sheet.info.repoName].filter(Boolean).join(" · ")
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
    }
    Text {
        width: parent.width
        visible: text.length > 0
        text: sheet.info.problem || (sheet.single ? sheet.single.blocked || sheet.single.error || "" : "")
        textFormat: Text.PlainText
        color: Theme.danger
        font.family: Theme.fontSans
        font.pixelSize: Theme.textSm
        wrapMode: Text.Wrap
    }
    Row {
        width: parent.width
        spacing: 8
        // (Not asked of the buttons: they are hidden while the sheet is.)
        visible: main.wanted || other.wanted
        ScButton {
            id: main
            readonly property bool waits: sheet.here && sheet.info.trusted === false
            readonly property bool newer: sheet.here && !waits && !!sheet.info.update
            readonly property bool wanted: !sheet.here || waits || newer || (!!sheet.single && !sheet.plays)
            visible: wanted
            width: other.wanted ? (parent.width - 8) / 2 : parent.width
            variant: "primary"
            text: !sheet.here ? qsTr("Install") : waits ? qsTr("Trust") : newer ? qsTr("Update") : qsTr("Browse")
            iconName: !sheet.here || newer ? "download" : waits ? "shield-check" : "compass"
            loading: sheet.busy
            enabled: !sheet.busy && (sheet.here ? waits || newer || (!!sheet.single && sheet.single.enabled && !sheet.single.blocked) : !sheet.info.problem)
            onClicked: !sheet.here || newer ? sheet.owner.install(sheet.info) : waits ? sheet.owner.askTrust(sheet.info) : sheet.browse(sheet.single)
        }
        ScButton {
            id: other
            readonly property bool wanted: main.newer && !!sheet.single && !sheet.plays
            visible: wanted
            width: (parent.width - 8) / 2
            text: qsTr("Browse")
            iconName: "compass"
            enabled: wanted && sheet.single.enabled && !sheet.single.blocked
            onClicked: sheet.browse(sheet.single)
        }
    }

    // Offered: what is in it.
    Column {
        width: parent.width
        visible: !sheet.here && (sheet.info.offers || []).length > 0
        spacing: 2
        Repeater {
            model: visible ? (sheet.info.offers || []).slice(0, sheet.all ? 200 : sheet.first) : []
            delegate: Item {
                id: offer
                required property var modelData
                width: parent.width
                height: 36
                Text {
                    id: offerName
                    width: Math.min(implicitWidth, parent.width * 0.55)
                    anchors.verticalCenter: parent.verticalCenter
                    text: sheet.info.offers.length > 1 && sheet.info.offers.every(o => o.name === sheet.info.offers[0].name) ? offer.modelData.languageName : offer.modelData.name
                    textFormat: Text.PlainText
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    elide: Text.ElideRight
                }
                Text {
                    anchors.right: parent.right
                    width: Math.min(implicitWidth, parent.width - offerName.width - 16)
                    anchors.verticalCenter: parent.verticalCenter
                    text: sheet.host(offer.modelData.baseUrl) || offer.modelData.languageName
                    textFormat: Text.PlainText
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    elide: Text.ElideRight
                }
            }
        }
    }

    // Several sources: each can be off, and has its own settings.
    Column {
        width: parent.width
        visible: sheet.here && sheet.sources.length > 1
        Repeater {
            model: visible ? Math.min(sheet.sources.length, sheet.all ? 500 : sheet.first) : 0
            delegate: AbstractButton {
                id: source
                required property int index
                readonly property var of: sheet.sources[index] || ({})
                readonly property string trouble: of.blocked || of.error || ""
                readonly property bool alike: sheet.sources.every(s => s.name === sheet.sources[0].name)
                width: parent.width
                height: trouble ? 62 : 52
                hoverEnabled: !Theme.touch
                Accessible.name: title.text
                onClicked: if (of.enabled && !of.blocked && !sheet.plays) sheet.browse(of)
                background: Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: -10
                    anchors.rightMargin: -10
                    radius: Theme.radiusMd
                    color: Theme.alpha(Theme.text, source.pressed ? 0.08 : source.hovered || source.visualFocus ? 0.05 : 0)
                }
                contentItem: Item {
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - controls.width - 10
                        spacing: 1
                        Row {
                            width: parent.width
                            spacing: 7
                            Text {
                                id: title
                                width: Math.min(implicitWidth, parent.width - (source.of.pinned ? 21 : 0))
                                text: source.alike ? source.of.languageName : [source.of.name, source.of.languageName].join(" · ")
                                textFormat: Text.PlainText
                                color: source.of.enabled ? Theme.text : Theme.textFaint
                                font.family: Theme.fontSans
                                font.pixelSize: Math.round(15 * Theme.textScale)
                                elide: Text.ElideRight
                            }
                            Icon { visible: source.of.pinned === true; anchors.verticalCenter: parent.verticalCenter; name: "pin"; size: 14; color: Theme.textFaint }
                        }
                        Text {
                            visible: source.trouble.length > 0
                            width: parent.width
                            text: source.trouble
                            textFormat: Text.PlainText
                            color: Theme.danger
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            elide: Text.ElideRight
                        }
                    }
                    Row {
                        id: controls
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        IconButton {
                            id: dots
                            anchors.verticalCenter: parent.verticalCenter
                            diameter: 40
                            iconName: "ellipsis"
                            tip: qsTr("More")
                            togglesPopup: menu
                            onClicked: if (!popupWasUp) menu.openAt(dots, dots.width - menu.implicitWidth, dots.height + 4, sheet.doings(source.of))
                        }
                        Toggle {
                            anchors.verticalCenter: parent.verticalCenter
                            Accessible.name: title.text
                            checked: source.of.enabled === true
                            onToggled: Extensions.setSourceEnabled(source.of.key, checked)
                        }
                    }
                }
            }
        }
    }
    ScButton {
        readonly property int many: sheet.here ? sheet.sources.length : (sheet.info.offers || []).length
        visible: !sheet.all && many > sheet.first
        variant: "ghost"
        compact: true
        text: qsTr("Show all %1").arg(many)
        onClicked: sheet.all = true
    }
    function doings(source) {
        return [
            !plays && { text: qsTr("Browse"), icon: "compass", enabled: source.enabled && !source.blocked, run: () => browse(source) },
            { text: qsTr("Source settings"), icon: "sliders-horizontal", enabled: !source.blocked, run: () => settings.get().start(source.key, source.name) },
            { text: source.pinned ? qsTr("Unpin") : qsTr("Pin"), icon: source.pinned ? "pin-off" : "pin", run: () => Extensions.setPinned(source.key, !source.pinned) },
            source.baseUrl && { text: qsTr("Open the site"), icon: "globe", detail: host(source.baseUrl).slice(0, 18), run: () => openSite(source) }].filter(Boolean)
    }
    ActionMenu { id: menu; roomy: true }
    LazyPanel { id: settings; SourceSettingsDialog {} }

    Column {
        width: parent.width
        visible: sheet.here
        SheetRow {
            visible: !!sheet.single
            iconName: "zap"
            text: qsTr("Turned on")
            switches: true
            checked: !!sheet.single && sheet.single.enabled
            onClicked: Extensions.setSourceEnabled(sheet.single.key, !sheet.single.enabled)
        }
        SheetRow {
            iconName: "pin"
            text: qsTr("Pinned to the top")
            switches: true
            checked: sheet.info.pinned === true
            onClicked: Extensions.setExtensionPinned(sheet.ext, sheet.info.pinned !== true)
        }
        SheetRow {
            visible: !!sheet.single
            enabled: !!sheet.single && !sheet.single.blocked
            iconName: "sliders-horizontal"
            text: qsTr("Source settings")
            onClicked: settings.get().start(sheet.single.key, sheet.single.name)
        }
        SheetRow {
            visible: !!sheet.single && !!sheet.single.baseUrl
            iconName: "globe"
            text: qsTr("Open the site")
            value: sheet.single ? sheet.host(sheet.single.baseUrl) : ""
            onClicked: sheet.openSite(sheet.single)
        }
        SheetRow {
            visible: !!sheet.info.earlier
            enabled: !sheet.busy
            iconName: "undo-2"
            text: qsTr("Go back to %1").arg(sheet.info.earlier || "")
            onClicked: {
                const task = Extensions.goBack(sheet.info.kind, sheet.info.pkg)
                task.finished.connect(r => Router.toast(qsTr("%1 is back at %2").arg(r.name).arg(r.version), "success"))
                task.failed.connect(e => Router.toast(e, "error"))
            }
        }
        SheetRow {
            visible: sheet.info.held === true || !!sheet.info.update || !!sheet.info.earlier
            iconName: "lock"
            text: qsTr("Stay on this version")
            switches: true
            checked: sheet.info.held === true
            onClicked: Extensions.hold(sheet.info.kind, sheet.info.pkg, sheet.info.held !== true)
        }
        SheetRow {
            iconName: "trash"
            text: qsTr("Remove")
            danger: true
            onClicked: sheet.owner.askRemove(sheet.info)
        }
    }
}
