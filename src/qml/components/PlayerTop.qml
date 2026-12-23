import QtQuick
import Scancore

// The top of SCANCORE's own player: the way out, what is playing, and what
// belongs to the page rather than the video. It comes and goes with the
// rest of the controls (NativePlayer.chrome).
Item {
    id: top
    required property var watch
    property real chrome: 1
    // Clear of a phone's round corners in full screen.
    readonly property bool desk: !watch.phone
    readonly property bool small: watch.phone && !watch.landscape
    readonly property real edge: watch.immersed ? 22 : desk ? 14 : 4
    readonly property bool hovered: hover.hovered
    height: small ? 48 : desk ? 68 : 64

    PlayerShade {
        width: parent.width
        height: parent.height * (top.small ? 1.5 : 1.9)
        upper: true
        depth: 0.72
        opacity: top.chrome
    }
    HoverHandler { id: hover }

    Item {
        anchors.fill: parent
        opacity: top.chrome
        transform: Translate { y: (top.chrome - 1) * 10 }

        PlayerButton {
            id: closeButton
            x: top.edge
            anchors.verticalCenter: parent.verticalCenter
            diameter: 44
            iconSize: 22
            iconName: "arrow-left"
            tip: top.desk ? qsTr("Close player (Esc)") : qsTr("Close player")
            onClicked: top.watch.exit()
        }
        Column {
            // (Held upright, both stand under the picture.)
            visible: !top.small
            anchors.left: closeButton.right
            anchors.leftMargin: 6
            anchors.right: actions.left
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text {
                width: parent.width
                text: top.watch.film ? top.watch.media.title || "" : top.watch.episodeName || top.watch.episodeLine
                color: PlayerLook.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd + 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: {
                    const w = top.watch
                    const parts = w.film ? [] : [w.media.title || "", w.episodeName ? qsTr("Episode ") + (w.episode.episode ?? w.episode.number ?? "") : ""]
                    if (w.offline) parts.push(qsTr("Downloaded"))
                    if (App.settings.incognito === true) parts.push(qsTr("Incognito"))
                    return parts.filter(Boolean).join("  ·  ")
                }
                color: PlayerLook.dim
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        Row {
            id: actions
            anchors.right: parent.right
            anchors.rightMargin: top.edge
            anchors.verticalCenter: parent.verticalCenter
            spacing: top.desk ? 4 : 2
            readonly property int size: top.desk ? 38 : 44
            // Where it plays from: a computer has the room to say.
            PlayerChip {
                visible: top.desk && text.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Math.max(120, top.width * 0.26))
                more: true
                text: (top.watch.streams.find(s => top.watch.isCurrent(s)) || { quality: "" }).quality || top.watch.provider.sourceLabel || ""
                onClicked: top.watch.openPanel(top.watch.streams.length > 1 ? "server" : top.watch.sourceChips.length > 1 ? "source" : "")
            }
            Item { visible: top.desk; width: 6; height: 1 }
            PlayerButton {
                visible: top.desk && !top.watch.offline && !!top.watch.provider.source && Anime.nativePlayerAvailable
                diameter: actions.size
                iconName: !top.watch.downloadJob ? "download" : top.watch.downloadJob.status === "done" ? "check" : "loader-circle"
                enabled: !top.watch.downloadJob && top.watch.currentUrl.length > 0
                tip: top.watch.downloadJob ? qsTr("Downloading…") : qsTr("Download this episode")
                onClicked: top.watch.downloadEpisode()
            }
            PlayerButton {
                visible: !!top.watch.media.anilistId && (top.desk || Party.active)
                diameter: actions.size
                iconName: "users"
                iconColor: Party.active ? PlayerLook.accent : PlayerLook.text
                active: Party.active
                tip: Party.active ? qsTr("Watch party (%1)").arg(Party.code) : qsTr("Watch together")
                onClicked: top.watch.openParty()
                Rectangle {
                    visible: Party.unread > 0
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 6
                    width: 8
                    height: 8
                    radius: 4
                    color: PlayerLook.accent
                }
            }
            PlayerButton {
                visible: !!top.watch.media.anilistId && !top.small
                diameter: actions.size
                iconName: "message-circle"
                tip: qsTr("Comments")
                onClicked: top.watch.openComments()
            }
            PlayerButton {
                visible: top.watch.currentUrl.length > 0 || top.watch.casting
                diameter: actions.size
                iconName: "cast"
                iconColor: top.watch.casting ? PlayerLook.accent : PlayerLook.text
                active: top.watch.casting
                tip: top.watch.casting ? qsTr("Stop casting") : qsTr("Cast to a TV")
                onClicked: top.watch.pressCast()
            }
        }
    }
}
