import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Anything on a page that stands for one title and is not a plain cover (a
// tile, a row, a wide picture): a press opens it, a long press or a right
// click gives its options, as on every cover.
AbstractButton {
    id: button
    property var item: ({})
    // What flies to the page it opens.
    property Item picture: null
    property bool hasMenu: true
    // Its own options in place of a title's: (item, button, x, y).
    property var menuFor: null
    function options(x, y) { menuFor ? menuFor(item, button, x, y) : Router.seriesMenu(item, button, x, y) }
    property var openTab: null
    property int radius: Theme.radiusLg
    // How far the ring of a keyboard or remote stands out from it.
    property int ringOut: 0
    readonly property string referer: Router.refererOf(item)
    signal opened(var item, Item picture)

    hoverEnabled: !Theme.touch
    focusPolicy: Qt.TabFocus
    Accessible.name: item && item.title ? item.title : text
    onClicked: opened(item, picture)
    // (A saved AniList show that came without a cover.)
    Component.onCompleted: if (!item?.cover && item?.progressAt !== undefined && /^anime:anilist:\d+$/.test(item.id || "")) Library.refreshCover(item.id)

    property point startPoint
    property bool menuCandidate: false
    function scrolling() {
        for (let p = parent; p; p = p.parent)
            if (p instanceof Flickable && (p.moving || p.dragging)) return true
        return false
    }
    onPressed: {
        startPoint = Qt.point(pressX, pressY)
        menuCandidate = hasMenu && !scrolling()
    }
    onItemChanged: menuCandidate = false
    onCanceled: menuCandidate = false
    onPressAndHold: {
        if (menuCandidate && !scrolling() && Math.hypot(pressX - startPoint.x, pressY - startPoint.y) <= Qt.styleHints.startDragDistance)
            options(pressX, pressY)
    }
    TapHandler {
        enabled: button.hasMenu
        acceptedButtons: Qt.RightButton
        // Mice only: touch taps ignore acceptedButtons (a tap would open it).
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onTapped: (point) => button.options(point.position.x, point.position.y)
    }
    TapHandler {
        enabled: !!button.openTab && !button.item.catalog && !!(button.item.sourceUrl || button.item.url)
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        acceptedButtons: Qt.MiddleButton
        onTapped: button.openTab(button.item, false)
    }

    Rectangle {
        z: 5
        visible: button.visualFocus
        anchors.fill: parent
        anchors.margins: -button.ringOut
        radius: button.radius + button.ringOut
        color: "transparent"
        border.width: 2
        border.color: Theme.accent
    }
}
