import QtQuick
import Scancore

// Something new of a title that is followed: what came out and when. The
// row opens its page; the mark at its end goes on with it at once.
TitleButton {
    id: row
    property int coverWidth: 42
    property int coverHeight: 58
    // The mark as a button of its own (a phone's), else it is only a sign
    // until the pointer is on it.
    property bool roomy: Theme.touch
    readonly property string when: Number(item.at) > 0 ? App.relativeTime(item.at) : ""
    readonly property alias coverItem: cover
    readonly property alias words: words
    implicitHeight: Math.round(72 * Math.max(1, Theme.textScale))
    radius: Theme.radiusLg
    picture: cover
    onOpened: (it, picture) => { Library.markSeen(it.id); Router.openSeries(it, picture) }

    background: Rectangle {
        anchors.fill: parent
        anchors.leftMargin: Theme.touch ? 0 : -10
        anchors.rightMargin: Theme.touch ? 0 : -10
        radius: row.radius
        color: row.pressed || row.hovered ? Theme.surface2 : "transparent"
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Cover {
            id: cover
            anchors.verticalCenter: parent.verticalCenter
            width: row.coverWidth
            height: row.coverHeight
            radius: Math.round(9 * Theme.roundness)
            source: row.item.cover || ""
            referer: row.referer
        }
        Column {
            id: words
            anchors.left: cover.right
            anchors.leftMargin: 14
            anchors.right: go.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                width: parent.width
                text: row.item.title || ""
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Math.round(15 * Theme.textScale)
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: [Router.freshLine(row.item), row.when].filter(Boolean).join(" · ")
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        IconButton {
            id: go
            anchors.right: parent.right
            anchors.rightMargin: -12
            anchors.verticalCenter: parent.verticalCenter
            diameter: 44
            iconSize: 20
            iconName: row.item.media === "anime" ? "play-filled" : row.item.media === "novel" ? "book-text" : "book-open"
            iconColor: hovered || pressed || row.roomy ? Theme.text : Theme.textFaint
            tip: row.item.media === "anime" ? qsTranslate("ResumeCard", "Continue watching") : qsTranslate("ResumeCard", "Continue reading")
            onClicked: { Library.markSeen(row.item.id); Router.resume(row.item) }
        }
    }
}
