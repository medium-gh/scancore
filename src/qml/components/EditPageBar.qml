import QtQuick
import Scancore

// The bar along the bottom of a page in edit mode: what to do, Reset and
// Done. `arrangers` are the page's PageArrangers (Reset clears them all).
Rectangle {
    id: bar
    property var arrangers: []
    property bool editing: false
    // Shows "Add section" (pages whose sections can be removed and added).
    property bool canAdd: false
    // Whether the page currently differs from its default layout.
    property bool arranged: true
    // When true, Reset opens a confirmation dialog before resetting.
    property bool confirmReset: false
    signal done()
    signal add()
    signal resetConfirmed()

    visible: editing
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    // Clear of a phone's floating bar.
    anchors.bottomMargin: (Theme.compact ? 22 : 28) + GlassScene.clearance
    width: Math.min(parent.width - 2 * Theme.gutter, row.implicitWidth + 32)
    height: 56
    radius: Theme.pill(height)
    color: Theme.surface
    border.width: 1
    border.color: Theme.borderStrong
    z: 50

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 12
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: !Theme.compact
            text: Theme.touch ? qsTr("Move sections with the arrows, hide them with the eye")
                              : qsTr("Drag sections to move them, hide them with the eye")
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }
        ScButton {
            visible: bar.canAdd
            text: qsTr("Add section")
            iconName: "plus"
            variant: "ghost"
            compact: true
            onClicked: bar.add()
        }
        ScButton {
            visible: !bar.confirmReset || bar.arranged
            text: bar.confirmReset ? qsTr("Reset layout to default") : qsTr("Reset")
            iconName: "rotate-ccw"
            variant: "ghost"
            compact: true
            onClicked: {
                if (bar.confirmReset) resetConfirmDialog.open()
                else bar.arrangers.forEach(a => a.reset())
            }
        }
        ScButton {
            text: qsTr("Done")
            iconName: "check"
            variant: "primary"
            compact: true
            onClicked: bar.done()
        }
    }

    ConfirmDialog {
        id: resetConfirmDialog
        heading: qsTr("Reset layout to default?")
        message: qsTr("Restores the default section order, visibility, and look for this page.")
        confirmText: qsTr("Reset layout")
        destructive: true
        onConfirmed: {
            bar.arrangers.forEach(a => a.reset())
            bar.resetConfirmed()
        }
    }
}
