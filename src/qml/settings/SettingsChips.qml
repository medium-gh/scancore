import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A category's sections as chips: a tap scrolls to one, and the chip of
// the one being read stays lit. Sits on a veil over the page.
Item {
    id: root
    // The SettingsPane shown, and the Flickable it scrolls in.
    property Item pane: null
    property Flickable flick: null
    // How far below the flickable's top the sections land.
    property real landing: height + 8
    property bool wrap: false
    property var groups: []
    property int current: 0

    implicitHeight: groups.length > 1 ? (wrap ? flow.implicitHeight + 24 : 60) : 0
    visible: groups.length > 1

    function refresh() {
        if (!pane || !pane.groups) { groups = []; return }
        const out = []
        for (let i = 0; i < pane.groups.length; i++) {
            const g = pane.groups[i]
            if (g && g.visible && typeof g.note === "string" && g.title) out.push(g)
        }
        groups = out
        follow()
    }
    function topOf(g) { return g && flick ? g.mapToItem(flick.contentItem, 0, 0).y : 0 }
    function follow() {
        if (!flick || groups.length === 0) return
        let at = 0
        for (let i = 0; i < groups.length; i++)
            if (topOf(groups[i]) - landing - 4 <= flick.contentY) at = i
        if (flick.contentY + flick.height >= flick.contentHeight - 4) at = groups.length - 1
        current = at
    }
    function scrollTo(i) {
        const g = groups[i]
        if (!g || !flick) return
        const y = Math.max(0, Math.min(topOf(g) - landing, flick.contentHeight - flick.height))
        if (flick.scrollTo) flick.scrollTo(y, true)
        else flick.contentY = y
        current = i
    }
    // A section by its (translated) title, as search found it.
    function show(title) {
        const i = groups.findIndex(g => g.title === title)
        if (i >= 0) scrollTo(i)
    }

    Connections {
        target: root.flick
        function onContentYChanged() { root.follow() }
        function onContentHeightChanged() { refreshLater.restart() }
    }
    Timer { id: refreshLater; interval: 120; onTriggered: root.refresh() }
    onPaneChanged: refreshLater.restart()

    Rectangle {
        anchors.fill: parent
        color: Theme.glass ? Theme.alpha(Theme.base, 0.7) : Theme.alpha(Theme.base, 0.97)
    }

    Flickable {
        id: strip
        visible: !root.wrap
        anchors.fill: parent
        contentWidth: row.width + 2 * Theme.gutter
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Row {
            id: row
            x: Theme.compact ? Theme.gutter : 0
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Repeater {
                model: root.wrap ? [] : root.groups
                Chip {
                    id: chip
                    required property var modelData
                    required property int index
                    height: 36
                    text: modelData.title
                    selected: root.current === index
                    onClicked: root.scrollTo(index)
                    onSelectedChanged: if (selected && strip.visible) {
                        const x = chip.x + row.x
                        if (x < strip.contentX || x + width > strip.contentX + strip.width)
                            strip.contentX = Math.max(0, Math.min(x - 24, strip.contentWidth - strip.width))
                    }
                }
            }
        }
    }

    Flow {
        id: flow
        visible: root.wrap
        y: 12
        width: parent.width
        spacing: 8
        Repeater {
            model: root.wrap ? root.groups : []
            Chip {
                required property var modelData
                required property int index
                height: 34
                text: modelData.title
                selected: root.current === index
                onClicked: root.scrollTo(index)
            }
        }
    }
}
