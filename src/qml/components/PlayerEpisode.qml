import QtQuick
import QtQuick.Controls.Basic
import Scancore

// An episode in the player's lists: its picture, its name, how far it is.
AbstractButton {
    id: row
    required property var modelData
    required property int index
    property bool current: false
    property bool playing: false
    property var progress: null
    readonly property string plain: qsTr("Episode ") + modelData.number
    // (Many sources name them "Episode 1".)
    readonly property string name: /^episode\s*[\d.]+$/i.test(String(modelData.title || "").trim()) ? "" : modelData.title || ""
    readonly property bool done: !!progress && progress.completed === true
    readonly property real part: !progress ? 0 : done ? 1 : progress.percent || 0
    height: 72
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    background: Rectangle {
        radius: Theme.radiusMd
        color: row.current ? PlayerLook.wash : row.pressed ? PlayerLook.held : row.hovered && !App.mobile ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
        border.width: row.visualFocus ? 2 : 0
        border.color: PlayerLook.text
    }
    contentItem: Item {
        Item {
            id: still
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 100
            height: 56
            Cover { anchors.fill: parent; radius: 8; source: row.modelData.image || ""; title: row.modelData.image || row.current ? "" : String(row.modelData.number ?? ""); titleSize: 17; tint: "#1d1d21" }
            Rectangle {
                anchors.fill: parent
                visible: row.current
                radius: Theme.roundness > 0 ? 8 : 0
                color: Qt.rgba(0, 0, 0, 0.55)
                // Playing: bars going up and down.
                Row {
                    anchors.centerIn: parent
                    height: 16
                    spacing: 3
                    Repeater {
                        model: [0.55, 1, 0.7]
                        Rectangle {
                            id: beat
                            required property real modelData
                            required property int index
                            property real level: 1
                            anchors.bottom: parent.bottom
                            width: 3
                            height: Math.max(3, 16 * modelData * level)
                            radius: 1.5
                            color: PlayerLook.text
                            SequentialAnimation on level {
                                running: row.current && row.playing && row.visible && !Motion.reduced
                                loops: Animation.Infinite
                                NumberAnimation { to: 0.35; duration: 380 + beat.index * 90; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1; duration: 420 + beat.index * 70; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                }
            }
            Rectangle {
                visible: row.part > 0 && !row.done
                x: 5
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 5
                width: parent.width - 10
                height: 3
                radius: 1.5
                color: Qt.rgba(1, 1, 1, 0.3)
                Rectangle { width: parent.width * Math.min(1, row.part); height: 3; radius: 1.5; color: PlayerLook.accent }
            }
        }
        Column {
            anchors.left: still.right
            anchors.leftMargin: 12
            anchors.right: tick.visible ? tick.left : parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                width: parent.width
                text: row.name || row.plain
                color: PlayerLook.text
                opacity: row.done && !row.current ? 0.6 : 1
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm + 1
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: row.name.length > 0
                text: row.plain
                color: PlayerLook.faint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs + 1
                elide: Text.ElideRight
            }
        }
        Icon {
            id: tick
            visible: row.done && !row.current
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            name: "check"
            size: 16
            color: PlayerLook.faint
        }
    }
}
