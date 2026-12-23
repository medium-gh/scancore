import QtQuick
import Scancore

// What a title is, in a row of small pills under its name.
Flow {
    id: flow
    property var tags: []
    spacing: 10
    Repeater {
        model: flow.tags
        Rectangle {
            required property var modelData
            width: Math.min(words.implicitWidth + 36, 420)
            height: 46
            radius: 23
            color: Qt.rgba(242 / 255, 242 / 255, 243 / 255, 0.12)
            Text {
                id: words
                anchors.centerIn: parent
                width: Math.min(implicitWidth, 384)
                elide: Text.ElideRight
                text: String(parent.modelData)
                color: "#e4e4e7"
                font.family: Tv.sans
                font.pixelSize: 22
                font.weight: Font.Medium
                font.variableAxes: ({ "wght": 500 })
            }
        }
    }
}
