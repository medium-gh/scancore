import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A small menu of actions, opened at a point (a right click or a long
// press). items: [{text, icon, danger, enabled, checked, run}]; a falsy
// entry is a divider. With `box` an entry is ticked and unticked while the
// menu stays open (so does one whose stays() says so); `key` then names it in
// `ticked`: {key: true | "some"}. `detail`: a word at the entry's end.
Popup {
    id: menu
    property var items: []
    // Larger, as the menus of a page's head have it.
    property bool roomy: false
    readonly property int rowHeight: roomy ? 46 : Theme.touch ? 44 : 38
    property var ticked: ({})

    // Opens with its top-left at (x, y) of `item`, kept inside the window.
    // A list too long for the room below that point scrolls there, unless
    // the room is small; then it moves up.
    property real room: 600
    property point pourFrom: Qt.point(0, 0)
    function openAt(item, px, py, list) {
        items = list
        const p = item.mapToItem(Overlay.overlay, px, py)
        const w = Overlay.overlay.width, h = Overlay.overlay.height
        room = h - p.y - 8 >= Math.min(h / 2, 240) ? h - p.y - 8 : h - 16
        x = Math.max(8, Math.min(p.x, w - implicitWidth - 8))
        y = Math.max(8, Math.min(p.y, h - implicitHeight - 8))
        // Glass: it pours out from that point.
        pourFrom = Qt.point(p.x - x, p.y - y)
        open()
    }
    // The list is laid out after openAt placed it.
    onImplicitHeightChanged: if (visible && parent) y = Math.max(8, Math.min(y, parent.height - implicitHeight - 8))

    parent: Overlay.overlay
    padding: 6
    modal: false
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    implicitWidth: roomy ? 264 : 240

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast }
            NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
        }
    }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast } }

    background: SurfacePanel {
        radius: menu.roomy ? Math.round(18 * Theme.roundness) : Theme.radiusLg
        origin: menu.pourFrom
        fill: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
    }

    // A long list (an episode's servers) scrolls inside the window.
    contentItem: Flickable {
        implicitHeight: Math.min(list.implicitHeight, menu.room - menu.topPadding - menu.bottomPadding)
        contentHeight: list.implicitHeight
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        clip: interactive
        WheelScroll {}
        Column {
            id: list
            width: parent.width
            spacing: 2
            Repeater {
                model: menu.items
                Item {
                    id: entry
                    required property var modelData
                    readonly property bool box: !!modelData && modelData.box === true
                    readonly property var on: !modelData ? false : modelData.key !== undefined ? menu.ticked[modelData.key] : modelData.checked
                    width: menu.availableWidth
                    height: modelData ? menu.rowHeight : menu.roomy ? 13 : 9
                    Rectangle {
                        visible: !entry.modelData
                        anchors.centerIn: parent
                        width: parent.width - 12
                        height: 1
                        color: Theme.border
                    }
                    AbstractButton {
                        id: button
                        visible: !!entry.modelData
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !!entry.modelData && entry.modelData.enabled !== false
                        opacity: enabled ? 1 : 0.4
                        Accessible.name: entry.modelData ? entry.modelData.text : ""
                        Accessible.checkable: entry.box || (!!entry.modelData && entry.modelData.key !== undefined)
                        Accessible.checked: entry.on === true
                        onClicked: {
                            const run = entry.modelData.run
                            if (!entry.box && !entry.modelData.stays?.()) menu.close()
                            if (run) run()
                        }
                        background: Rectangle {
                            radius: menu.roomy ? Theme.radiusCover : Theme.radiusMd
                            color: button.hovered || button.visualFocus || (menu.roomy && button.pressed) ? Theme.surface3 : "transparent"
                        }
                        contentItem: Item {
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                leftPadding: menu.roomy ? 12 : 10
                                spacing: menu.roomy ? 13 : 10
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: entry.modelData ? (entry.modelData.icon || "") : ""
                                    visible: name.length > 0
                                    size: menu.roomy ? 19 : 16
                                    color: entry.modelData && entry.modelData.danger ? Theme.danger : menu.roomy && entry.on === true ? Theme.text : Theme.textMuted
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    // Room for the icon before and the check after.
                                    width: Math.min(implicitWidth, button.width - parent.leftPadding - (entry.modelData && entry.modelData.icon ? parent.spacing + (menu.roomy ? 19 : 16) : 0)
                                                    - (detail.visible ? detail.implicitWidth + 24 : 36))
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                    text: entry.modelData ? entry.modelData.text : ""
                                    color: entry.modelData && entry.modelData.danger ? Theme.danger : Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: menu.roomy ? Math.round(15 * Theme.textScale) : Theme.textSm
                                    font.weight: entry.on === true && !entry.box ? Font.DemiBold : Font.Normal
                                }
                            }
                            Text {
                                id: detail
                                visible: text.length > 0 && !(entry.on === true) && !entry.box
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: entry.modelData && entry.modelData.detail ? entry.modelData.detail : ""
                                textFormat: Text.PlainText
                                color: Theme.textFaint
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Icon {
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                visible: entry.on === true && !entry.box
                                name: "check"
                                size: menu.roomy ? 18 : 16
                                color: Theme.accent
                            }
                            TickBox {
                                visible: entry.box
                                anchors.right: parent.right
                                anchors.rightMargin: 9
                                anchors.verticalCenter: parent.verticalCenter
                                on: entry.on === true
                                some: entry.on === "some"
                            }
                        }
                    }
                }
            }
        }
    }
}
