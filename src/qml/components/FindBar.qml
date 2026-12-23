import QtQuick
import Scancore

// Finding in a list, over the row of its tabs: it opens out of the icon that
// asked for it, and folds back into it. In the page, not the list (a
// ListView takes the focus from a field inside it with every letter).
Item {
    id: bar
    property bool open: false
    property string placeholder: ""
    property real sides: Theme.gutter
    // Where the icon's middle is, from the right edge.
    property real from: 74
    readonly property alias text: field.text
    signal closed()
    height: 48
    visible: at > 0
    property real at: 0
    Behavior on at { NumberAnimation { duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
    onOpenChanged: {
        at = open ? 1 : 0
        if (open) field.forceActiveFocus(Qt.TabFocusReason)
        else { field.text = ""; field.focus = false }
        if (open && Theme.touch) Qt.inputMethod.show()
    }

    BarGround {
        anchors.fill: parent
        opacity: Math.min(1, bar.at * 2)
        // (The tabs' own line, without the mark under the one showing.)
        Rectangle {
            anchors.bottom: parent.bottom
            x: Theme.compact ? 0 : bar.sides
            width: parent.width - 2 * x
            height: 1
            color: Theme.border
        }
    }
    // (Nothing under it is pressed.)
    MouseArea { anchors.fill: parent; enabled: bar.open }
    Item {
        readonly property real full: bar.width - 2 * bar.sides - 44
        x: bar.sides + (bar.width - bar.sides - bar.from - 20) * (1 - bar.at)
        width: Math.max(40, full * bar.at)
        height: 40
        anchors.verticalCenter: parent.verticalCenter
        opacity: Math.min(1, bar.at * 1.6)
        SearchField {
            id: field
            width: parent.width
            placeholderText: bar.at > 0.6 ? bar.placeholder : ""
            Keys.onEscapePressed: bar.closed()
        }
    }
    IconButton {
        anchors.right: parent.right
        anchors.rightMargin: bar.sides - 8
        anchors.verticalCenter: parent.verticalCenter
        opacity: bar.at
        diameter: 44
        iconSize: 20
        iconName: "x"
        tip: qsTr("Close")
        onClicked: bar.closed()
    }
}
