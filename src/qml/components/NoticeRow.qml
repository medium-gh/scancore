import QtQuick
import Scancore

// One line a page has to say, with what to do about it at its end.
Item {
    id: notice
    property string iconName: "info"
    property color tone: Theme.warning
    property string text: ""
    property string actionText: ""
    property real sides: Theme.gutter
    signal acted()
    width: parent ? parent.width : 400
    height: visible ? 48 : 0

    Icon {
        id: glyph
        x: notice.sides
        anchors.verticalCenter: parent.verticalCenter
        name: notice.iconName
        size: 18
        color: notice.tone
    }
    Text {
        anchors.left: glyph.right
        anchors.leftMargin: 10
        anchors.right: act.visible ? act.left : parent.right
        anchors.rightMargin: act.visible ? 8 : notice.sides
        anchors.verticalCenter: parent.verticalCenter
        text: notice.text
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
    }
    ScButton {
        id: act
        visible: notice.actionText.length > 0
        anchors.right: parent.right
        anchors.rightMargin: notice.sides
        anchors.verticalCenter: parent.verticalCenter
        compact: true
        text: notice.actionText
        onClicked: notice.acted()
    }
}
