import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The TVs, Chromecasts and Rokus on this network, to cast an episode to.
// Looks for them while open; picking one emits picked(device). Discovery
// can be blocked on some Wi-Fi, so a Roku can also be added
// by IP address.
Dialog {
    id: dialog
    enter: Motion.popIn
    exit: Motion.popOut
    signal picked(var device)

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(400, (parent ? parent.width : 400) - 32)
    modal: true
    focus: true
    padding: 20
    onOpened: {
        ipField.text = ""
        Cast.search()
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
                model: Cast.devices
                AbstractButton {
                    id: row
                    required property var modelData
                    width: parent.width
                    height: 48
                    hoverEnabled: true
                    onClicked: {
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
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: row.modelData.kind === "chromecast" ? "cast" : "tv"; size: 18; color: Theme.textMuted }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            Text { text: row.modelData.name; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: Theme.textMd; font.weight: Font.Medium }
                            Text {
                                text: dialog.kindLabel(row.modelData.kind)
                                color: Theme.textFaint
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs
                            }
                        }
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
                text: qsTr("Roku IP address")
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
