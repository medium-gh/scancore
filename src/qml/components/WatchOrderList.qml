import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A show's family in the order to watch it (WatchOrder), a row for each:
// where it stands, its cover, what it is and how far it is watched. A comic's
// or a novel's in the order to read it.
Column {
    id: list
    required property WatchOrder order
    property real sides: Theme.gutter
    // The title whose page this is was pressed.
    signal here()
    readonly property int digits: String(order.rows.length).length
    topPadding: Theme.compact ? 6 : 18

    TextMetrics { id: wide; text: "0".repeat(list.digits); font.family: Theme.fontSans; font.pixelSize: Math.round(15 * Theme.textScale); font.weight: Font.DemiBold; font.features: { "tnum": 1 } }

    Repeater {
        model: list.order.rows.length
        AbstractButton {
            id: row
            required property int index
            readonly property var it: list.order.rows[index] || ({})
            readonly property real part: it.done || !(it.at > 0) || !(it.all > 0) ? 0 : it.at / it.all
            width: list.width
            implicitHeight: Math.round(Math.max(88, 66 * Theme.textScale + 16))
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: it.place + ", " + (it.title || "") + ", " + about.text + (it.done ? ", " + (list.order.reading ? qsTranslate("UnitRow", "Read") : qsTranslate("EpisodeTile", "Watched")) : "")
            onClicked: it.open ? list.here() : list.order.open(it, cover)
            background: Rectangle {
                x: list.sides - 8
                width: parent.width - 2 * x
                height: parent.height
                radius: Theme.radiusLg
                color: row.it.open ? Theme.alpha(Theme.text, 0.08) : row.pressed ? Theme.alpha(Theme.text, 0.08)
                     : row.hovered && !App.mobile ? Theme.alpha(Theme.text, 0.045) : "transparent"
                border.width: row.visualFocus ? 2 : 0
                border.color: Theme.accent
            }
            contentItem: Item {
                Text {
                    id: place
                    x: list.sides
                    width: Math.ceil(wide.advanceWidth) + 1
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    text: row.it.place || ""
                    color: Theme.textFaint
                    font: wide.font
                }
                Cover {
                    id: cover
                    x: place.x + place.width + 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 50
                    height: 74
                    radius: Theme.radiusMd
                    source: row.it.coverSmall || row.it.cover || ""
                    title: source ? "" : row.it.title || ""
                    titleSize: 9
                    titleMargin: 4
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.radiusMd
                        color: "black"
                        opacity: row.it.done ? 0.5 : 0
                    }
                    Icon {
                        visible: row.it.done === true
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 6
                        name: "check"
                        size: 16
                        color: "white"
                    }
                    Rectangle {
                        visible: row.part > 0
                        x: 5
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 5
                        width: parent.width - 10
                        height: 3
                        radius: 1.5
                        color: Qt.rgba(1, 1, 1, 0.34)
                        Rectangle { width: Math.max(3, parent.width * Math.min(1, row.part)); height: 3; radius: 1.5; color: "white" }
                    }
                }
                Column {
                    anchors.left: cover.right
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: list.sides
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Text {
                        width: parent.width
                        opacity: row.it.done && !row.it.open ? 0.62 : 1
                        text: row.it.title || ""
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Math.round(15 * Theme.textScale)
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Row {
                        width: parent.width
                        Text {
                            id: next
                            visible: row.it.next === true
                            text: qsTranslate("NowPlayingPage", "Up next")
                            rightPadding: 8
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            font.weight: Font.DemiBold
                        }
                        Text {
                            id: about
                            width: parent.width - (next.visible ? next.width : 0)
                            text: list.order.facts(row.it)
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
    StateView {
        width: parent.width
        height: visible ? Math.max(240, needs) : 0
        task: list.order.rows.length || list.order.answer ? null : list.order.task
        onRetry: list.order.ask()
    }
}
