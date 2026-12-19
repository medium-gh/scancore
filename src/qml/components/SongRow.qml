import QtQuick
import QtQuick.Controls.Basic
import Scancore

// One song in a list: its cover, title, who sings it and where it is from
// (an anime's OP1, say). Tapping plays it (the list it is in becomes the
// queue); the menu plays it next, queues it or opens its video. The one
// playing shows moving bars.
AbstractButton {
    id: row
    property var song: ({})
    // The anime is said already (its own page lists its songs).
    property bool showAnime: true
    // Text colour (white over Now Playing's dark backdrop).
    property color ink: Theme.text
    readonly property bool isCurrent: MusicQueue.current !== null && MusicQueue.current.id === song.id
    signal played()
    property var extraActions: []
    // Where it is from, as a dot and a name after the artists (lists that
    // mix sources).
    property color sourceColor: "transparent"
    property string sourceName: ""

    implicitHeight: 64
    // A finger leaves "hovered" set after it lifts.
    hoverEnabled: !Theme.touch
    focusPolicy: Qt.TabFocus
    Accessible.name: (song.title || "") + ", " + (song.artists || []).join(", ")
    onClicked: played()
    onPressAndHold: openMenu(width - 40, height / 2)
    TapHandler {
        acceptedButtons: Qt.RightButton
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onTapped: (point) => row.openMenu(point.position.x, point.position.y)
    }
    function openMenu(px, py) {
        const track = row.song
        const lists = track.source === ":soundcloud" ? MusicQueue.cloudLists.map((l, i) => ({
            text: l.name, icon: l.tracks.some(t => t.id === track.id) ? "check" : "plus",
            run: () => MusicQueue.toggleCloudTrack(i, track)
        })) : []
        menu.openAt(row, px, py, extraActions.concat([
            { text: qsTr("Play next"), icon: "skip-forward", run: () => MusicQueue.playNext(track) },
            { text: qsTr("Add to queue"), icon: "list", run: () => MusicQueue.addToQueue(track) },
            row.song.source === ":soundcloud"
                ? { text: qsTr("View on SoundCloud"), icon: "external-link", run: () => App.openUrl(track.permalink) }
                : Music.isSaved(row.song.id)
                ? { text: qsTr("Remove from library"), icon: "heart", run: () => Music.setSaved(row.song, false) }
                : { text: qsTr("Save to library"), icon: "heart", run: () => { Music.setSaved(row.song, true); Router.toast(qsTr("Saved to your library"), "success") } },
            track.source === ":soundcloud" || track.source === ":ytm" ? null : { text: qsTr("Watch the video"), icon: "tv", enabled: !!track.video, run: () => Router.openNowPlaying(track, true) },
            MusicQueue.appSources[track.source] ? { text: qsTr("Start radio"), icon: "radio", run: () => { MusicQueue.playList([track], 0); MusicQueue.radioFrom(track, true) } } : null,
            { text: qsTr("Play from another source"), icon: "arrow-right-left", run: () => { MusicQueue.askFrom = true; Router.openNowPlaying(track) } }
        ], lists, track.source === ":ytm" ? ytmLinks(track) : []))
    }
    // YouTube Music: the way to its artists and album.
    function ytmLinks(track) {
        const out = (track.artistLinks || []).filter(a => a.id).slice(0, 3).map(a => ({
            text: qsTr("Go to %1").arg(a.name), icon: "user-round",
            run: () => Router.openMusicItem({ kind: "artist", title: a.name, source: ":ytm", raw: { browseId: a.id, kind: "artist" } })
        }))
        if (track.albumId)
            out.push({ text: qsTr("Go to album"), icon: "square-library",
                       run: () => Router.openMusicItem({ kind: "album", title: track.album || "", cover: track.cover || "", source: ":ytm", raw: { browseId: track.albumId, kind: "album" } }) })
        return out
    }
    ActionMenu { id: menu }

    background: Rectangle {
        radius: Theme.retro ? 0 : Theme.radiusMd
        color: row.isCurrent && !Theme.retro ? Theme.alpha(Theme.accent, Theme.dark ? 0.14 : 0.09)
             : row.hovered || row.activeFocus ? Theme.surface2 : "transparent"
    }
    contentItem: Item {
        Cover {
            id: art
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            visible: row.song.source !== ":soundcloud" || !App.settings.cloudNoArt
            width: visible ? 48 : 0
            height: 48
            radius: Theme.retro ? 0 : Theme.radiusSm
            source: visible ? row.song.cover || "" : ""
            readonly property bool initials: row.song.source === ":soundcloud" && (!source || failed)
            title: initials ? "" : row.song.anime || row.song.title || ""
            Loader {
                anchors.fill: parent
                active: art.initials
                sourceComponent: Rectangle {
                    id: monogram
                    radius: art.radius
                    readonly property real hue: ((row.song.title || "A").charCodeAt(0) * 137 % 360) / 360
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.hsla(monogram.hue, 0.65, 0.48, 1) }
                        GradientStop { position: 1; color: Qt.hsla((monogram.hue + 0.15) % 1, 0.7, 0.23, 1) }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: (row.song.title || "").slice(0, 1).toUpperCase()
                        font.family: Theme.fontDisplay
                        font.weight: Font.Black
                        font.pixelSize: 24
                        color: "white"
                    }
                }
            }
            // The one playing: three bars over its cover.
            Rectangle {
                anchors.fill: parent
                visible: row.isCurrent
                radius: parent.radius
                color: Qt.rgba(0, 0, 0, 0.45)
                Row {
                    anchors.centerIn: parent
                    spacing: 3
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            width: 4
                            radius: 2
                            color: "#ffffff"
                            anchors.bottom: parent.bottom
                            height: 6
                            SequentialAnimation on height {
                                running: row.isCurrent && AudioPlayer.playing && !Motion.reduced
                                loops: Animation.Infinite
                                NumberAnimation { to: [16, 10, 18][index]; duration: 260 + index * 70 }
                                NumberAnimation { to: 6; duration: 260 + index * 70 }
                            }
                        }
                    }
                }
            }
        }
        Column {
            anchors.left: art.right
            anchors.leftMargin: 12
            anchors.right: more.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            // Retro: Windows Phone's lists, the title larger and plain.
            Text {
                width: parent.width
                text: row.song.title || ""
                color: row.isCurrent ? (Theme.retro ? Theme.tile : Theme.accent) : row.ink
                font.family: Theme.fontSans
                font.pixelSize: Theme.retro ? Theme.textLg : Theme.textMd
                font.weight: Theme.retro ? Font.Normal : Font.DemiBold
                elide: Text.ElideRight
            }
            Row {
                width: parent.width
                spacing: 6
                Rectangle {
                    visible: row.sourceName.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: 6; height: 6; radius: 3
                    color: row.sourceColor
                }
            Text {
                width: parent.width - (row.sourceName.length > 0 ? 12 : 0)
                text: [row.sourceName, (row.song.artists || []).join(", "),
                       row.showAnime ? row.song.anime || row.song.album : "",
                       (row.song.label || "") + (row.song.episodes ? " · " + qsTr("Episodes %1").arg(row.song.episodes) : ""),
                       (row.song.local || row.song.source === ":ytm") && row.song.duration > 0 ? Math.floor(row.song.duration / 60) + ":" + String(Math.floor(row.song.duration % 60)).padStart(2, "0") : ""].filter(s => s).join(" · ")
                color: Theme.alpha(row.ink, 0.65)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
            }
        }
        IconButton {
            id: more
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconName: "ellipsis"
            tip: qsTr("More")
            onClicked: row.openMenu(more.x, more.y + more.height)
        }
    }
}
