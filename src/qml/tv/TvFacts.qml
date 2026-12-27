import QtQuick
import Scancore

// What a title is, in one line under its name: how well it is liked, whom it
// is for, and the rest with a dot between.
Row {
    id: line
    // "91%"
    property string score
    // "PG-13"
    property string rating
    property var facts: []
    property int size: 25
    spacing: 22

    component Said: Text {
        anchors.verticalCenter: parent.verticalCenter
        color: Tv.textSoft
        textFormat: Text.PlainText
        font.family: Tv.sans
        font.pixelSize: line.size
        font.weight: Font.Medium
        font.variableAxes: ({ "wght": 500 })
    }
    Said {
        id: liked
        visible: line.score.length > 0
        text: "★ " + line.score
        color: Tv.text
        font.weight: Font.Bold
        font.variableAxes: ({ "wght": 700 })
    }
    Rectangle {
        id: box
        visible: line.rating.length > 0
        anchors.verticalCenter: parent.verticalCenter
        width: age.implicitWidth + 20
        height: line.size + 11
        radius: 7
        color: "transparent"
        border.width: 1.5
        border.color: Tv.textMuted
        Said { id: age; anchors.centerIn: parent; anchors.verticalCenter: undefined; text: line.rating; font.pixelSize: line.size - 4 }
    }
    Said {
        visible: text.length > 0
        width: Math.min(implicitWidth, line.width - (liked.visible ? liked.width + line.spacing : 0) - (box.visible ? box.width + line.spacing : 0))
        text: line.facts.filter(Boolean).join("   ·   ")
        elide: Text.ElideRight
    }
}
