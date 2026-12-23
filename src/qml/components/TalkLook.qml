import QtQuick
import Scancore

// The colours of what people say: the theme's, or the player's own.
QtObject {
    property bool dark: false
    // On a panel, which is lighter than a page.
    property bool raised: false
    readonly property color ink: dark ? PlayerLook.text : Theme.text
    readonly property color soft: dark ? PlayerLook.soft : Theme.textMuted
    readonly property color faint: dark ? PlayerLook.quiet : Theme.textFaint
    readonly property color post: dark ? PlayerLook.post : Theme.eink ? Theme.text : Theme.alpha(Theme.text, 0.87)
    readonly property color card: dark ? PlayerLook.card : raised ? Theme.surface2 : Theme.surface
    readonly property color field: dark ? "#1c1c1f" : raised ? Theme.surface3 : Theme.surface2
    readonly property color line: dark ? Qt.rgba(1, 1, 1, 0.13) : Theme.eink ? Theme.borderStrong : Theme.alpha(Theme.text, 0.13)
    // Cards are told from a light page by their edge.
    readonly property int edge: !dark && (Theme.eink || !Theme.dark) ? 1 : 0
    readonly property color accent: dark ? PlayerLook.text : Theme.accent
    readonly property color accentInk: dark ? "#0b0b0c" : Theme.accentInk
    readonly property color star: dark ? "#fbbf24" : Theme.starColor
}
