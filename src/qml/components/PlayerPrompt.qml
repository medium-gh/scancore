import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import Scancore

// What the video offers now, always in the same place: to skip the opening,
// or the next episode with its countdown.
Item {
    id: prompt
    required property var watch
    property bool offered: watch.showSkip || watch.nextOffered
    // Kept while it goes, so it does not change on its way out.
    property bool next: false
    property string label: ""
    readonly property string says: watch.nextOffered ? (watch.askContinue ? qsTr("Still watching?") : qsTr("Next episode")) : watch.showSkip ? watch.skipLabel : ""
    onSaysChanged: if (says) { label = says; next = watch.nextOffered }
    Component.onCompleted: if (says) { label = says; next = watch.nextOffered }
    implicitWidth: line.implicitWidth
    implicitHeight: 42
    property real there: offered ? 1 : 0
    Behavior on there { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
    visible: there > 0.01
    enabled: offered
    opacity: there
    transform: Translate { x: (1 - prompt.there) * 18 }

    Row {
        id: line
        anchors.right: parent.right
        spacing: 8
        AbstractButton {
            id: go
            implicitWidth: inside.implicitWidth + 36
            height: 42
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            scale: pressed ? 0.97 : 1
            Behavior on scale { NumberAnimation { duration: Motion.fast } }
            Accessible.name: prompt.label
            background: Rectangle {
                radius: PlayerLook.pill(height)
                color: go.hovered && !App.mobile ? "#e4e4e7" : "#ffffff"
                border.width: go.visualFocus ? 2 : 0
                border.color: PlayerLook.accent
            }
            contentItem: Item {
                implicitWidth: inside.implicitWidth
                Row {
                    id: inside
                    anchors.centerIn: parent
                    spacing: 9
                    Icon {
                        visible: !ring.visible
                        anchors.verticalCenter: parent.verticalCenter
                        name: prompt.next ? "play-filled" : "skip-forward-filled"
                        size: 16
                        color: "#0b0b0c"
                    }
                    // Seconds left, and the ring that runs out with them.
                    Item {
                        id: ring
                        visible: prompt.next && !prompt.watch.askContinue
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24
                        height: 24
                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: "#0b0b0c"
                                strokeWidth: 2
                                fillColor: "transparent"
                                capStyle: ShapePath.RoundCap
                                PathAngleArc { centerX: 12; centerY: 12; radiusX: 11; radiusY: 11; startAngle: -90; sweepAngle: 360 * prompt.watch.nextLeft }
                            }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: Math.max(0, Math.ceil(prompt.watch.nextLeft * prompt.watch.nextSeconds))
                            color: "#0b0b0c"
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs
                            font.weight: Font.Bold
                            font.features: { "tnum": 1 }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: prompt.next && prompt.watch.askContinue ? qsTr("Play next") : prompt.label
                        color: "#0b0b0c"
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm + 1
                        font.weight: Font.DemiBold
                    }
                }
            }
            onClicked: prompt.next ? prompt.watch.nextEpisode() : prompt.watch.pressSkip()
        }
        PlayerButton {
            visible: prompt.next
            diameter: 42
            iconName: "x"
            tip: qsTr("Cancel")
            background: Rectangle { radius: PlayerLook.pill(height); color: PlayerLook.sign }
            onClicked: prompt.watch.cancelNext()
        }
    }
}
