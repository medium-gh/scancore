import QtQuick
import Scancore

// A title's description, a few lines of it. One that is longer is a stop:
// Select opens the whole text at the side.
TvControl {
    id: about
    property string text
    property string title
    property var tv: null
    property int lines: 2
    property int size: 24
    readonly property bool stop: words.truncated
    activeFocusOnTab: stop
    implicitHeight: words.height
    visible: text.length > 0
    onActivated: if (stop && tv) tv.ask({ kicker: qsTr("About"), title: title, text: text })

    Rectangle {
        anchors.fill: parent
        anchors.margins: -18
        anchors.leftMargin: -22
        anchors.rightMargin: -22
        radius: 24
        color: about.focused ? Tv.focus : "transparent"
        Behavior on color { ColorAnimation { duration: Tv.quick } }
    }
    Text {
        id: words
        width: parent.width
        text: about.text
        color: about.focused ? Tv.focusInk : Tv.textSoft
        font.family: Tv.sans
        font.pixelSize: about.size
        lineHeightMode: Text.FixedHeight
        lineHeight: Math.round(about.size * 1.5)
        wrapMode: Text.Wrap
        maximumLineCount: about.lines
        elide: Text.ElideRight
        Behavior on color { ColorAnimation { duration: Tv.quick } }
    }
}
