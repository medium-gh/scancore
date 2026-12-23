import QtQuick
import Scancore

// What a friend did in a day: who and when, and under it a card for each
// title in a row, with a heart to leave on it.
Item {
    id: day
    property var person: ({})
    property string at
    // [{item, what, last}]: the title, what was done, and the newest of the
    // events it stands for (the one a heart goes on).
    property var did: []
    signal hearted(var event, bool on)
    signal opened(var item, var cover)
    readonly property real by: Math.max(1, Theme.textScale)
    implicitHeight: 10 + who.height + 8 + cards.height + 10

    PersonRow {
        id: who
        y: 10
        x: Theme.gutter
        width: Math.min(implicitContent, parent.width - 2 * x)
        readonly property real implicitContent: 30 + 10 + name.implicitWidth + 7 + when.implicitWidth + 4
        height: Math.round(36 * day.by)
        implicitHeight: height
        person: day.person
        contentItem: Item {
            ProfileAvatar {
                id: face
                anchors.verticalCenter: parent.verticalCenter
                width: 30
                height: 30
                url: day.person.avatarUrl || ""
                name: Social.nameOf(day.person)
            }
            Text {
                id: name
                anchors.left: face.right
                anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, parent.width - 40 - when.implicitWidth - 7)
                text: Social.nameOf(day.person)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Math.round(15 * Theme.textScale)
                font.weight: Font.DemiBold
            }
            Text {
                id: when
                anchors.left: name.right
                anchors.leftMargin: 8
                anchors.baseline: name.baseline
                text: day.at
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
        }
    }
    ListView {
        id: cards
        y: 10 + who.height + 8
        width: parent.width
        height: Math.round(72 * day.by)
        orientation: ListView.Horizontal
        leftMargin: Theme.gutter + 40
        rightMargin: Theme.gutter
        spacing: 10
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        interactive: contentWidth + leftMargin + rightMargin > width
        model: day.did
        delegate: TitleButton {
            id: card
            required property var modelData
            readonly property bool hearts: modelData.last?.hearts !== undefined
            item: modelData.item
            width: hearts ? 248 : 212
            height: ListView.view.height
            radius: Math.round(14 * Theme.roundness)
            picture: art
            hasMenu: false
            Accessible.name: [modelData.item.title, modelData.what].join(", ")
            onOpened: (item, cover) => day.opened(item, cover)
            background: Rectangle {
                radius: card.radius
                color: Theme.glass ? "transparent" : card.hovered || card.pressed ? Theme.surface2 : Theme.surface
                GlassCard { radius: parent.radius; hovered: card.hovered }
                Behavior on color { ColorAnimation { duration: Motion.fast } }
            }
            contentItem: Item {
                Cover {
                    id: art
                    x: 7
                    anchors.verticalCenter: parent.verticalCenter
                    width: 42
                    height: Math.min(58, parent.height - 14)
                    radius: Math.round(9 * Theme.roundness)
                    source: card.modelData.item.cover || ""
                    referer: card.referer
                    title: card.modelData.item.title || ""
                    titleSize: 9
                    titleMargin: 5
                }
                Column {
                    anchors.left: art.right
                    anchors.leftMargin: 12
                    anchors.right: like.visible ? like.left : parent.right
                    anchors.rightMargin: like.visible ? 2 : 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Text {
                        width: parent.width
                        text: card.modelData.item.title || ""
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.DemiBold
                        lineHeight: 0.98
                    }
                    Text {
                        width: parent.width
                        text: card.modelData.what
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                }
                HeartWord {
                    id: like
                    visible: card.hearts
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    on: card.modelData.last?.hearted === true
                    count: card.modelData.last?.hearts || 0
                    onTurned: on => day.hearted(card.modelData.last, on)
                }
            }
        }
    }
}
