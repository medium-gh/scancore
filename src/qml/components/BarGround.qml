import QtQuick
import Scancore

// What a bar over a scrolling page stands on, so that what goes under it is
// gone: the page's colour or, with a wallpaper or a picture behind the pages,
// the very piece of it that is there.
Item {
    id: ground
    property color color: Theme.base
    // Only the colour (the player has its own greys).
    property bool plain: false
    readonly property Item behind: plain ? null : Theme.glass ? GlassScene.wallpaper : Theme.backgroundSource && Theme.windowOpacity > 0.999 ? GlassScene.picture : null
    // (A page in a window of its own has neither behind it.)
    readonly property bool cut: !!behind && behind.width > 0 && GraphicsInfo.api !== GraphicsInfo.Software
                                && behind.Window.window === ground.Window.window

    Rectangle {
        anchors.fill: parent
        visible: !ground.cut
        color: ground.color
    }
    Loader {
        anchors.fill: parent
        active: ground.cut && ground.visible
        sourceComponent: ShaderEffectSource {
            sourceItem: ground.behind
            // (mapToItem is not a binding: every ancestor's place is read, so
            // that a move anywhere redoes it.)
            sourceRect: {
                let moved = 0
                for (let p = ground; p; p = p.parent) moved += p.x + p.y + p.scale
                const at = ground.mapToItem(ground.behind, 0, 0)
                return Qt.rect(at.x, at.y, ground.width, ground.height)
            }
        }
    }
}
