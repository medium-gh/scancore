pragma Singleton
import QtQuick

// The app's own is C++ (src/app/TouchArea.h).
QtObject {
    id: root
    property var masks: ({})
    property Component mask: Component {
        QtObject {
            property rect area
            function contains(point: point): bool {
                return point.x >= area.x && point.y >= area.y && point.x < area.x + area.width && point.y < area.y + area.height
            }
        }
    }
    function around(width, height) {
        const w = Math.round(width), h = Math.round(height)
        if (w <= 0 || h <= 0 || (w >= 44 && h >= 44)) return null
        const key = w + "x" + h, x = Math.max(0, 44 - w) / 2, y = Math.max(0, 44 - h) / 2
        if (!masks[key]) masks[key] = mask.createObject(root, { area: Qt.rect(-x, -y, w + 2 * x, h + 2 * y) })
        return masks[key]
    }
}
