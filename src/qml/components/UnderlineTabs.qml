import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Tabs as words with a line under the one showing.
Row {
    id: tabs
    // [{key, label}]
    property var model: []
    property string current: ""
    property color ink: Theme.text
    signal picked(string key)
    spacing: 22

    Repeater {
        model: tabs.model
        AbstractButton {
            id: tab
            required property var modelData
            readonly property bool on: tabs.current === modelData.key
            height: 38
            width: label.implicitWidth
            Accessible.name: modelData.label
            Accessible.role: Accessible.PageTab
            onClicked: tabs.picked(modelData.key)
            contentItem: Item {}
            background: Item {}
            Text {
                id: label
                anchors.verticalCenter: parent.verticalCenter
                text: tab.modelData.label
                color: tab.on ? tabs.ink : Qt.rgba(tabs.ink.r, tabs.ink.g, tabs.ink.b, 0.55)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: tab.on ? Font.Bold : Font.DemiBold
                Behavior on color { ColorAnimation { duration: Motion.fast } }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                height: 2
                radius: 1
                width: tab.on ? parent.width : 0
                color: tabs.ink
                Behavior on width { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
            }
        }
    }
}
