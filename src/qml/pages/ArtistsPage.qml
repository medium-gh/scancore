import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Artists for Music's Home to start from (ArtistPicker).
Item {
    id: page
    readonly property real side: Theme.gutter
    readonly property real inner: Math.min(width - 2 * side, 1100)
    ArtistPicker { id: picker; query: field.text }

    PageHeader {
        id: header
        width: parent.width
        title: qsTranslate("ArtistPicker", "Pick artists")
        showBack: true
        keepBeside: true
        ScButton {
            anchors.verticalCenter: parent?.verticalCenter
            variant: "primary"
            compact: true
            text: qsTranslate("Router", "Done")
            onClicked: { picker.done(); Router.leave(page) }
        }
    }
    SearchField {
        id: field
        x: page.side
        y: header.y + header.height + 8
        width: Math.min(page.inner, 520)
        roomy: true
        placeholderText: qsTranslate("CommandPalette", "Search")
    }
    GridView {
        id: grid
        readonly property int across: Math.max(3, Math.floor((page.inner + 16) / 156))
        anchors.top: field.bottom
        anchors.topMargin: 12
        anchors.bottom: parent.bottom
        x: page.side - 8
        width: page.inner + 16
        cellWidth: Math.floor(width / across)
        cellHeight: cellWidth - 16 + 8 + Math.round(38 * Math.max(1, Theme.textScale)) + 14
        clip: true
        model: picker.rows
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        topMargin: 8
        bottomMargin: Math.max(96, GlassScene.clearance + 40)
        Component.onCompleted: GlassScene.track(grid)
        WheelScroll {}
        ScrollBar.vertical: ScScrollBar {}
        displaced: Transition { enabled: !Motion.reduced; NumberAnimation { properties: "x,y"; duration: Motion.normal; easing.type: Easing.OutCubic } }
        add: Transition { enabled: !Motion.reduced; NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.normal } }
        delegate: AbstractButton {
            id: tile
            required property string key
            required property string title
            required property string cover
            readonly property bool on: !!picker.picks[key]
            width: grid.cellWidth
            height: grid.cellHeight
            hoverEnabled: !Theme.touch
            Accessible.name: title
            Accessible.role: Accessible.CheckBox
            Accessible.checked: on
            onClicked: { if (Theme.touch) Qt.inputMethod.hide(); picker.toggle(key) }
            Item {
                id: art
                x: 8
                width: parent.width - 16
                height: width
                scale: tile.pressed ? 0.95 : 1
                Behavior on scale { NumberAnimation { duration: Motion.fast } }
                Cover {
                    anchors.fill: parent
                    anchors.margins: tile.on ? 6 : 0
                    Behavior on anchors.margins { NumberAnimation { duration: Motion.fast } }
                    radius: width / 2
                    source: tile.cover
                    title: tile.title
                }
                Rectangle {
                    anchors.fill: parent
                    visible: tile.on || tile.visualFocus
                    radius: width / 2
                    color: "transparent"
                    border.width: 3
                    border.color: Theme.accent
                }
                Rectangle {
                    visible: tile.on
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Math.round(parent.width * 0.05)
                    width: 26; height: 26; radius: 13
                    color: Theme.accent
                    border.width: 2
                    border.color: Theme.base
                    Icon { anchors.centerIn: parent; name: "check"; size: 14; color: Theme.accentInk }
                }
            }
            Text {
                y: art.height + 8
                x: 4
                width: parent.width - 8
                horizontalAlignment: Text.AlignHCenter
                text: tile.title
                textFormat: Text.PlainText
                color: tile.on ? Theme.text : Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
    }
    StateView {
        y: grid.y
        width: parent.width
        within: grid
        visible: picker.loading || picker.error.length > 0 || picker.nothing
        loading: picker.loading
        error: picker.error
        empty: picker.nothing
        emptyTitle: qsTranslate("YtmSearch", "Nothing found")
        emptyIcon: "search"
        onRetry: picker.retry()
    }
}
