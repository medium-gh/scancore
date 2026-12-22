import QtQuick
import Scancore

// Letters for the remote, 6 to a row, with what is typed over them and the
// last searches under them. The field opens the TV's own keyboard (and its
// voice search).
FocusScope {
    id: pad
    property string query: ""
    property string placeholder: qsTr("Search")
    property var recent: []
    readonly property var letters: "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890".split("")
    width: 436
    height: 872

    signal accepted(string text)
    // "up" or "right": off the keypad.
    signal leaving(string direction)

    function type(ch) { query = (query + ch).slice(0, 60) }
    function erase() { query = query.slice(0, -1) }

    // "field", "keys" or "recent".
    property string zone: "keys"
    property int keyAt: 0
    property int recentAt: 0
    // The keypad: 6 letters a row, then Space and Delete.
    readonly property int keyCount: letters.length + 2
    function focusIn() {
        switch (zone) {
        case "field": fieldStop.forceActiveFocus(); break
        case "recent": (recentStops.itemAt(recentAt) || keyStops.itemAt(0)).forceActiveFocus(); break
        default: keyAt = Math.max(0, Math.min(keyCount - 1, keyAt)); (keyAt < letters.length ? keyStops.itemAt(keyAt) : keyAt === letters.length ? spaceKey : deleteKey).forceActiveFocus()
        }
    }
    // (true: a key for it.)
    function pressed(event) {
        const k = event.key
        // Letters typed on a keyboard (or a remote with one).
        if (event.text && /^[a-z0-9 ]$/i.test(event.text)) { type(event.text.toUpperCase()); return true }
        if (k === Qt.Key_Backspace) { erase(); return true }
        return false
    }
    Keys.onPressed: (event) => {
        const k = event.key
        if (field.activeFocus) return
        if (pressed(event)) { event.accepted = true; return }
        if (k !== Qt.Key_Up && k !== Qt.Key_Down && k !== Qt.Key_Left && k !== Qt.Key_Right) return
        event.accepted = true
        if (zone === "field") {
            if (k === Qt.Key_Up) { leaving("up"); return }
            if (k === Qt.Key_Right) { leaving("right"); return }
            if (k === Qt.Key_Down) zone = "keys"
        } else if (zone === "recent") {
            if (k === Qt.Key_Up) { if (recentAt > 0) recentAt--; else { zone = "keys"; keyAt = letters.length } }
            else if (k === Qt.Key_Down) recentAt = Math.min(recent.length - 1, recentAt + 1)
            else if (k === Qt.Key_Right) { leaving("right"); return }
        } else {
            keyMove(k)
            if (!pad.activeFocus) return
        }
        focusIn()
    }
    function keyMove(key) {
        const cols = 6
        if (keyAt >= letters.length) {
            // Space (under the first three) and Delete (under the rest).
            if (key === Qt.Key_Left) { if (keyAt === letters.length + 1) keyAt = letters.length; return true }
            if (key === Qt.Key_Right) { if (keyAt === letters.length) keyAt = letters.length + 1; else leaving("right"); return true }
            if (key === Qt.Key_Up) { keyAt = letters.length - cols + (keyAt === letters.length ? 0 : 4); return true }
            if (key === Qt.Key_Down) { if (recent.length) { zone = "recent"; recentAt = 0 } return true }
            return false
        }
        const col = keyAt % cols, row = Math.floor(keyAt / cols)
        if (key === Qt.Key_Left) { if (col > 0) keyAt--; return true }
        // Off the keys: to what was found, else to the kinds.
        if (key === Qt.Key_Right) { if (col < cols - 1) keyAt++; else leaving("right"); return true }
        if (key === Qt.Key_Up) { if (row > 0) keyAt -= cols; else zone = "field"; return true }
        if (key === Qt.Key_Down) {
            if (row < letters.length / cols - 1) keyAt += cols
            else keyAt = col < 3 ? letters.length : letters.length + 1
            return true
        }
        return false
    }

    Column {
        width: parent.width

        TvControl {
            id: fieldStop
            width: parent.width
            height: 80
            onActiveFocusChanged: if (activeFocus) pad.zone = "field"
            // The TV's own keyboard (and its voice search).
            onActivated: { field.text = pad.query; field.forceActiveFocus(); Router.shell.showTvKeyboard() }
            Rectangle {
                anchors.fill: parent
                radius: 40
                color: Tv.surface
                border.width: 1.5
                border.color: fieldStop.focused || field.activeFocus ? Tv.text : Tv.borderStrong
                Behavior on border.color { ColorAnimation { duration: Tv.quick } }
            }
            Icon { x: 28; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 28; color: Tv.textMuted }
            Text {
                x: 72
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 100
                visible: !field.activeFocus
                text: pad.query || pad.placeholder
                color: pad.query ? Tv.text : Tv.textFaint
                font.family: Tv.sans
                font.pixelSize: pad.query ? 30 : 28
                font.weight: pad.query ? Font.Medium : Font.Normal
                elide: Text.ElideLeft
                // The caret, after what is typed.
                Rectangle {
                    visible: pad.query.length > 0 && pad.zone === "keys"
                    x: Math.min(parent.width, parent.contentWidth) + 4
                    anchors.verticalCenter: parent.verticalCenter
                    width: 2
                    height: 34
                    color: Tv.text
                    SequentialAnimation on opacity {
                        running: parent.visible
                        loops: Animation.Infinite
                        NumberAnimation { to: 0; duration: 530; easing.type: Easing.InOutQuad }
                        NumberAnimation { to: 1; duration: 530; easing.type: Easing.InOutQuad }
                    }
                }
            }
            TextInput {
                id: field
                x: 72
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 100
                visible: activeFocus
                color: Tv.text
                font.family: Tv.sans
                font.pixelSize: 30
                inputMethodHints: Qt.ImhNoPredictiveText
                onTextChanged: if (activeFocus) pad.query = text
                onAccepted: { pad.accepted(text); pad.leaving("right") }
                Keys.onEscapePressed: { pad.zone = "field"; pad.focusIn() }
                Keys.onBackPressed: { pad.zone = "field"; pad.focusIn() }
            }
        }
        Item { width: 1; height: 24 }
        Grid {
            columns: 6
            spacing: 8
            Repeater {
                id: keyStops
                model: pad.letters
                TvControl {
                    id: key
                    required property string modelData
                    required property int index
                    width: 66
                    height: 66
                    onActiveFocusChanged: if (activeFocus) { pad.zone = "keys"; pad.keyAt = index }
                    onActivated: pad.type(modelData)
                    Rectangle {
                        anchors.fill: parent
                        radius: 18
                        color: key.focused ? Tv.focus : Tv.surface2
                        scale: key.pressedNow ? 0.92 : 1
                        Behavior on color { ColorAnimation { duration: Tv.ms(110) } }
                        Behavior on scale { NumberAnimation { duration: Tv.ms(110) } }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: key.modelData
                        color: key.focused ? Tv.focusInk : Tv.text
                        font.family: Tv.sans
                        font.pixelSize: 26
                        font.weight: Font.DemiBold
                        font.variableAxes: ({ "wght": 600 })
                    }
                }
            }
        }
        Item { width: 1; height: 8 }
        Row {
            spacing: 8
            TvControl {
                id: spaceKey
                width: 66 * 3 + 16
                height: 66
                onActiveFocusChanged: if (activeFocus) { pad.zone = "keys"; pad.keyAt = pad.letters.length }
                onActivated: pad.type(" ")
                Rectangle { anchors.fill: parent; radius: 18; color: spaceKey.focused ? Tv.focus : Tv.surface2; scale: spaceKey.pressedNow ? 0.95 : 1 }
                Text {
                    anchors.centerIn: parent
                    text: qsTr("Space")
                    color: spaceKey.focused ? Tv.focusInk : Tv.text
                    font.family: Tv.sans
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                }
            }
            TvControl {
                id: deleteKey
                width: 66 * 3 + 16
                height: 66
                onActiveFocusChanged: if (activeFocus) { pad.zone = "keys"; pad.keyAt = pad.letters.length + 1 }
                onActivated: pad.erase()
                Rectangle { anchors.fill: parent; radius: 18; color: deleteKey.focused ? Tv.focus : Tv.surface2; scale: deleteKey.pressedNow ? 0.95 : 1 }
                Icon { anchors.centerIn: parent; name: "delete"; size: 30; color: deleteKey.focused ? Tv.focusInk : Tv.text }
            }
        }
        Item { width: 1; height: 34 }
        Text {
            visible: pad.recent.length > 0
            leftPadding: 4
            bottomPadding: 10
            text: qsTr("Recent").toUpperCase()
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 18
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: 18 * 0.12
        }
        Repeater {
            id: recentStops
            model: pad.recent
            TvControl {
                id: recentStop
                required property string modelData
                required property int index
                width: 436
                height: 54
                onActiveFocusChanged: if (activeFocus) { pad.zone = "recent"; pad.recentAt = index }
                onActivated: pad.query = modelData
                Rectangle { anchors.fill: parent; radius: 27; color: recentStop.focused ? Tv.focus : "transparent" }
                Row {
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 14
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "history"; size: 22; color: recentStop.focused ? Tv.focusInk : Tv.textMuted }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: recentStop.modelData
                        color: recentStop.focused ? Tv.focusInk : Tv.textMuted
                        font.family: Tv.sans
                        font.pixelSize: 23
                    }
                }
            }
        }
    }
}
