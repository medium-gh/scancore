import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The novel read last, as a book lying open: its cover, where it was left
// and how much of that chapter there is, and the two ways on: to read it,
// or to have it read.
TitleButton {
    id: book
    signal goOn()
    signal listen()

    readonly property real by: Math.max(1, Theme.textScale)
    readonly property real part: item.completed ? 1 : Math.max(0, Math.min(1, Number(item.percent) || 0))
    readonly property string rest: Router.leftOf(item)

    implicitHeight: Math.round(156 * by) + 28
    radius: Theme.radiusXl
    picture: cover
    background: Rectangle {
        radius: book.radius
        color: Theme.glass ? "transparent" : book.hovered || book.pressed ? Theme.surface2 : Theme.surface
        GlassCard { radius: parent.radius; hovered: book.hovered || book.pressed }
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Cover {
            id: cover
            x: 14
            y: 14
            width: Math.round(height / 1.5)
            height: parent.height - 28
            radius: Theme.radiusCover
            source: book.item.cover || ""
            referer: book.referer
            title: book.item.title || ""
        }
        Column {
            anchors.left: cover.right
            anchors.leftMargin: 16
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.top: cover.top
            spacing: 5
            Text {
                width: parent.width
                text: book.item.title || ""
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Math.round(18 * Theme.textScale)
                font.weight: Font.DemiBold
                lineHeightMode: Text.FixedHeight
                lineHeight: Math.round(22 * Theme.textScale)
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: [Router.unitShort(book.item), book.rest].filter(Boolean).join(" · ")
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                elide: Text.ElideRight
            }
            Item {
                width: parent.width
                height: 10
                visible: book.part > 0
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    height: 3
                    radius: Math.min(1.5, Theme.pill(height))
                    color: Theme.surface3
                    Rectangle {
                        width: Math.round(parent.width * book.part)
                        height: parent.height
                        radius: parent.radius
                        color: Theme.accent
                    }
                }
            }
        }
        Row {
            anchors.left: cover.right
            anchors.leftMargin: 16
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.bottom: cover.bottom
            spacing: 8
            AbstractButton {
                id: on
                width: parent.width - (listenButton.visible ? listenButton.width + parent.spacing : 0)
                height: 46
                hoverEnabled: !Theme.touch
                focusPolicy: Qt.TabFocus
                Accessible.name: qsTr("Continue")
                onClicked: book.goOn()
                scale: pressed ? 0.97 : 1
                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                background: Rectangle {
                    radius: Theme.pill(height)
                    color: on.hovered ? Theme.mix(Theme.accent, Theme.base, 0.12) : Theme.accent
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Rectangle {
                        visible: on.visualFocus
                        anchors.fill: parent
                        anchors.margins: -4
                        radius: Theme.pill(height)
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.accent
                    }
                }
                contentItem: Item {
                    Row {
                        anchors.centerIn: parent
                        spacing: 9
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "book-text"; size: 18; color: Theme.accentInk }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Continue")
                            color: Theme.accentInk
                            font.family: Theme.fontSans
                            font.pixelSize: Math.round(15 * Theme.textScale)
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }
            RoundButton {
                id: listenButton
                visible: Speech.available
                diameter: 46
                iconSize: 19
                iconName: "volume-2"
                tip: qsTr("Listen")
                background: Rectangle {
                    radius: Theme.pill(height)
                    color: listenButton.hovered || listenButton.pressed ? Theme.borderStrong : Theme.surface3
                    border.width: listenButton.visualFocus ? 2 : 0
                    border.color: Theme.accent
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }
                onClicked: book.listen()
            }
        }
    }
}
