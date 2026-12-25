import QtQuick
import Scancore

// Settings → Shows → Player buttons: which of the player's buttons there
// are, and in which order (VideoPrefs.buttons). Only what this device's
// player can show; a phone's middle ones keep their places.
SheetDialog {
    id: sheet
    heading: qsTr("Player buttons")
    gap: 4
    readonly property var names: ({
        back: [qsTranslate("NativePlayer", "Back 10 seconds"), "rotate-ccw"], ahead: [qsTranslate("NativePlayer", "Forward 10 seconds"), "rotate-cw"],
        prev: [qsTranslate("NativePlayer", "Previous episode"), "skip-back"], next: [qsTranslate("NativePlayer", "Next episode"), "skip-forward"],
        lock: [qsTranslate("NativePlayer", "Lock controls"), "lock-open"], volume: [qsTranslate("PlayOn", "Volume"), "volume-2"],
        speed: [qsTranslate("NativePlayer", "Speed"), "gauge"], subtitles: [qsTranslate("NativePlayer", "Subtitles"), "captions"],
        episodes: [qsTranslate("NativePlayer", "Episodes"), "list"], settings: [qsTranslate("NativePlayer", "Settings"), "settings"],
        pip: [qsTranslate("NativePlayer", "Picture in picture"), "picture-in-picture"], turn: [qsTranslate("NativePlayer", "Rotate the screen"), "rotate-cw-square"],
        full: [qsTranslate("NativePlayer", "Full screen"), "maximize"], download: [qsTranslate("PlayerTop", "Download this episode"), "download"],
        party: [qsTranslate("PlayerTop", "Watch together"), "users"], comments: [qsTranslate("PlayerTop", "Comments"), "message-circle"],
        cast: [qsTranslate("PlayerTop", "Cast to a TV"), "cast"] })
    readonly property var middle: ["prev", "back", "ahead", "next"]
    readonly property var elsewhere: App.mobile ? ["volume", "pip", "download"] : ["lock", "turn"]
    function shown(place) { return VideoPrefs.buttons(place).filter(k => elsewhere.indexOf(k) < 0 && !(App.mobile && middle.indexOf(k) >= 0)) }

    component Heading: Text {
        topPadding: 12
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textXs
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 1
    }
    component Line: Item {
        id: line
        property string key
        property string place: ""
        property var list: []
        readonly property int at: list.indexOf(key)
        readonly property var says: sheet.names[key]
        readonly property bool on: VideoPrefs.hasButton(key)
        width: parent ? parent.width : 300
        height: 48
        Icon {
            anchors.verticalCenter: parent.verticalCenter
            name: line.says[1]
            size: 20
            color: Theme.textMuted
            opacity: line.on ? 1 : 0.45
        }
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 36
            anchors.right: tools.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: line.says[0]
            elide: Text.ElideRight
            color: Theme.text
            opacity: line.on ? 1 : 0.45
            font.family: Theme.fontSans
            font.pixelSize: Math.round(15 * Theme.textScale)
        }
        Row {
            id: tools
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            IconButton { visible: line.list.length > 1; iconName: "chevron-up"; tip: qsTranslate("LibrarySettings", "Move up"); enabled: line.at > 0; opacity: enabled ? 1 : 0.35; onClicked: VideoPrefs.moveButton(line.place, line.key, line.list[line.at - 1]) }
            IconButton { visible: line.list.length > 1; iconName: "chevron-down"; tip: qsTranslate("LibrarySettings", "Move down"); enabled: line.at < line.list.length - 1; opacity: enabled ? 1 : 0.35; onClicked: VideoPrefs.moveButton(line.place, line.key, line.list[line.at + 1]) }
            Item { width: 6; height: 1 }
            Toggle {
                anchors.verticalCenter: parent.verticalCenter
                // The way to everything else stays.
                visible: line.key !== "settings"
                checked: line.on
                Accessible.name: line.says[0]
                onToggled: VideoPrefs.setButton(line.key, checked)
            }
            Item { visible: line.key === "settings"; width: 40; height: 1 }
        }
    }

    Repeater {
        model: App.mobile ? sheet.middle : []
        Line { required property string modelData; key: modelData }
    }
    Repeater {
        model: ["top", "left", "right"]
        Column {
            id: part
            required property string modelData
            // (As one text: the rows stay the same ones while others move.)
            readonly property string keys: sheet.shown(modelData).join()
            readonly property var list: keys ? keys.split(",") : []
            width: parent ? parent.width : 300
            visible: list.length > 0
            Heading { text: ({ top: qsTranslate("InterfaceSettings", "Top"), left: qsTranslate("ReadingSettings", "Left"), right: qsTranslate("ReadingSettings", "Right") })[part.modelData] }
            Repeater {
                model: part.list
                Line { required property string modelData; key: modelData; place: part.modelData; list: part.list }
            }
        }
    }
    actions: ScButton {
        visible: VideoPrefs.buttonsChanged
        text: qsTranslate("SoundSheet", "Reset")
        variant: "ghost"
        onClicked: App.setSetting("playerButtons", ({}))
    }
}
