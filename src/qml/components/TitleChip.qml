import QtQuick
import Scancore

// A title the owner gave an account ("Owner", "Translator"…), in the colours
// of its avatar frame, beside the name.
Rectangle {
    id: chip
    property string title
    property string frame
    property int textSize: Theme.textXs

    // As the website's (lib/cosmetics.ts).
    readonly property var palettes: ({
        aurora: ["#34d399", "#8b5cf6"], inferno: ["#f97316", "#ef4444"], frost: ["#7dd3fc", "#38bdf8"],
        neon: ["#e879f9", "#22d3ee"], galaxy: ["#6366f1", "#c084fc"], sakura: ["#f472b6", "#f9a8d4"],
        royal: ["#f59e0b", "#fbbf24"], glitch: ["#22d3ee", "#f43f5e"], void: ["#a855f7", "#4c1d95"],
        wraith: ["#3f3f46", "#a1a1aa"]
    })
    readonly property var colors: palettes[frame] || [Theme.accent, Qt.lighter(Theme.accent, 1.3)]

    visible: title.length > 0
    implicitWidth: visible ? label.implicitWidth + 14 : 0
    implicitHeight: label.implicitHeight + 4
    radius: height / 2
    gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: chip.colors[0] }
        GradientStop { position: 1; color: chip.colors[1] }
    }
    Text {
        id: label
        anchors.centerIn: parent
        text: chip.title
        textFormat: Text.PlainText
        color: "white"
        style: Text.Raised
        styleColor: "#40000000"
        font.family: Theme.fontSans
        font.pixelSize: chip.textSize
        font.weight: Font.Bold
        font.letterSpacing: 0.2
    }
}
