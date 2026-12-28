import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A comic's or a novel's page in a wide window, on its left: the cover from
// the corner, the button that reads, what can be done, and what is known of
// it. It scrolls by itself where a window is too low for all of it.
Flickable {
    id: side
    property var series: ({})
    property string referer: ""
    property var facts: []              // FactGrid's
    property bool saved: false
    property var library: ({})
    property var quick: []
    property string iconName: "book-open"
    property string primaryText: ""
    property string primaryDetail: ""
    property real share: -1
    property bool busy: false
    property real inset: 0              // the status bar's
    // A card on its own colours, instead of the window's corner.
    property bool card: false
    signal primary()
    signal toggled()
    signal more(Item anchor)
    readonly property alias coverItem: cover

    contentHeight: under.y + under.height + 24
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height + 1
    clip: true
    WheelScroll {}

    Component.onCompleted: Qt.callLater(() => { if (Router.shell && Router.shell.land) Router.shell.land(side.coverItem) })

    Shadow { visible: side.card && !Theme.retro; target: cover; lift: 1 }
    Cover {
        id: cover
        x: side.card ? 24 : 0
        y: side.card ? side.inset + (Theme.retro ? 24 : 84) : 0
        width: side.width - x
        height: Math.round(Math.min(width * 1.42, Math.max(220, side.height * (side.card ? 0.52 : 0.565))))
        radius: Math.round((side.card ? 16 : 24) * Theme.roundness)
        square: side.card ? Qt.vector4d(0, 0, 0, 0) : Qt.vector4d(1, 1, 0, 1)
        keepWhileLoading: true
        source: side.series.cover || ""
        referer: side.referer
        title: side.series.title || ""
    }
    AbstractButton {
        id: back
        // Retro has its back button in the app bar.
        visible: !Theme.retro
        x: 24
        y: side.inset + 24
        width: 44
        height: 44
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: qsTr("Back")
        onClicked: Router.back()
        background: Rectangle {
            radius: Theme.pill(height)
            color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, back.hovered ? 0.76 : 0.62)
            border.width: back.visualFocus ? 2 : 0
            border.color: "white"
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
        contentItem: Item {
            Icon {
                anchors.centerIn: parent
                name: "arrow-left"
                size: 20
                color: "white"
                scale: back.pressed ? 0.88 : 1
                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutBack } }
            }
        }
    }
    Column {
        id: under
        x: 24
        y: cover.y + cover.height + (side.card ? 20 : 24)
        width: side.width - x
        spacing: 10
        PlayPill {
            width: parent.width
            height: 54
            twoLines: true
            iconName: side.iconName
            text: side.primaryText
            detail: side.primaryDetail
            share: side.share
            busy: side.busy
            onClicked: side.primary()
        }
        BookActions {
            width: parent.width
            library: side.library
            saved: side.saved
            quick: side.quick
            onToggled: side.toggled()
            onMore: (anchor) => side.more(anchor)
        }
        FactGrid {
            width: parent.width
            topPadding: 12
            rowSpacing: 12
            valueSize: Theme.textMd
            facts: side.facts
        }
    }
}
