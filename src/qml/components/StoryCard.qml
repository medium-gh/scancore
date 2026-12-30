import QtQuick
import Scancore

// One "Continue the story" card on Home: an anime season you finished and
// where its comic or novel goes on, or a comic you caught up on whose novel
// goes further.
TitleButton {
    id: card
    property var entry: ({})
    signal open(var entry)

    readonly property bool fromAnime: entry.kind === "anime"
    readonly property string kind: {
        const type = String(entry.type || "")
        if (type === "Manhwa") return qsTr("Manhwa")
        if (type === "Manhua") return qsTr("Manhua")
        if (type === "Manga") return qsTr("Manga")
        return entry.media === "novel" ? qsTr("Novel") : qsTr("Comic")
    }
    readonly property string where: entry.volume > 0 ? qsTr("volume %1").arg(entry.volume) : qsTr("chapter %1").arg(Number(entry.chapter))

    item: entry
    hasMenu: false
    width: Theme.compact ? 344 : 400
    height: Math.round(156 * Math.max(1, Theme.textScale))
    radius: Math.round(18 * Theme.roundness)
    picture: cover
    onOpened: open(entry)
    scale: Motion.pulseScale(pressed, 0.985)
    Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
    background: Rectangle {
        radius: card.radius
        color: Theme.glass ? "transparent" : card.hovered || card.pressed ? Theme.surface2 : Theme.surface
        GlassCard { radius: parent.radius; hovered: card.hovered || card.pressed }
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Cover {
            id: cover
            width: Math.round(height / 1.5)
            height: parent.height
            radius: card.radius
            square: Qt.vector4d(0, 1, 1, 0)
            source: card.entry.cover || ""
            referer: card.referer
        }
        Item {
            anchors.left: cover.right
            anchors.leftMargin: 16
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.top: parent.top
            anchors.topMargin: 14
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 14
            Column {
                width: parent.width
                spacing: 4
                Text {
                    width: parent.width - 28
                    text: card.fromAnime ? qsTr("You finished %1").arg(card.entry.animeTitle) : qsTr("Caught up on %1").arg(card.entry.comicTitle)
                    textFormat: Text.PlainText
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    text: card.entry.title || ""
                    textFormat: Text.PlainText
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Math.round(18 * Theme.textScale)
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    text: card.fromAnime ? qsTr("%1 continues from %2").arg(card.kind).arg(card.where) : qsTr("Its novel goes further")
                    textFormat: Text.PlainText
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }
            Row {
                anchors.bottom: parent.bottom
                spacing: 5
                Text {
                    id: go
                    text: card.fromAnime && card.entry.done > 0 ? qsTr("You are at chapter %1").arg(card.entry.done) : qsTr("Start reading")
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                }
                Icon {
                    anchors.verticalCenter: go.verticalCenter
                    name: "chevron-right"
                    size: 16
                    color: Theme.text
                }
            }
        }
        IconButton {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: 2
            diameter: 40
            iconSize: 16
            iconName: "x"
            tip: qsTr("Not now")
            onClicked: Story.dismiss(card.entry.key)
        }
    }
}
