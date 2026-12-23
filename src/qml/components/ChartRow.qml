import QtQuick
import Scancore

// Titles in their order, three to a column: a cover, its place, its name
// and what it is; `told` ones (novels) with who wrote it and how it begins.
ListView {
    id: chart
    property var items: []
    property bool told: false
    property var lineFor: (item) => ""
    property var openTab: null
    signal opened(var item, Item coverItem)

    readonly property int rows: 3
    readonly property real by: Math.max(1, Theme.textScale)
    readonly property int rowHeight: Math.round((told ? 124 : 92) * by)
    readonly property int gap: width < 640 ? 14 : 16
    readonly property real room: width - 2 * Theme.gutter
    // As many columns as fit side by side; where only one does, the next
    // one looks in at the edge.
    readonly property int across: Math.max(1, Math.round((room + gap) / ((told ? 344 : 318) * by + gap)))
    readonly property real column: across > 1 ? (room - (across - 1) * gap) / across : Math.min(told ? 420 : 400, room - 48)

    implicitHeight: rowHeight * rows
    height: implicitHeight
    orientation: ListView.Horizontal
    leftMargin: Theme.gutter
    rightMargin: Theme.gutter
    spacing: gap
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: 1
    SnapRow { flick: chart; stride: chart.column + chart.gap; most: 4 }
    cacheBuffer: Theme.touch ? column : 600
    model: Math.ceil(items.length / rows)
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse
        orientation: Qt.Horizontal
        onWheel: (event) => chart.contentX = Math.max(chart.originX - chart.leftMargin, Math.min(chart.originX + chart.contentWidth + chart.rightMargin - chart.width, chart.contentX - event.angleDelta.x))
    }

    delegate: Column {
        id: threes
        required property int index
        width: chart.column
        Repeater {
            model: chart.rows
            TitleButton {
                id: entry
                required property int index
                readonly property int at: threes.index * chart.rows + index
                readonly property var one: chart.items[at] || null
                visible: !!one
                item: one || ({})
                width: threes.width
                height: chart.rowHeight
                radius: Theme.radiusLg
                picture: cover
                openTab: chart.openTab
                onOpened: (it, picture) => chart.opened(it, picture)
                Accessible.name: (at + 1) + ". " + (item.title || "")
                background: Rectangle {
                    visible: entry.hovered || entry.pressed
                    anchors.fill: parent
                    anchors.leftMargin: -6
                    anchors.topMargin: 2
                    anchors.bottomMargin: 2
                    radius: Theme.radiusLg
                    color: Theme.touch ? Theme.surface : Theme.surface2
                }
                contentItem: Item {
                    Cover {
                        id: cover
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.round((chart.told ? 74 : 56) * chart.by)
                        height: Math.round((chart.told ? 108 : 80) * chart.by)
                        radius: Theme.radiusMd
                        source: entry.item.cover || ""
                        referer: entry.referer
                        title: entry.item.title || ""
                        titleSize: 11
                        titleMargin: 6
                    }
                    Text {
                        id: place
                        anchors.left: cover.right
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.round(26 * chart.by)
                        horizontalAlignment: Text.AlignHCenter
                        text: entry.at + 1
                        color: entry.at < 3 ? Theme.text : Theme.textFaint
                        font.family: Theme.fontDisplay
                        font.pixelSize: Math.round(19 * Theme.textScale)
                        font.weight: Font.DemiBold
                    }
                    Column {
                        anchors.left: place.right
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        Text {
                            width: parent.width
                            text: entry.item.title || ""
                            textFormat: Text.PlainText
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Math.round(15 * Theme.textScale)
                            font.weight: Font.DemiBold
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            visible: text.length > 0
                            text: entry.one ? chart.lineFor(entry.item) : ""
                            textFormat: Text.PlainText
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            visible: chart.told && text.length > 0
                            text: chart.told ? Router.plainWords(entry.item.description, 180) : ""
                            textFormat: Text.PlainText
                            color: Theme.textFaint
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
