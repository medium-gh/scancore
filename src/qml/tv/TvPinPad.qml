import QtQuick
import Scancore

// A profile's PIN on the TV: the profile and four cells on the left, a
// keypad on the right. The remote's own number keys type too.
//   "unlock": the profile's PIN (check(pin) says if it is right)
//   "choose": a new PIN, typed twice
//   "manage": a PIN of a profile that sees everything
TvStage {
    id: pad
    anchors.fill: parent

    property var profile: ({})
    property string mode: "unlock"
    // (pin) => bool
    property var check: null
    property string pin: ""
    property string first: ""
    property bool wrong: false
    property int current: 4

    signal accepted(string pin)
    signal cancelled()

    readonly property var labels: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "back"]

    function open(p, m, checkFn) {
        profile = p || ({})
        mode = m || "unlock"
        check = checkFn || null
        pin = ""
        first = ""
        wrong = false
        current = 4
        enter(0)
        Qt.callLater(() => focusKey(4))
    }
    function focusKey(i) {
        if (i < 0 || i >= 12 || labels[i] === "") return
        current = i
        const k = keys.itemAt(i)
        if (k) k.forceActiveFocus()
    }
    function type(d) {
        if (pin.length >= 4) return
        wrong = false
        pin += d
        if (pin.length === 4) done.restart()
    }
    function erase() {
        wrong = false
        pin = pin.slice(0, -1)
    }
    // Once the fourth dot has shown.
    Timer {
        id: done
        interval: Tv.ms(180)
        onTriggered: {
            if (pad.mode === "choose") {
                if (!pad.first) { pad.first = pad.pin; pad.pin = ""; return }
                if (pad.first === pad.pin) { pad.accepted(pad.pin); return }
                pad.first = ""
                pad.fail()
                return
            }
            if (!pad.check || pad.check(pad.pin)) pad.accepted(pad.pin)
            else pad.fail()
        }
    }
    function fail() {
        wrong = true
        shake.restart()
        clear.restart()
    }
    Timer { id: clear; interval: Tv.ms(650); onTriggered: pad.pin = "" }

    Keys.onPressed: (event) => {
        const k = event.key
        if (k >= Qt.Key_0 && k <= Qt.Key_9) { type(String(k - Qt.Key_0)); event.accepted = true; return }
        const col = current % 3, rowAt = Math.floor(current / 3)
        let next = -1
        switch (k) {
        case Qt.Key_Left: next = col > 0 ? current - 1 : -1; break
        case Qt.Key_Right: next = col < 2 ? current + 1 : -1; break
        case Qt.Key_Up: next = rowAt > 0 ? current - 3 : -1; break
        case Qt.Key_Down: next = rowAt < 3 ? current + 3 : -1; break
        case Qt.Key_Backspace: case Qt.Key_Delete: erase(); event.accepted = true; return
        case Qt.Key_Escape: case Qt.Key_Back: cancelled(); event.accepted = true; return
        default: return
        }
        event.accepted = true
        // Over the empty key: one further.
        if (next >= 0 && labels[next] === "") next += (k === Qt.Key_Left ? -1 : k === Qt.Key_Right ? 1 : 0)
        if (next === 9) next = k === Qt.Key_Down ? 10 : 6
        if (next >= 0) focusKey(next)
    }

    TvButton {
        x: 96
        y: 64
        icon: "arrow-left"
        onActivated: pad.cancelled()
        activeFocusOnTab: false
        opacity: pad.rise(0)
    }

    Column {
        id: left
        x: 340
        anchors.verticalCenter: parent.verticalCenter
        width: 640
        opacity: pad.rise(0)
        transform: Translate { y: pad.lift(0) }

        TvAvatar {
            size: 120
            profile: pad.mode === "manage" ? ({ name: "?", color: Tv.surface3 }) : pad.profile
            visible: pad.mode !== "manage"
        }
        Item { width: 1; height: pad.mode !== "manage" ? 40 : 0 }
        Text {
            text: (pad.mode === "unlock" ? qsTr("%1’s profile is locked").arg(pad.profile.name || qsTr("Main"))
                  : pad.mode === "choose" ? qsTr("Profile lock") : qsTr("Profiles")).toUpperCase()
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 18
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: 18 * 0.14
        }
        Item { width: 1; height: 14 }
        Text {
            text: pad.mode === "choose" ? (pad.first ? qsTr("Enter it again") : qsTr("Choose a PIN"))
                : pad.mode === "manage" ? qsTr("Enter a parent PIN") : qsTr("Enter PIN")
            color: Tv.text
            font.family: Tv.display
            font.pixelSize: 64
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: -64 * 0.02
        }
        Item { width: 1; height: 48 }
        Row {
            id: cells
            spacing: 18
            property real shakeX: 0
            transform: Translate { x: cells.shakeX }
            SequentialAnimation {
                id: shake
                NumberAnimation { target: cells; property: "shakeX"; to: -18; duration: 60; easing.type: Easing.OutQuad }
                NumberAnimation { target: cells; property: "shakeX"; to: 14; duration: 90; easing.type: Easing.InOutQuad }
                NumberAnimation { target: cells; property: "shakeX"; to: -8; duration: 80; easing.type: Easing.InOutQuad }
                NumberAnimation { target: cells; property: "shakeX"; to: 0; duration: 90; easing.type: Easing.OutQuad }
            }
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: 92
                    height: 108
                    radius: 22
                    color: Tv.surface
                    border.width: 2
                    border.color: pad.wrong ? Tv.danger : index === pad.pin.length ? Tv.text : Tv.border
                    Behavior on border.color { ColorAnimation { duration: Tv.quick } }
                    Rectangle {
                        anchors.centerIn: parent
                        width: 20
                        height: 20
                        radius: 10
                        color: Tv.text
                        scale: index < pad.pin.length ? 1 : 0
                        Behavior on scale { NumberAnimation { duration: Tv.ms(180); easing.type: Easing.OutBack } }
                    }
                }
            }
        }
        Item { width: 1; height: 28 }
        Text {
            height: 30
            text: pad.mode === "choose" ? qsTr("Those didn’t match") : qsTr("Wrong PIN")
            color: Tv.danger
            font.family: Tv.sans
            font.pixelSize: 22
            opacity: pad.wrong ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tv.quick } }
        }
    }

    Grid {
        id: grid
        x: 1140
        anchors.verticalCenter: parent.verticalCenter
        columns: 3
        spacing: 16
        opacity: pad.rise(100)
        transform: Translate { y: pad.lift(100) }
        Repeater {
            id: keys
            model: pad.labels
            TvControl {
                id: key
                required property string modelData
                required property int index
                width: 136
                height: 100
                visible: modelData !== ""
                activeFocusOnTab: modelData !== ""
                onActiveFocusChanged: if (activeFocus) pad.current = index
                onActivated: modelData === "back" ? pad.erase() : pad.type(modelData)
                Rectangle {
                    anchors.fill: parent
                    radius: 28
                    color: key.focused ? Tv.focus : Tv.surface2
                    scale: key.pressedNow ? 0.94 : 1
                    Behavior on color { ColorAnimation { duration: Tv.quick } }
                    Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
                    Text {
                        anchors.centerIn: parent
                        visible: key.modelData !== "back"
                        text: key.modelData
                        color: key.focused ? Tv.focusInk : Tv.text
                        font.family: Tv.sans
                        font.pixelSize: 38
                        font.weight: Font.DemiBold
                        font.variableAxes: ({ "wght": 600 })
                    }
                    Icon {
                        anchors.centerIn: parent
                        visible: key.modelData === "back"
                        name: "delete"
                        size: 36
                        color: key.focused ? Tv.focusInk : Tv.text
                    }
                }
            }
        }
    }
}
