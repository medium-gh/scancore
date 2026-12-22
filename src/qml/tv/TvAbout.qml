import QtQuick
import Scancore

// A title's description, two lines of it. One that is longer is a stop:
// Select opens the whole text at the side.
TvControl {
    id: about
    property string text
    property string title
    property var tv: null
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
        color: about.focused ? Tv.focusInk : Tv.textMuted
        font.family: Tv.sans
        font.pixelSize: 24
        lineHeightMode: Text.FixedHeight
        lineHeight: 36
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        Behavior on color { ColorAnimation { duration: Tv.quick } }
    }
}
