import QtQuick
import Scancore

// The mark and the name, as they sit in the corner of every TV screen
// (where the opening leaves them): 30 px high at (96, 66).
Row {
    id: lockup
    property int markHeight: 30
    spacing: Math.round(markHeight * 0.62)
    Image {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.round(lockup.markHeight * 2.033)
        height: lockup.markHeight
        source: App.icon("scancore-mark", "#f2f2f3")
        sourceSize.width: Math.ceil(width * Tv.unit * Screen.devicePixelRatio)
        fillMode: Image.PreserveAspectFit
        smooth: true
    }
    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: "SCANCORE"
        color: Tv.text
        font.family: Tv.display
        font.pixelSize: Math.round(lockup.markHeight * 0.8)
        font.weight: Font.DemiBold
        // Space Grotesk is a variable font: its weight axis, set outright.
        font.variableAxes: ({ "wght": 600 })
        font.letterSpacing: Math.round(lockup.markHeight * 0.8) * 0.3
    }
}
