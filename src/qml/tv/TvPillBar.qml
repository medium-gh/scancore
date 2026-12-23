import QtQuick
import Scancore

// A line of TvPills, one of them chosen: Left and Right go along it, and
// it slides when there are more than fit.
FocusScope {
    id: bar
    // [{ value, label, icon, count, tint }]
    property var options: []
    property var selected: undefined
    property int pill: 64
    property int at: 0
    signal picked(var value)
    // "left" or "right": off the line's end.
    signal leaving(string direction)
    implicitHeight: pill

    // The remote on the chosen one, or where it was (`keep`).
    function focusIn(keep) {
        if (!keep) { const i = options.findIndex(o => o.value === selected); if (i >= 0) at = i }
        at = Math.max(0, Math.min(options.length - 1, at))
        const p = pills.itemAt(at)
        if (p) p.forceActiveFocus()
    }
    Keys.onPressed: (event) => {
        const d = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0
        if (!d) return
        event.accepted = true
        const n = at + d
        if (n < 0 || n >= options.length) { leaving(d < 0 ? "left" : "right"); return }
        at = n
        pills.itemAt(n).forceActiveFocus()
    }

    Row {
        id: row
        spacing: 12
        // The one the remote is on, always whole.
        readonly property Item here: { App.dependOn(row.width); return pills.itemAt(bar.at) }
        x: here && row.width > bar.width ? -Math.max(0, Math.min(row.width - bar.width, here.x + here.width / 2 - bar.width / 2)) : 0
        Behavior on x { NumberAnimation { duration: Tv.ms(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        Repeater {
            id: pills
            // (By count: the same pills stay when the list is made again.)
            model: bar.options.length
            TvPill {
                required property int index
                readonly property var option: bar.options[index] || ({})
                implicitHeight: bar.pill
                text: option.label || ""
                icon: option.icon || ""
                count: option.count || ""
                dot: option.tint || "transparent"
                on: option.value === bar.selected
                onActiveFocusChanged: if (activeFocus) bar.at = index
                onActivated: bar.picked(option.value)
            }
        }
    }
}
