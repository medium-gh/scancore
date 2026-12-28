import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The title of a page that is one of several things: all their names, the
// one it is lit. options: [{value, label}].
Flickable {
    id: words
    property var options: []
    property string value
    property int size: Math.round((Theme.compact ? 24 : 28) * Theme.textScale)
    signal picked(string value)

    implicitWidth: line.width
    contentWidth: line.width
    contentHeight: height
    clip: contentWidth > width
    interactive: contentWidth > width
    flickableDirection: Flickable.HorizontalFlick
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: Motion.flickVelocity
    flickDeceleration: Motion.flickDeceleration
    NumberAnimation { id: slide; target: words; property: "contentX"; duration: Motion.normal; easing.type: Easing.OutCubic }
    // The one lit, and a little of what is beside it, in sight.
    function reveal() {
        const i = options.findIndex(o => o.value === value), item = i >= 0 ? list.itemAt(i) : null
        if (!item || contentWidth <= width) return
        slide.to = Math.max(0, Math.min(contentWidth - width, item.x - width * 0.25))
        slide.restart()
    }
    onValueChanged: reveal()
    onWidthChanged: Qt.callLater(words.reveal)
    onContentWidthChanged: Qt.callLater(words.reveal)

    Row {
        id: line
        height: parent.height
        spacing: Theme.compact ? 18 : 22
        Repeater {
            id: list
            model: words.options
            AbstractButton {
                id: word
                required property var modelData
                readonly property bool on: modelData.value === words.value
                height: line.height
                width: Math.ceil(label.implicitWidth)
                hoverEnabled: !Theme.touch
                focusPolicy: Qt.TabFocus
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.label
                Accessible.selected: on
                onClicked: if (!on) words.picked(modelData.value)
                contentItem: Item {
                    Text {
                        id: label
                        anchors.verticalCenter: parent.verticalCenter
                        text: word.modelData.label
                        textFormat: Text.PlainText
                        color: word.on ? Theme.text : word.hovered || word.pressed ? Theme.textMuted : Theme.textFaint
                        font.family: Theme.fontDisplay
                        font.pixelSize: words.size
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.3
                        Behavior on color { ColorAnimation { duration: Motion.normal } }
                    }
                    Rectangle {
                        visible: word.visualFocus
                        anchors.fill: label
                        anchors.margins: -4
                        anchors.leftMargin: -7
                        anchors.rightMargin: -7
                        radius: Math.min(10, Theme.pill(height))
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.accent
                    }
                }
            }
        }
    }
}
