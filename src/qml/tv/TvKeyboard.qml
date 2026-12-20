pragma ComponentBehavior: Bound
import QtQuick
import Scancore

// Leave focus in the editor so its selection, echo mode and validation apply.
Rectangle {
    id: pad
    required property Item field
    signal done()
    color: "#b0000000"
    property bool shift: false
    property bool symbols: false
    property int at: 0
    readonly property string letters: "abcdefghijklmnopqrstuvwxyz0123456789@.-_"
    readonly property string marks: "!@#$%^&*()[]{}<>?/\\|~`+=:;,.\"'-_01234567"
    readonly property string keys: symbols ? marks : shift ? letters.toUpperCase() : letters
    readonly property bool editing: !!field && field.activeFocus && field.visible
    onEditingChanged: if (!editing) done()

    function press(key) {
        if (!editing) return false
        const col = at % 10
        const step = at >= 40 ? 2 : 1
        if (key === Qt.Key_Back || key === Qt.Key_Escape) done()
        else if (key === Qt.Key_Left) at -= col > 0 ? step : 0
        else if (key === Qt.Key_Right) at += col + step < 10 ? step : 0
        else if (key === Qt.Key_Up) { if (at >= 10) at -= 10 }
        else if (key === Qt.Key_Down) { if (at < 40) at += 10 - (at >= 30 ? col % 2 : 0) }
        else if (key === Qt.Key_Select || key === Qt.Key_Enter || key === Qt.Key_Return) {
            if (at === 40) { shift = !shift; symbols = false }
            else if (at === 42) symbols = !symbols
            else if (at === 48) done()
            else {
                const pos = field.selectionStart
                if (field.selectionEnd > pos) field.remove(pos, field.selectionEnd)
                else if (at === 46 && pos > 0) {
                    const prev = field.text.charCodeAt(pos - 1)
                    field.remove(pos - (prev >= 0xdc00 && prev <= 0xdfff ? 2 : 1), pos)
                }
                if (at !== 46) field.insert(pos, at === 44 ? " " : keys[at])
            }
        } else return false
        return true
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(pad.width * 0.8, pad.height * 1.32)
        height: width * 0.61
        radius: width * 0.03
        color: "#17171b"
        Text {
            x: parent.width * 0.05
            y: parent.width * 0.025
            width: parent.width * 0.9
            height: parent.width * 0.085
            text: !pad.field ? "" : pad.field.echoMode ? "•".repeat(pad.field.length) : pad.field.text
            textFormat: Text.PlainText
            elide: Text.ElideLeft
            color: "white"
            verticalAlignment: Text.AlignVCenter
            font.family: Theme.fontSans
            font.pixelSize: parent.width * 0.043
        }
        Grid {
            id: keyboard
            x: parent.width * 0.045
            y: parent.width * 0.13
            readonly property real unit: parent.width * 0.092
            spacing: unit * 0.1
            columns: 10
            Repeater {
                model: 40
                KeyCap { required property int index; slot: index; label: pad.keys[index] }
            }
        }
        Row {
            x: keyboard.x
            y: keyboard.y + keyboard.unit * 4
            spacing: keyboard.spacing
            Repeater {
                model: [pad.shift ? "abc" : "ABC", pad.symbols ? "abc" : "#+=", qsTr("Space"), "⌫", qsTr("Done")]
                KeyCap { required property int index; required property string modelData; slot: 40 + index * 2; label: modelData }
            }
        }
    }
    component KeyCap: Rectangle {
        required property int slot
        required property string label
        width: (slot < 40 ? 1 : 2) * keyboard.unit - keyboard.spacing
        height: keyboard.unit - keyboard.spacing
        radius: keyboard.unit * 0.16
        color: pad.at === slot ? "white" : "#303035"
        Text {
            anchors.centerIn: parent
            text: parent.label
            textFormat: Text.PlainText
            color: pad.at === parent.slot ? "black" : "white"
            font.family: Theme.fontSans
            font.pixelSize: keyboard.unit * (parent.slot < 40 ? 0.46 : 0.36)
        }
    }
}
