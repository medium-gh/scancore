import QtQuick
import Scancore

// A list with nothing in it for now, said in a line.
Text {
    width: parent ? parent.width : 300
    topPadding: 28
    bottomPadding: 28
    leftPadding: Theme.gutter
    rightPadding: Theme.gutter
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.Wrap
    color: Theme.textFaint
    font.family: Theme.fontSans
    font.pixelSize: Theme.textMd
}
