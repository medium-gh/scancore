pragma Singleton
import QtQuick
import Scancore

// The video player's one look, whatever the theme: a picture is dark around,
// so all that lies over it is white on one dark material. NativePlayer and
// the page round it (PlayerTop, PlayerPanel, PlayerPrompt) take everything
// from here, so they read as one thing.
QtObject {
    // Panels, and the small signs over the picture.
    readonly property color ink: Qt.rgba(0.07, 0.07, 0.078, 0.95)
    readonly property color sign: Qt.rgba(0, 0, 0, 0.58)
    readonly property color line: Qt.rgba(1, 1, 1, 0.08)
    // Under a pointer, and pressed or chosen.
    readonly property color wash: Qt.rgba(1, 1, 1, 0.09)
    readonly property color held: Qt.rgba(1, 1, 1, 0.17)
    readonly property color text: "#ffffff"
    readonly property color dim: Qt.rgba(1, 1, 1, 0.66)
    readonly property color faint: Qt.rgba(1, 1, 1, 0.42)
    // The page under or beside the picture: its ground, its texts, its cards.
    readonly property color page: "#0b0b0c"
    readonly property color soft: "#a3a3ab"
    readonly property color quiet: "#8c8c95"
    readonly property color post: "#d6d6da"
    readonly property color card: "#151517"
    readonly property color warning: "#fbbf24"
    // The app's accent where it can be seen on black, else white.
    readonly property color accent: Theme.luminance(Theme.accent) > 0.12 ? Theme.accent : "#ffffff"
    readonly property int radius: Theme.radiusLg
    function pill(height) { return Theme.pill(height) }
}
