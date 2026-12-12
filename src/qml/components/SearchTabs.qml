import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Search stays mounted underneath. Detail pages load on first selection,
// then keep their own chapter list and scroll position until closed.
Item {
    id: tabs
    property int current: 0
    property url detailPage: Qt.resolvedUrl("../pages/ComicDetails.qml")
    readonly property int count: results.count
    readonly property int barHeight: count ? (Theme.touch ? 48 : 40) : 0
    ListModel { id: results; dynamicRoles: true }

    function open(result, select) {
        const url = result.sourceUrl || result.url
        if (!url || result.catalog) return
        const key = JSON.stringify([result.source || "", url])
        for (let i = 0; i < count; ++i) {
            if (results.get(i).key === key) {
                if (select) current = i + 1
                strip.positionViewAtIndex(i, ListView.Contain)
                return
            }
        }
        results.append({ key: key, address: url, info: result,
                         label: [result.sourceLabel || result.source, result.title].filter(Boolean).join(" · ") || url })
        if (select) current = count
        Qt.callLater(strip.positionViewAtEnd)
    }
    function closeAt(i) {
        if (i < 0 || i >= count) return
        if (current === i + 1) current = Math.min(current, count - 1)
        else if (current > i + 1) --current
        results.remove(i)
    }
    function back() {
        if (!current) return false
        current = 0
        return true
    }

    IconButton {
        id: search
        visible: tabs.count > 0
        diameter: tabs.barHeight
        iconName: "search"
        tip: qsTr("Search results")
        iconColor: tabs.current === 0 ? Theme.accent : Theme.textMuted
        onClicked: tabs.back()
    }
    ListView {
        id: strip
        anchors.left: search.right
        anchors.right: parent.right
        height: tabs.barHeight
        orientation: ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        spacing: 4
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse
            onWheel: event => {
                const end = strip.originX + Math.max(0, strip.contentWidth - strip.width)
                strip.contentX = Math.max(strip.originX, Math.min(end,
                    strip.contentX - (event.angleDelta.y || event.angleDelta.x)))
            }
        }
        model: results
        delegate: Rectangle {
            id: tab
            required property int index
            required property string label
            readonly property bool selected: tabs.current === index + 1
            width: Math.min(strip.width, Theme.touch ? 174 : 212)
            height: strip.height
            radius: Theme.radiusMd
            color: selected ? Theme.surface3 : Theme.surface
            AbstractButton {
                anchors.fill: parent
                anchors.rightMargin: dismiss.width
                leftPadding: 10
                Accessible.name: tab.label
                Accessible.selected: tab.selected
                hoverEnabled: true
                ToolTip.visible: hovered && title.truncated
                ToolTip.text: tab.label
                contentItem: Text {
                    id: title
                    text: tab.label
                    color: tab.selected ? Theme.text : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                onClicked: tabs.current = tab.index + 1
            }
            IconButton {
                id: dismiss
                anchors.right: parent.right
                diameter: tab.height
                iconName: "x"
                iconSize: 15
                tip: qsTr("Close %1").arg(tab.label)
                onClicked: tabs.closeAt(tab.index)
            }
            TapHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                acceptedButtons: Qt.MiddleButton
                onTapped: tabs.closeAt(tab.index)
            }
        }
    }
    Repeater {
        model: results
        Loader {
            id: detail
            required property int index
            required property string address
            required property var info
            anchors.fill: parent
            anchors.topMargin: tabs.barHeight
            visible: tabs.current === index + 1
            clip: true
            function loadOnce() {
                if (visible && address && !source.toString())
                    setSource(tabs.detailPage, { url: address, summary: info })
            }
            onVisibleChanged: loadOnce()
            Component.onCompleted: loadOnce()
        }
    }
}
