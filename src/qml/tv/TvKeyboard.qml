pragma ComponentBehavior: Bound
import QtQuick
import Scancore

// Keys for a TV that brings up no keyboard of its own, along the bottom so
// the field stays in view. The focus stays in the field, so its selection,
// echo mode and validation apply.
Item {
    id: pad
    required property Item field
    signal done()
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
            else if (at === 48) finish()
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
    // Done says so to the field, as the TV's own keyboard does.
    function finish() {
        const f = field
        done()
        if (f && typeof f.accepted === "function") f.accepted()
    }

    Item {
        id: canvas
        width: pad.width / Tv.unit
        height: 1080
        scale: Tv.unit
        transformOrigin: Item.TopLeft
        opacity: 0
        transform: Translate { id: rise; y: 40 }
        Component.onCompleted: comeIn.start()
        ParallelAnimation {
            id: comeIn
            NumberAnimation { target: canvas; property: "opacity"; to: 1; duration: Tv.quick }
            NumberAnimation { target: rise; property: "y"; to: 0; duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
        }
        Rectangle {
            x: board.x - 32
            y: 560
            width: parent.width - x
            height: 560
            color: Tv.bg
        }
        Rectangle {
            id: board
            // Under the field, as far as the screen goes.
            x: {
                const f = pad.field ? pad.field.mapToItem(canvas, pad.field.width / 2, 0) : null
                return Math.round(Math.max(96, Math.min(canvas.width - 96 - width, (f ? f.x : canvas.width / 2) - width / 2)))
            }
            y: 592
            width: 1224
            height: 432
            radius: 24
            color: Tv.surface
            border.width: 1.5
            border.color: Tv.border
            Grid {
                x: 36
                y: 30
                columns: 10
                spacing: 8
                Repeater {
                    model: 40
                    KeyCap { required property int index; slot: index; label: pad.keys[index] }
                }
            }
            Row {
                x: 36
                y: 30 + 4 * 76
                spacing: 8
                Repeater {
                    model: [pad.shift ? "abc" : "ABC", pad.symbols ? "abc" : "#+=", qsTr("Space"), "", qsTr("Done")]
                    KeyCap { required property int index; required property string modelData; slot: 40 + index * 2; label: modelData }
                }
            }
        }
    }
    component KeyCap: Rectangle {
        required property int slot
        required property string label
        readonly property bool here: pad.at === slot
        width: slot < 40 ? 108 : 224
        height: 68
        radius: 14
        color: here ? Tv.focus : Tv.surface3
        Text {
            anchors.centerIn: parent
            text: parent.label
            textFormat: Text.PlainText
            color: parent.here ? Tv.focusInk : Tv.text
            font.family: Tv.sans
            font.pixelSize: parent.slot < 40 ? 30 : 25
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
        }
        Icon {
            visible: parent.slot === 46
            anchors.centerIn: parent
            name: "delete"
            size: 30
            color: parent.here ? Tv.focusInk : Tv.text
        }
    }
}
