import QtQuick
import Scancore

// The buttons at the foot of a dialog, given in reading order with the main
// one last. In a row at the right when they fit; on a phone two or three
// share the width equally; when they do not fit side by side (a long
// translation, a narrow screen) they stack full width, the main one on top.
// Never past the dialog's edges.
Item {
    id: root
    default property alias buttons: holder.data
    property real spacing: 8

    width: parent ? parent.width : 300
    implicitHeight: 38

    function relayout() {
        const list = []
        for (let i = 0; i < holder.children.length; ++i) {
            const c = holder.children[i]
            if (c.visible) list.push(c)
        }
        const n = list.length
        if (n === 0) { root.implicitHeight = 0; return }
        const h = list.reduce((m, c) => Math.max(m, c.implicitHeight), 0)
        const w = root.width
        const total = list.reduce((s, c) => s + c.implicitWidth, 0) + spacing * (n - 1)
        if (Theme.compact && n <= 3) {
            const each = (w - spacing * (n - 1)) / n
            if (list.every(c => c.implicitWidth <= each)) {
                list.forEach((c, i) => { c.x = i * (each + spacing); c.y = 0; c.width = each; c.height = h })
                root.implicitHeight = h
                return
            }
        } else if (total <= w) {
            let x = w - total
            for (const c of list) {
                c.x = x; c.y = 0; c.width = c.implicitWidth; c.height = h
                x += c.implicitWidth + spacing
            }
            root.implicitHeight = h
            return
        }
        let y = 0
        for (let i = n - 1; i >= 0; --i) {
            const c = list[i]
            c.x = 0; c.y = y; c.width = w; c.height = h
            y += h + spacing
        }
        root.implicitHeight = y - spacing
    }
    // (Its buttons still tell of changes while the dialog is torn down.)
    function soon() { if (root.relayout) Qt.callLater(root.relayout) }

    property var hooked: []
    function hook() {
        for (let i = 0; i < holder.children.length; ++i) {
            const c = holder.children[i]
            if (hooked.indexOf(c) >= 0) continue
            hooked.push(c)
            c.visibleChanged.connect(soon)
            c.implicitWidthChanged.connect(soon)
        }
        soon()
    }
    onWidthChanged: soon()
    Component.onCompleted: hook()
    Connections {
        target: Theme
        function onCompactChanged() { root.soon() }
    }

    Item {
        id: holder
        anchors.fill: parent
        onChildrenChanged: root.hook()
    }
}
