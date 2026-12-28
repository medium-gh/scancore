import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A sheet from the bottom edge on phones, a panel in the middle elsewhere:
// its title with a close button, a body that scrolls, and a row of buttons
// that stays put (`actions`).
Dialog {
    id: dialog
    property string heading
    property real panelWidth: 460
    property real gap: 16
    default property alias body: column.data
    property alias actions: buttons.data
    readonly property bool sheet: Theme.compact
    readonly property real safeBottom: sheet && parent && covered === 0 ? parent.SafeArea.margins.bottom : 0
    // What a phone's keyboard covers of the window: the sheet stands on it.
    readonly property real covered: sheet && parent && Keyboard.up ? Math.max(0, parent.height - Keyboard.top) : 0

    parent: Overlay.overlay
    width: sheet ? (parent ? parent.width : 400) : Math.min(panelWidth, (parent ? parent.width : panelWidth) - 32)
    property EasedHeight grown: EasedHeight { of: dialog.implicitHeight; shown: dialog.visible }
    height: Math.min(grown.height, parent ? (sheet ? Math.min(parent.height * 0.86, parent.height - covered - 40) : parent.height - 48) : 640)
    x: parent ? (parent.width - width) / 2 : 0
    readonly property real restY: parent ? (sheet ? parent.height - height - covered : Keyboard.dialogY(parent, height)) : 0
    // 0 at rest, 1 below the screen: what the slides move, so a sheet that
    // grows or shrinks on its way still ends on the bottom edge.
    property real slide: 0
    y: sheet && parent ? restY + slide * (parent.height - restY) : restY
    modal: true
    focus: true
    padding: 0
    title: ""
    Overlay.modal: Rectangle { color: Theme.overlay }

    enter: sheet ? riseIn : Motion.popIn
    exit: sheet ? riseOut : Motion.popOut
    property Transition riseIn: Transition {
        NumberAnimation { target: dialog; property: "slide"; from: 1; to: 0; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
    }
    property Transition riseOut: Transition {
        NumberAnimation { target: dialog; property: "slide"; to: 1; duration: Motion.normal; easing.type: Easing.InCubic }
    }

    background: SurfacePanel {
        radius: dialog.sheet ? Math.round(24 * Theme.roundness) : Theme.radiusXl
        bottomLeftRadius: dialog.sheet ? 0 : Theme.radiusXl
        bottomRightRadius: dialog.sheet ? 0 : Theme.radiusXl
        fill: Theme.surface
        border.width: dialog.sheet ? 0 : 1
        border.color: Theme.borderStrong
        Rectangle {
            visible: dialog.sheet
            anchors.horizontalCenter: parent.horizontalCenter
            y: 10
            width: 36
            height: 4
            radius: 2
            color: Theme.alpha(Theme.text, 0.2)
        }
    }

    contentItem: Item {
        id: frame
        readonly property real side: dialog.sheet ? 20 : 24
        implicitHeight: flick.y + column.implicitHeight + foot.height

        Text {
            id: name
            x: frame.side
            y: dialog.sheet ? 44 - height / 2 : 22
            width: parent.width - 2 * x - 40
            text: dialog.heading
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: dialog.sheet ? Theme.textXl : Theme.textLg
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        IconButton {
            anchors.right: parent.right
            anchors.rightMargin: dialog.sheet ? 13 : frame.side - 8
            anchors.verticalCenter: name.verticalCenter
            iconName: "x"
            tip: qsTr("Close")
            onClicked: dialog.close()
        }
        Flickable {
            id: flick
            y: dialog.sheet ? 70 : name.y + name.height + 14
            width: parent.width
            height: parent.height - y - foot.height
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            contentHeight: column.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            WheelScroll {}
            ScrollBar.vertical: ScScrollBar {}
            Column {
                id: column
                x: frame.side
                width: flick.width - 2 * x
                spacing: dialog.gap
                bottomPadding: 6
            }
        }
        Item {
            id: foot
            anchors.bottom: parent.bottom
            width: parent.width
            height: (buttons.implicitHeight > 0 ? buttons.implicitHeight + 28 : 14) + dialog.safeBottom
            Row {
                id: buttons
                anchors.right: parent.right
                anchors.rightMargin: frame.side
                y: 12
                spacing: 8
            }
        }
    }
}
