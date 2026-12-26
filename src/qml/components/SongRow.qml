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
    // (A list that has just lost it still draws the row once.)
    readonly property var item: song || ({})
    // The anime is said already (its own page lists its songs).
    property bool showAnime: true
    // Text colour (white over Now Playing's dark backdrop).
    property color ink: Theme.text
    // The one playing; over a picture, where the accent can be seen on it.
    readonly property color lit: Theme.retro ? Theme.tile : ink === Theme.text ? Theme.accent : PlayerLook.accent
    // Kept here to play offline, or on its way.
    readonly property string kept: { App.dependOn(KeptSongs.revision); return KeptSongs.stateOf(item.id || "") }
    readonly property bool isCurrent: MusicQueue.current !== null && MusicQueue.current.id === item.id
    // In a page's own rows of them: its cover, its name and who sings it;
    // the menu is a long press or a right click away.
    property bool plain: false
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
    Accessible.name: (item.title || "") + ", " + (item.artists || []).join(", ")
    onClicked: played()
    onPressAndHold: openMenu(width - 40, height / 2)
    TapHandler {
        acceptedButtons: Qt.RightButton
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onTapped: (point) => row.openMenu(point.position.x, point.position.y)
    }
    function openMenu(px, py) {
        const track = row.item
        const lists = track.source === ":soundcloud" ? MusicQueue.cloudLists.map((l, i) => ({
            text: l.name, icon: l.tracks.some(t => t.id === track.id) ? "check" : "plus",
            run: () => MusicQueue.toggleCloudTrack(i, track)
        })) : []
        menu.openAt(row, px, py, extraActions.concat([
            { text: qsTr("Play next"), icon: "skip-forward", run: () => MusicQueue.playNext(track) },
            { text: qsTr("Add to queue"), icon: "list", run: () => MusicQueue.addToQueue(track) },
            row.item.source === ":soundcloud"
                ? { text: qsTr("View on SoundCloud"), icon: "external-link", run: () => App.openUrl(track.permalink) }
                : Music.isSaved(row.item.id)
                ? { text: qsTr("Remove from library"), icon: "heart", run: () => Music.setSaved(row.item, false) }
                : { text: qsTr("Save to library"), icon: "heart", run: () => { Music.setSaved(row.item, true); Router.toast(qsTr("Saved to your library"), "success") } },
            track.source === ":soundcloud" ? null : { text: qsTr("Add to playlist"), icon: "list-music", run: () => Router.addToPlaylist([track]) },
            !KeptSongs.can(track) ? null : KeptSongs.stateOf(track.id) ? { text: qsTr("Remove download"), icon: "trash", run: () => KeptSongs.drop([track.id]) }
                : { text: qsTr("Download"), icon: "download", run: () => KeptSongs.keep([track]) },
            track.source === ":soundcloud" ? null : { text: qsTr("Watch the video"), icon: "tv", enabled: !!track.video || track.source === ":ytm", run: () => Router.openNowPlaying(track, true) },
            MusicQueue.appSources[track.source] ? { text: qsTr("Start radio"), icon: "radio", run: () => { MusicQueue.playList([track], 0); MusicQueue.radioFrom(track, true, true) } } : null,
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
        color: row.isCurrent && !Theme.retro && !row.plain ? Theme.alpha(row.lit, Theme.dark || row.lit !== Theme.accent ? 0.14 : 0.09)
             : row.hovered || (row.plain ? row.visualFocus : row.activeFocus) ? Theme.surface2 : "transparent"
    }
    contentItem: Item {
        Cover {
            id: art
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            visible: row.item.source !== ":soundcloud" || !App.settings.cloudNoArt
            width: visible ? 48 : 0
            height: 48
            radius: Theme.retro ? 0 : row.plain ? Theme.radiusMd : Theme.radiusSm
            source: visible ? row.item.cover || "" : ""
            readonly property bool initials: row.item.source === ":soundcloud" && (!source || failed)
            // Too small for a title: a note, where there is no picture.
            title: ""
            Icon {
                anchors.centerIn: parent
                visible: !art.initials && (!art.source || art.failed)
                name: "music"
                size: 18
                color: Theme.textFaint
            }
            Loader {
                anchors.fill: parent
                active: art.initials
                sourceComponent: Rectangle {
                    id: monogram
                    radius: art.radius
                    readonly property real hue: ((row.item.title || "A").charCodeAt(0) * 137 % 360) / 360
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.hsla(monogram.hue, 0.65, 0.48, 1) }
                        GradientStop { position: 1; color: Qt.hsla((monogram.hue + 0.15) % 1, 0.7, 0.23, 1) }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: (row.item.title || "").slice(0, 1).toUpperCase()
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
                visible: row.isCurrent && !row.plain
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
                                running: row.isCurrent && !row.plain && AudioPlayer.playing && !Motion.reduced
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
            anchors.leftMargin: row.plain ? 13 : 12
            anchors.right: row.plain && !more.visible ? (now.visible ? now.left : parent.right) : more.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            // Retro: Windows Phone's lists, the title larger and plain.
            Text {
                width: parent.width
                text: row.item.title || ""
                color: row.isCurrent ? row.lit : row.ink
                font.family: Theme.fontSans
                font.pixelSize: Theme.retro ? Theme.textLg : row.plain ? Math.round(15 * Theme.textScale) : Theme.textMd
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
            Icon {
                id: here
                visible: row.kept.length > 0
                anchors.verticalCenter: parent.verticalCenter
                name: row.kept === "kept" ? "circle-check" : "download"
                size: 13
                color: Theme.alpha(row.ink, 0.65)
                SequentialAnimation on opacity {
                    running: row.kept === "running" && here.visible && !Motion.reduced
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) here.opacity = 1
                    NumberAnimation { to: 0.3; duration: 600 }
                    NumberAnimation { to: 1; duration: 600 }
                }
            }
            Text {
                width: parent.width - (row.sourceName.length > 0 ? 12 : 0) - (here.visible ? 19 : 0)
                text: row.plain ? (row.item.artists || []).join(", ") || row.item.anime || row.item.album || "" : [row.sourceName, (row.item.artists || []).join(", "),
                       row.showAnime ? row.item.anime || row.item.album : "",
                       (row.item.label || "") + (row.item.episodes ? " · " + qsTr("Episodes %1").arg(row.item.episodes) : ""),
                       (row.item.local || row.item.source === ":ytm") && row.item.duration > 0 ? Math.floor(row.item.duration / 60) + ":" + String(Math.floor(row.item.duration % 60)).padStart(2, "0") : ""].filter(s => s).join(" · ")
                color: Theme.alpha(row.ink, 0.65)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
            }
        }
        // The one playing, where the row is plain.
        Icon {
            id: now
            visible: row.plain && row.isCurrent && !more.visible
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            name: "volume-2"
            size: 18
            color: Theme.text
            opacity: AudioPlayer.playing ? 1 : 0.5
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        }
        IconButton {
            id: more
            visible: !row.plain || row.hovered || row.visualFocus || activeFocus
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconName: "ellipsis"
            iconColor: Theme.alpha(row.ink, 0.65)
            tip: qsTr("More")
            onClicked: row.openMenu(more.x, more.y + more.height)
        }
    }
}
