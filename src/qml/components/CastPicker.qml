import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The TVs, Chromecasts and Rokus on this network, to cast an episode to.
// Looks for them while open; picking one emits picked(device). A TV with a
// remote service has a second button, for its remote (TvRemoteSheet); one
// that has nothing else is there for that alone. Discovery
// can be blocked on some Wi-Fi, so one can also be added by its address.
Dialog {
    id: dialog
    enter: Motion.popIn
    exit: Motion.popOut
    signal picked(var device)
    // What its remote may open there.
    property string link: ""
    function control(device) {
        close()
        Router.openTvRemote(device, link)
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(400, (parent ? parent.width : 400) - 32)
    property EasedHeight grown: EasedHeight { of: dialog.implicitHeight; shown: dialog.visible }
    height: grown.height
    modal: true
    focus: true
    padding: 20
    property bool manualOpen: false
    property string manualKind: "chromecast"
    onOpened: {
        ipField.text = ""
        manualOpen = false
        manualKind = "chromecast"
        manualNameField.text = ""
        manualAddressField.text = ""
        manualPortField.text = ""
        Cast.search()
    }

    function submitManualDevice() {
        const addr = manualAddressField.text.trim()
        if (!addr.length) return
        const name = manualNameField.text.trim()
        const rawPort = parseInt(manualPortField.text.trim(), 10)
        const fallbackPort = manualKind === "roku" ? 8060 : 8009
        const port = !isNaN(rawPort) && rawPort > 0 && rawPort <= 65535 ? rawPort : fallbackPort
        Cast.addDevice(manualKind, name, addr, port)
        Router.toast(qsTr("Added %1").arg(name || addr), "success")
        manualNameField.text = ""
        manualAddressField.text = ""
        manualPortField.text = ""
    }

    Overlay.modal: Rectangle { color: Theme.overlay }
    background: SurfacePanel {
        radius: Theme.radiusXl
        fill: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
    }

    function kindLabel(kind) {
        if (kind === "chromecast") return qsTr("Chromecast")
        if (kind === "roku") return qsTr("Roku TV")
        if (kind === "remote") return qsTranslate("TvRemoteSheet", "TV remote")
        return qsTr("TV (DLNA)")
    }

    contentItem: Flickable {
        implicitHeight: Math.min(contents.implicitHeight, Math.max(120, (dialog.parent?.height ?? 480) - 84))
        contentHeight: contents.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: contents
            width: parent.width
            spacing: 12
            Row {
                spacing: 10
                Icon { name: "cast"; size: 20; color: Theme.text; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Cast to a TV")
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textLg
                    font.weight: Font.DemiBold
                }
                Spinner { visible: Cast.searching; size: 16; anchors.verticalCenter: parent.verticalCenter }
            }
            Repeater {
                // (A TV paired before that hides from the search.)
                model: Cast.searching || !TvRemote.offered ? Cast.devices : Array.from(Cast.devices).concat(Array.from(TvRemote.others))
                AbstractButton {
                    id: row
                    required property var modelData
                    width: parent ? parent.width : 0
                    height: 48
                    hoverEnabled: true
                    onClicked: {
                        if (modelData.kind === "remote") return dialog.control(modelData)
                        dialog.close()
                        dialog.picked(modelData)
                    }
                    background: Rectangle {
                        radius: Theme.radiusMd
                        color: row.hovered ? Theme.alpha(Theme.text, 0.07) : Theme.surface2
                    }
                    contentItem: Row {
                        leftPadding: 12
                        spacing: 12
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: row.modelData.kind === "chromecast" ? "cast" : row.modelData.kind === "remote" ? "remote" : "tv"; size: 18; color: Theme.textMuted }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                width: Math.min(implicitWidth, row.width - 42 - (remote.visible ? 60 : 12))
                                text: row.modelData.name
                                elide: Text.ElideRight
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textMd
                                font.weight: Font.Medium
                            }
                            Text {
                                text: dialog.kindLabel(row.modelData.kind)
                                color: Theme.textFaint
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs
                            }
                        }
                    }
                    IconButton {
                        id: remote
                        visible: row.modelData.remote > 0 && row.modelData.kind !== "remote"
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        diameter: 40
                        iconName: "remote"
                        tip: qsTranslate("TvRemoteSheet", "TV remote")
                        onClicked: dialog.control(row.modelData)
                    }
                }
            }
            Text {
                width: parent.width
                visible: Cast.devices.length === 0
                text: Cast.searching ? qsTr("Looking on this network…")
                    : qsTr("Nothing found on this Wi-Fi. Check that the TV is on the same network or enter its IP below.")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                wrapMode: Text.Wrap
            }
            Text {
                width: parent.width
                text: qsTr("IP address")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
            }
            Row {
                width: parent.width
                spacing: 8
                InlineField {
                    id: ipField
                    width: parent.width - addIp.width - 8
                    placeholderText: qsTr("e.g. 192.168.1.20")
                    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                    onAccepted: if (text.trim().length) Cast.addByAddress(text.trim())
                }
                ScButton {
                    id: addIp
                    text: qsTr("Add")
                    enabled: ipField.text.trim().length > 0
                    onClicked: Cast.addByAddress(ipField.text.trim())
                }
            }
            Text {
                width: parent.width
                visible: Cast.probeError.length > 0
                text: Cast.probeError
                color: Theme.danger
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                wrapMode: Text.Wrap
            }
            ScButton {
                compact: true
                variant: "ghost"
                iconName: dialog.manualOpen ? "chevron-up" : "plus"
                text: dialog.manualOpen ? qsTr("Hide manual setup") : qsTr("Add device manually")
                onClicked: dialog.manualOpen = !dialog.manualOpen
            }
            Column {
                width: parent.width
                visible: dialog.manualOpen
                spacing: 8
                Flow {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: [
                            { key: "chromecast", label: qsTr("Chromecast") },
                            { key: "dlna", label: qsTr("DLNA URL") },
                            { key: "roku", label: qsTr("Roku") },
                            { key: "remote", label: qsTr("Remote") }
                        ]
                        Chip {
                            required property var modelData
                            text: modelData.label
                            selected: dialog.manualKind === modelData.key
                            onClicked: dialog.manualKind = modelData.key
                        }
                    }
                }
                InlineField {
                    id: manualNameField
                    width: parent.width
                    placeholderText: qsTr("Device name (optional)")
                }
                Row {
                    width: parent.width
                    spacing: 8
                    InlineField {
                        id: manualAddressField
                        width: dialog.manualKind === "dlna" ? parent.width : parent.width - manualPortField.width - 8
                        placeholderText: dialog.manualKind === "dlna" ? qsTr("http://192.168.1.20:8080/desc.xml") : qsTr("IP or host")
                        inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                        onAccepted: dialog.submitManualDevice()
                    }
                    InlineField {
                        id: manualPortField
                        visible: dialog.manualKind !== "dlna"
                        width: 84
                        placeholderText: dialog.manualKind === "roku" ? "8060" : "8009"
                        inputMethodHints: Qt.ImhDigitsOnly
                        onAccepted: dialog.submitManualDevice()
                    }
                }
                ScButton {
                    text: qsTr("Add device")
                    iconName: "plus"
                    enabled: manualAddressField.text.trim().length > 0
                    onClicked: dialog.submitManualDevice()
                }
            }
            Text {
                width: parent.width
                text: qsTr("On Roku, enable Control by mobile apps. If Play on Roku is unavailable, try installing Media Assistant.")
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                wrapMode: Text.Wrap
            }
            DialogActions {
                ScButton { text: qsTr("Close"); variant: "ghost"; onClicked: dialog.close() }
                ScButton { text: qsTr("Look again"); iconName: "refresh-cw"; enabled: !Cast.searching; onClicked: Cast.search() }
            }
        }
    }
}
