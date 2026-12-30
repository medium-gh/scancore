import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Where songs play: this device, or a speaker or TV on the same network,
// with its volume. Looks for them while it is open. For Now Playing, which
// is dark in every theme but Retro's.
Popup {
    id: sheet
    readonly property color ink: Theme.retro ? Theme.text : "#ffffff"
    readonly property color mark: Theme.retro ? Theme.accent : PlayerLook.accent
    readonly property bool away: AudioPlayer.device !== ""
    // The list only changes when there is another one: rows are not made
    // again each time the search says something.
    property var places: []
    property bool typing: false
    function refresh() {
        const now = Cast.speakers
        if (JSON.stringify(now) === JSON.stringify(places)) return
        if (now.length > places.length) typing = false
        places = now
    }
    function pick(device) {
        if (device.id === AudioPlayer.device) return
        AudioPlayer.playOn(device.id, device.name)
    }

    width: Math.min(340, (parent ? parent.width : 340) - 24)
    property EasedHeight grown: EasedHeight { of: sheet.implicitHeight; shown: sheet.visible }
    height: grown.height
    padding: 8
    // A press beside it only closes it.
    modal: true
    dim: false
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    transformOrigin: Popup.TopRight
    enter: Motion.popIn
    exit: Motion.popOut
    onAboutToShow: {
        typing = false
        refresh()
        Cast.search()
    }
    background: Rectangle {
        radius: Theme.retro ? 0 : 20
        color: Theme.retro ? Theme.surface : Qt.rgba(0.09, 0.09, 0.1, 0.97)
        border.width: 1
        border.color: Theme.retro ? Theme.borderStrong : Qt.rgba(1, 1, 1, 0.12)
    }
    Connections {
        target: Cast
        enabled: sheet.visible
        function onDevicesChanged() { sheet.refresh() }
    }

    component Place: AbstractButton {
        id: place
        property string iconName
        property bool current: false
        property bool waiting: false
        width: parent ? parent.width : 0
        height: 48
        hoverEnabled: !Theme.touch
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        background: Rectangle {
            radius: Theme.retro ? 0 : 14
            color: Theme.alpha(sheet.ink, place.pressed ? 0.12 : place.hovered || place.visualFocus ? 0.08 : 0)
            Behavior on color { ColorAnimation { duration: Motion.instant } }
        }
        contentItem: Item {
            Icon {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                name: place.iconName
                size: 18
                color: place.current ? sheet.mark : Theme.alpha(sheet.ink, 0.75)
            }
            Text {
                x: 44
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 44 - 40
                text: place.text
                color: sheet.ink
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: place.current ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
            }
            Icon {
                visible: place.current && !place.waiting
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                name: "check"
                size: 16
                color: sheet.mark
            }
            Spinner {
                visible: place.waiting
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                size: 16
                color: Theme.alpha(sheet.ink, 0.6)
            }
        }
    }

    contentItem: Flickable {
        implicitHeight: Math.min(list.implicitHeight, (sheet.parent ? sheet.parent.height : 480) - sheet.y - 24)
        contentHeight: list.implicitHeight
        clip: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: list
            width: parent.width
            spacing: 2
            Item {
                width: parent.width
                height: 28
                Text {
                    x: 12
                    y: 5
                    text: qsTr("Play on")
                    color: Theme.alpha(sheet.ink, 0.55)
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    font.weight: Font.DemiBold
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 0.8
                }
                Spinner {
                    visible: Cast.searching
                    anchors.right: parent.right
                    anchors.rightMargin: 15
                    y: 6
                    size: 14
                    color: Theme.alpha(sheet.ink, 0.55)
                }
            }
            Place {
                iconName: Theme.touch ? "smartphone" : "monitor"
                text: qsTr("This device")
                current: !sheet.away
                onClicked: { AudioPlayer.playOn(""); sheet.close() }
            }
            Repeater {
                model: sheet.places
                Place {
                    required property var modelData
                    iconName: !modelData.screen ? "speaker" : modelData.kind === "chromecast" ? "cast" : "tv"
                    text: modelData.name
                    current: AudioPlayer.device === modelData.id
                    waiting: current && (Cast.state === "connecting" || AudioPlayer.loading)
                    onClicked: sheet.pick(modelData)
                }
            }
            // How loud it is there. One that does not say only takes louder
            // and quieter.
            Item {
                visible: sheet.away && Cast.active
                width: parent.width
                height: 48
                Icon { x: 12; anchors.verticalCenter: parent.verticalCenter; name: "volume-2"; size: 18; color: Theme.alpha(sheet.ink, 0.75) }
                ScSlider {
                    id: loud
                    fill: sheet.mark
                    track: Theme.alpha(sheet.ink, 0.22)
                    visible: Cast.volume >= 0
                    x: 44
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 44 - (control.visible ? 52 : 14)
                    from: 0
                    to: 100
                    value: pressed ? value : Math.max(0, Cast.volume)
                    onMoved: Cast.volume = value
                    Accessible.name: qsTr("Volume")
                }
                Row {
                    visible: Cast.volume < 0
                    anchors.right: parent.right
                    anchors.rightMargin: control.visible ? 48 : 4
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    IconButton { iconName: "minus"; iconColor: sheet.ink; diameter: 40; tip: qsTr("Quieter"); onClicked: Cast.stepVolume(-1) }
                    IconButton { iconName: "plus"; iconColor: sheet.ink; diameter: 40; tip: qsTr("Louder"); onClicked: Cast.stepVolume(1) }
                }
                IconButton {
                    id: control
                    visible: Cast.device.remote > 0
                    anchors.right: parent.right
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "remote"
                    iconColor: sheet.ink
                    diameter: 40
                    tip: qsTranslate("TvRemoteSheet", "TV remote")
                    onClicked: { sheet.close(); Router.openTvRemote(Cast.device) }
                }
            }
            Text {
                visible: sheet.places.length === 0 && !Cast.searching
                x: 12
                width: parent.width - 24
                height: 40
                verticalAlignment: Text.AlignVCenter
                text: qsTr("No speakers or TVs found")
                color: Theme.alpha(sheet.ink, 0.55)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
            // Some networks hide them: asked at its address.
            Place {
                visible: !sheet.typing
                iconName: "plus"
                text: qsTr("By IP address")
                onClicked: { sheet.typing = true; address.clear(); address.forceActiveFocus() }
            }
            Item {
                visible: sheet.typing
                width: parent.width
                height: 48
                ScTextField {
                    id: address
                    x: 4
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 8
                    height: 40
                    leftPadding: 14
                    rightPadding: 44
                    color: sheet.ink
                    placeholderText: "192.168.1.20"
                    placeholderTextColor: Theme.alpha(sheet.ink, 0.35)
                    selectionColor: Theme.alpha(Theme.accent, 0.35)
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    verticalAlignment: TextInput.AlignVCenter
                    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                    background: Rectangle {
                        radius: Theme.retro ? 0 : 20
                        color: Theme.alpha(sheet.ink, 0.08)
                        border.width: 1
                        border.color: Theme.alpha(sheet.ink, address.activeFocus ? 0.35 : 0.14)
                    }
                    onAccepted: if (text.trim().length) Cast.addByAddress(text.trim())
                }
                IconButton {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "arrow-right"
                    iconColor: sheet.ink
                    enabled: address.text.trim().length > 0
                    tip: qsTr("Add")
                    onClicked: Cast.addByAddress(address.text.trim())
                }
            }
            Text {
                visible: sheet.typing && Cast.probeError.length > 0
                x: 12
                width: parent.width - 24
                bottomPadding: 8
                text: Cast.probeError
                color: Theme.danger
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                wrapMode: Text.Wrap
            }
        }
    }
}
