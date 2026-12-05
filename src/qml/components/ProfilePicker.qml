import QtQuick
import QtQuick.Controls.Basic
import Scancore

// "Who is reading?" at start, when Settings → Profiles asks (Profiles.askNow):
// the profile in use carries on, another starts SCANCORE again on it.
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
    closePolicy: Popup.CloseOnEscape
    Overlay.modal: Item {}
    background: Rectangle { color: Theme.base }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic } }

    Component.onCompleted: if (Profiles.askNow) open()

    function pick(profile) {
        if (profile.active) close()
        else Profiles.switchTo(profile.id)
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
                        required property var modelData
                        width: 120
                        height: 150
                        radius: Theme.radiusLg
                        color: hover.hovered ? Theme.surface2 : "transparent"
                        border.width: modelData.active ? 1 : 0
                        border.color: Theme.border
                        HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: picker.pick(parent.modelData) }
                        Column {
                            anchors.centerIn: parent
                            spacing: 12
                            PersonMark {
                                anchors.horizontalCenter: parent.horizontalCenter
                                size: 72
                                profile: parent.parent.modelData
                            }
                            Text {
                                width: 108
                                horizontalAlignment: Text.AlignHCenter
                                text: parent.parent.modelData.name || qsTr("Main")
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textMd
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
