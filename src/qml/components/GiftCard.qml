import QtQuick
import Scancore

// A title a friend sent: its cover and name, their note, and who it is from.
TitleButton {
    id: card
    property var gift: ({})
    signal removed()
    item: gift.item || ({})
    radius: Math.round(18 * Theme.roundness)
    picture: art
    hasMenu: true
    menuFor: (item, anchor, x, y) => menu.openAt(anchor, x, y, [
        { text: qsTr("Open"), icon: "arrow-up", run: () => card.opened(card.item, art) },
        { text: Social.nameOf(card.gift.from), icon: "user", run: () => Router.openProfile(card.gift.from.username) },
        null, { text: qsTr("Remove"), icon: "trash", danger: true, run: () => card.removed() }])
    implicitWidth: 320
    implicitHeight: Math.round(112 * Math.max(1, Theme.textScale))
    Accessible.name: [item.title, qsTr("from %1").arg(Social.nameOf(gift.from)), gift.note].filter(Boolean).join(", ")
    ActionMenu { id: menu }
    background: Rectangle {
        radius: card.radius
        color: Theme.glass ? "transparent" : card.hovered || card.pressed ? Theme.surface2 : Theme.surface
        GlassCard { radius: parent.radius; hovered: card.hovered }
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Cover {
            id: art
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 60
            height: Math.min(88, parent.height - 24)
            radius: Math.round(10 * Theme.roundness)
            source: card.item.cover || ""
            referer: card.referer
            title: card.item.title || ""
            titleSize: 10
            titleMargin: 6
        }
        Item {
            anchors.left: art.right
            anchors.leftMargin: 14
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.top: art.top
            anchors.bottom: art.bottom
            Text {
                id: name
                width: parent.width - 24
                text: card.item.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: note.visible ? 1 : 2
                wrapMode: Text.Wrap
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Math.round(15 * Theme.textScale)
                font.weight: Font.DemiBold
            }
            Text {
                id: note
                y: name.height + 2
                visible: text.length > 0
                width: parent.width
                text: card.gift.note || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.Wrap
                color: Theme.mix(Theme.text, Theme.textMuted, 0.4)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
            Row {
                anchors.bottom: parent.bottom
                width: parent.width
                spacing: 7
                ProfileAvatar { id: face; width: 20; height: 20; url: card.gift.from?.avatarUrl || ""; name: Social.nameOf(card.gift.from) }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width - face.width - when.width - 2 * parent.spacing)
                    text: Social.nameOf(card.gift.from)
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.Medium
                }
                Text { id: when; anchors.verticalCenter: parent.verticalCenter; text: Social.ago(card.gift.at); color: Theme.textFaint; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
            }
        }
        IconButton {
            anchors.right: parent.right
            anchors.rightMargin: 4
            y: 4
            diameter: 32
            iconName: "x"
            iconSize: 15
            iconColor: Theme.textFaint
            tip: qsTr("Remove")
            onClicked: card.removed()
        }
        Rectangle {
            visible: card.gift.seen === false
            anchors.left: art.left
            anchors.top: art.top
            anchors.margins: -4
            width: 12
            height: 12
            radius: 6
            color: Theme.accent
            border.width: 2
            border.color: Theme.glass ? "transparent" : Theme.surface
        }
    }
}
