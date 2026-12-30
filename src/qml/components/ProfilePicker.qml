import QtQuick
import QtQuick.Controls.Basic
import Scancore

// "Who is reading?" at start, when Settings → Profiles asks (Profiles.askNow):
// the profile in use carries on, another starts SCANCORE again on it. A
// locked profile asks for its PIN first; the one in use, when locked, cannot
// be passed without it. TVs have their own (tv/TvProfiles).
Popup {
    id: picker
    parent: Overlay.overlay
    x: 0
    y: 0
    width: parent ? parent.width : 400
    height: parent ? parent.height : 800
    z: 990
    padding: 0
    modal: true
    focus: true
    // A locked profile in use stays covered until its PIN.
    closePolicy: Profiles.needsPin(Profiles.active) ? Popup.NoAutoClose : Popup.CloseOnEscape
    Overlay.modal: Item {}
    background: Rectangle { color: Theme.base }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic } }

    Component.onCompleted: if (Profiles.askNow && !App.tv) open()

    function pick(profile) {
        if (Profiles.needsPin(profile.id)) {
            pinAsk.ask(profile, qsTr("%1 is locked").arg(profile.name || qsTr("Main")), pin => Profiles.unlock(profile.id, pin))
            return
        }
        go(profile)
    }
    function go(profile) {
        if (profile.active) close()
        else Profiles.switchTo(profile.id)
    }
    PinDialog {
        id: pinAsk
        onAccepted2: picker.go(pinAsk.profile)
    }

    contentItem: Item {
        Column {
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 640)
            spacing: 32
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("Who is reading?")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.text2xl
                font.weight: Font.DemiBold
            }
            Flow {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width, Profiles.list.length * 132)
                spacing: 12
                Repeater {
                    model: Profiles.list
                    delegate: Rectangle {
                        id: tile
                        required property var modelData
                        width: 120
                        height: 160
                        radius: Theme.radiusLg
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: [tile.modelData.name || qsTr("Main"),
                            tile.modelData.maturity === 2 ? qsTr("Kids") : tile.modelData.maturity === 1 ? qsTr("No 18+") : "",
                            tile.modelData.locked === true ? qsTr("Locked") : "",
                            tile.modelData.active ? qsTr("Active") : ""].filter(Boolean).join(", ")
                        Accessible.onPressAction: picker.pick(tile.modelData)
                        Keys.onReturnPressed: picker.pick(tile.modelData)
                        Keys.onEnterPressed: picker.pick(tile.modelData)
                        Keys.onSpacePressed: picker.pick(tile.modelData)
                        color: hover.hovered || tile.activeFocus ? Theme.surface2 : "transparent"
                        border.width: tile.activeFocus ? 2 : modelData.active ? 1 : 0
                        border.color: tile.activeFocus ? Theme.accent : Theme.border
                        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: picker.pick(tile.modelData) }
                        Column {
                            anchors.centerIn: parent
                            spacing: 10
                            PersonMark {
                                anchors.horizontalCenter: parent.horizontalCenter
                                size: 72
                                profile: tile.modelData
                            }
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 6
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, tile.modelData.locked ? 86 : 108)
                                    text: tile.modelData.name || qsTr("Main")
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textMd
                                    elide: Text.ElideRight
                                }
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: tile.modelData.locked === true
                                    name: "lock"
                                    size: 14
                                    color: Theme.textFaint
                                }
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: tile.modelData.maturity === 1 || tile.modelData.maturity === 2
                                text: tile.modelData.maturity === 2 ? qsTr("Kids") : qsTr("No 18+")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                }
            }
        }
    }
}
