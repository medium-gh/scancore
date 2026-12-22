import QtQuick
import Scancore

// Digits on the TV: what they are for and a cell for each on the left, a
// keypad on the right. The remote's own number keys type too.
//   "unlock": the profile's PIN (check(pin) says if it is right, at once or
//             with a Task)
//   "choose": a new PIN, typed twice; with length 0, of 4 to 8 digits ended
//             with the tick
//   "manage": a PIN of a profile that sees everything
//   "code":   six digits from an email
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
    property int length: 4
    // Words of its own over the ones for the mode.
    property var words: ({})
    property string problem
    // A check that takes a while.
    property var task: null
    readonly property bool busy: task !== null
    readonly property int want: mode === "choose" && first ? first.length : length
    readonly property int cellCount: want > 0 ? want : Math.min(8, Math.max(4, pin.length + 1))

    readonly property bool hasFace: mode !== "manage" && mode !== "code" && !words.plain

    signal accepted(string pin)
    signal cancelled()

    readonly property var labels: ["1", "2", "3", "4", "5", "6", "7", "8", "9", want === 0 ? "ok" : "", "0", "back"]

    function open(p, m, checkFn, opts) {
        profile = p || ({})
        mode = m || "unlock"
        check = checkFn || null
        words = opts || ({})
        length = opts && opts.length !== undefined ? opts.length : mode === "code" ? 6 : 4
        problem = ""
        task = null
        clear.stop()
        done.stop()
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
        if (busy || clear.running || pin.length >= (want || 8)) return
        wrong = false
        pin += d
        if (pin.length === want) done.restart()
    }
    function finish() { if (!busy && pin.length >= 4) done.restart() }
    function erase() {
        if (busy) return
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
            const answer = pad.check ? pad.check(pad.pin) : true
            if (typeof answer !== "object" || answer === null) {
                if (answer) pad.accepted(pad.pin)
                else pad.fail()
                return
            }
            pad.task = answer
            answer.finished.connect((r) => {
                if (pad.task !== answer) return
                pad.task = null
                // A Task that says yes or no; anything else is a yes.
                if (r === false) pad.fail()
                else pad.accepted(pad.pin)
            })
            answer.failed.connect((e) => {
                if (pad.task !== answer) return
                pad.task = null
                pad.fail(e)
            })
        }
    }
    function fail(why) {
        problem = why || ""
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
        if (next === 9 && labels[9] === "") next = k === Qt.Key_Down ? 10 : 6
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
            visible: pad.hasFace
        }
        Item { width: 1; height: pad.hasFace ? 40 : 0 }
        Text {
            text: (pad.words.kicker ? pad.words.kicker : pad.mode === "unlock" ? qsTr("%1’s profile is locked").arg(pad.profile.name || qsTr("Main"))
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
            text: pad.words.title && !pad.first ? pad.words.title : pad.mode === "choose" ? (pad.first ? qsTr("Enter it again") : qsTr("Choose a PIN"))
                : pad.mode === "manage" ? qsTr("Enter a parent PIN") : qsTr("Enter PIN")
            color: Tv.text
            font.family: Tv.display
            font.pixelSize: 64
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: -64 * 0.02
        }
        Text {
            visible: text.length > 0
            topPadding: 14
            width: parent.width
            text: pad.words.note || ""
            color: Tv.textMuted
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.family: Tv.sans
            font.pixelSize: 24
        }
        Item { width: 1; height: 48 }
        Row {
            id: cells
            spacing: pad.cellCount > 6 ? 12 : 18
            opacity: pad.busy ? 0.5 : 1
            Behavior on opacity { NumberAnimation { duration: Tv.quick } }
            property real shakeX: 0
            transform: Translate { x: cells.shakeX }
            SequentialAnimation {
                id: shake
                NumberAnimation { target: cells; property: "shakeX"; to: -18; duration: Tv.ms(60); easing.type: Easing.OutQuad }
                NumberAnimation { target: cells; property: "shakeX"; to: 14; duration: Tv.ms(90); easing.type: Easing.InOutQuad }
                NumberAnimation { target: cells; property: "shakeX"; to: -8; duration: Tv.ms(80); easing.type: Easing.InOutQuad }
                NumberAnimation { target: cells; property: "shakeX"; to: 0; duration: Tv.ms(90); easing.type: Easing.OutQuad }
            }
            Repeater {
                model: 8
                Rectangle {
                    required property int index
                    visible: index < pad.cellCount
                    width: pad.cellCount > 6 ? 78 : 92
                    height: 108
                    radius: 22
                    color: Tv.surface
                    border.width: 2
                    border.color: pad.wrong ? Tv.danger : index === pad.pin.length ? Tv.text : Tv.border
                    Behavior on border.color { ColorAnimation { duration: Tv.quick } }
                    Text {
                        visible: pad.mode === "code"
                        anchors.centerIn: parent
                        text: pad.pin.charAt(parent.index)
                        color: Tv.text
                        font.family: Tv.display
                        font.pixelSize: 52
                        font.weight: Font.DemiBold
                        font.variableAxes: ({ "wght": 600 })
                    }
                    Rectangle {
                        visible: pad.mode !== "code"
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
            width: parent.width
            wrapMode: Text.Wrap
            text: pad.problem || (pad.mode === "choose" ? qsTr("Those didn’t match") : pad.mode === "code" ? qsTr("Wrong code") : qsTr("Wrong PIN"))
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
                readonly property bool isIcon: modelData === "back" || modelData === "ok"
                width: 136
                height: 100
                visible: modelData !== ""
                activeFocusOnTab: modelData !== ""
                onActiveFocusChanged: if (activeFocus) pad.current = index
                onActivated: modelData === "back" ? pad.erase() : modelData === "ok" ? pad.finish() : pad.type(modelData)
                Rectangle {
                    anchors.fill: parent
                    radius: 28
                    color: key.focused ? Tv.focus : Tv.surface2
                    scale: key.pressedNow ? 0.94 : 1
                    Behavior on color { ColorAnimation { duration: Tv.quick } }
                    Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
                    Text {
                        anchors.centerIn: parent
                        visible: !key.isIcon
                        text: key.modelData
                        color: key.focused ? Tv.focusInk : Tv.text
                        font.family: Tv.sans
                        font.pixelSize: 38
                        font.weight: Font.DemiBold
                        font.variableAxes: ({ "wght": 600 })
                    }
                    Icon {
                        anchors.centerIn: parent
                        visible: key.isIcon
                        opacity: key.modelData === "ok" && pad.pin.length < 4 ? 0.35 : 1
                        name: key.modelData === "ok" ? "check" : "delete"
                        size: 36
                        color: key.focused ? Tv.focusInk : Tv.text
                    }
                }
            }
        }
    }
}
