import QtQuick
import Scancore

// A row in a TV settings card: a tinted icon (or a person), its name and
// what it is set to. White is the remote's place alone: a toggle that is on
// and a choice that is made are grey until the row is reached. In a pane
// (TvRows) one plate moves from row to row; a row on its own fills itself.
TvControl {
    id: row
    property bool plated: false
    // The remote is on it.
    property bool lit: focused
    // Its sheet is open, or it is being typed into: a grey plate, plain ink.
    property bool held: typing
    readonly property bool highlighted: lit && !held
    property string label
    property string sub
    property string icon
    property color tint: "#a3a3ab"
    // "value" (and a chevron), "toggle", "swatches", "segmented", "text"
    // (typed into in place), "action" (no chevron) or "info".
    property string kind: "value"
    property string value
    property bool checked: false
    property var choices: []
    property int choice: 0
    property var swatches: []
    property int swatch: 0
    property var person: null
    // A picture in place of the icon; its letter where there is none.
    property string picture
    property string letter
    property string chip
    property bool locked: false
    property bool danger: false
    // Why it did not work, in place of the line under the name.
    property string error
    // The icon turns (a check that runs).
    property bool busy: false
    // Chosen things settle without moving while a pane changes its rows.
    property bool still: false
    // Left (-1) or Right (+1) on a colour or a choice.
    signal stepped(int delta)

    // Typed text.
    property bool typing: false
    property bool secret: false
    property string placeholder
    property int hints: Qt.ImhNone
    property int maximum: 400
    signal typed(string text)
    signal typingDone()
    function type() {
        if (kind !== "text" || typing) return
        typing = true
        side.item.begin()
    }
    function stopTyping() {
        if (!typing) return
        const text = side.item.text
        typing = false
        typed(text)
        typingDone()
    }

    implicitHeight: person ? 100 : 88
    readonly property color ink: highlighted ? Tv.focusInk : danger ? Tv.danger : Tv.text
    readonly property color soft: highlighted ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.62) : Tv.textMuted
    readonly property color focusSoft: Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.2)

    // True when Left or Right stays inside the row.
    function step(d) {
        if (kind !== "swatches" && kind !== "segmented") return false
        const at = kind === "swatches" ? swatch : choice
        const last = (kind === "swatches" ? swatches.length : choices.length) - 1
        // At either end the key goes on (Left: back to what is beside).
        if (d < 0 && at <= 0) return false
        if (d > 0 && at >= last) return true
        stepped(d)
        return true
    }
    keys: (event) => event.key === Qt.Key_Left ? step(-1) : event.key === Qt.Key_Right ? step(1) : false

    Rectangle {
        visible: !row.plated
        anchors.fill: parent
        radius: 18
        color: row.highlighted ? Tv.focus : row.held ? Tv.surface3 : "transparent"
        scale: row.pressedNow ? 0.985 : 1
        Behavior on color { ColorAnimation { duration: Tv.quick } }
        Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
    }

    Row {
        id: start
        x: 22
        anchors.verticalCenter: parent.verticalCenter
        spacing: 22
        Loader {
            active: !!row.person
            visible: active
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: TvAvatar { size: 60; profile: row.person || ({}) }
        }
        Loader {
            active: row.letter.length > 0
            visible: active
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: Cover { width: 52; height: 52; radius: 12; tint: row.highlighted ? Qt.rgba(0, 0, 0, 0.08) : Tv.surface3; source: row.picture; title: row.letter }
        }
        Rectangle {
            visible: !row.person && !row.letter && row.icon.length > 0
            anchors.verticalCenter: parent.verticalCenter
            width: 52
            height: 52
            radius: 26
            color: row.highlighted ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(row.tint.r, row.tint.g, row.tint.b, 0.16)
            Icon {
                id: glyph
                anchors.centerIn: parent
                name: row.icon
                size: wide ? 40 : 26
                color: row.highlighted ? Tv.focusInk : row.tint
                RotationAnimator on rotation {
                    running: row.busy && row.visible && !Tv.still
                    loops: Animation.Infinite
                    from: 0; to: 360; duration: 900
                    onRunningChanged: if (!running) glyph.rotation = 0
                }
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            readonly property real room: row.width - 44 - (row.person ? 82 : row.icon || row.letter ? 74 : 0) - (end.width > 0 ? end.width + 28 : 0)
            Text {
                width: Math.min(implicitWidth, parent.room)
                text: row.label
                color: row.ink
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: Tv.sans
                font.pixelSize: 26
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
                Behavior on color { enabled: !row.still; ColorAnimation { duration: Tv.ms(100) } }
            }
            Text {
                visible: text.length > 0
                width: Math.min(implicitWidth, parent.room)
                text: row.error || row.sub
                color: row.error ? (row.highlighted ? "#b91c1c" : Tv.danger) : row.soft
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: Tv.sans
                font.pixelSize: 22
            }
        }
    }

    Row {
        id: end
        anchors.right: parent.right
        anchors.rightMargin: 22
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14
        Loader {
            active: row.chip.length > 0
            visible: active
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: Rectangle {
                width: chipText.implicitWidth + 32
                height: 40
                radius: 20
                color: "transparent"
                border.width: 1.5
                border.color: row.highlighted ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.35) : Tv.borderStrong
                Text {
                    id: chipText
                    anchors.centerIn: parent
                    text: row.chip
                    color: row.soft
                    font.family: Tv.sans
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                }
            }
        }
        Icon {
            visible: row.locked
            anchors.verticalCenter: parent.verticalCenter
            name: "lock"
            size: 24
            color: row.soft
        }
        Loader {
            id: side
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: row.kind === "toggle" ? togglePart : row.kind === "segmented" ? segmentedPart
                : row.kind === "swatches" ? swatchPart : row.kind === "text" ? textPart
                : row.kind === "value" || row.value.length > 0 ? valuePart : null
        }
    }

    Component {
        id: valuePart
        Row {
            spacing: 14
            Text {
                visible: text.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: row.value
                color: row.soft
                textFormat: Text.PlainText
                font.family: Tv.sans
                font.pixelSize: 24
                width: Math.min(implicitWidth, 460)
                elide: Text.ElideRight
            }
            Icon {
                visible: row.kind === "value"
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-right"
                size: 26
                color: row.soft
            }
        }
    }

    Component {
        id: swatchPart
        Row {
            spacing: 16
            Repeater {
                model: row.swatches
                Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool on: index === row.swatch
                    width: 40
                    height: 40
                    radius: 20
                    color: modelData
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -7
                        radius: 27
                        color: "transparent"
                        border.width: 3
                        border.color: row.highlighted ? Tv.focusInk : Tv.textMuted
                        visible: parent.on
                    }
                }
            }
        }
    }

    // A choice of a few.
    Component {
        id: segmentedPart
        Rectangle {
            width: segRow.implicitWidth + 8
            height: 58
            radius: 29
            color: "transparent"
            border.width: 1.5
            border.color: row.highlighted ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.25) : Tv.borderStrong
            Rectangle {
                // The chosen one, sliding between them.
                id: chosen
                property int made: 0
                readonly property Item at: { App.dependOn(made); return segRepeater.count > row.choice ? segRepeater.itemAt(row.choice) : null }
                property bool placed: false
                onAtChanged: if (at && !placed) Qt.callLater(() => { if (chosen) chosen.placed = true })
                x: 4 + (at ? at.x : 0)
                y: 4
                width: at ? at.width : 0
                height: 50
                radius: 25
                color: row.highlighted ? Tv.focusInk : Tv.chosen
                Behavior on x { enabled: chosen.placed && !row.still; NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                Behavior on width { enabled: chosen.placed && !row.still; NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            }
            Row {
                id: segRow
                x: 4
                y: 4
                spacing: 4
                Repeater {
                    id: segRepeater
                    model: row.choices
                    onItemAdded: chosen.made++
                    onItemRemoved: chosen.made++
                    Item {
                        required property string modelData
                        required property int index
                        width: segLabel.implicitWidth + 44
                        height: 50
                        Text {
                            id: segLabel
                            anchors.centerIn: parent
                            text: parent.modelData
                            color: parent.index === row.choice ? (row.highlighted ? Tv.focus : Tv.text) : row.soft
                            font.family: Tv.sans
                            font.pixelSize: 22
                            font.weight: Font.DemiBold
                            font.variableAxes: ({ "wght": 600 })
                        }
                    }
                }
            }
        }
    }

    // On or off.
    Component {
        id: togglePart
        Rectangle {
            width: 76
            height: 44
            radius: 22
            color: row.highlighted ? (row.checked ? Tv.focusInk : row.focusSoft) : row.checked ? "#85858e" : "#2e2e33"
            Behavior on color { enabled: !row.still; ColorAnimation { duration: Tv.quick } }
            Rectangle {
                y: 5
                x: row.checked ? 37 : 5
                width: 34
                height: 34
                radius: 17
                color: row.highlighted ? (row.checked ? Tv.focus : Tv.focusInk) : row.checked ? Tv.text : "#85858e"
                Behavior on x { enabled: !row.still; NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            }
        }
    }

    // Typed into in place, with the TV's own keyboard or ours (TvKeyboard).
    Component {
        id: textPart
        Item {
            readonly property string text: input.text
            function begin() {
                input.text = row.value
                input.forceActiveFocus()
                input.cursorPosition = input.length
                Router.shell.showTvKeyboard()
            }
            width: 520
            height: 44
            Text {
                visible: !row.typing
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, parent.width)
                text: row.value.length === 0 ? row.placeholder : row.secret ? "•".repeat(Math.min(24, row.value.length)) : row.value
                color: row.value.length === 0 && !row.highlighted ? Tv.textFaint : row.soft
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: Tv.sans
                font.pixelSize: 24
            }
            TextInput {
                id: input
                visible: row.typing
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                horizontalAlignment: TextInput.AlignRight
                clip: true
                echoMode: row.secret ? TextInput.Password : TextInput.Normal
                passwordMaskDelay: 900
                color: Tv.text
                selectionColor: Tv.focus
                selectedTextColor: Tv.focusInk
                font.family: Tv.sans
                font.pixelSize: 26
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
                maximumLength: row.maximum
                inputMethodHints: row.hints | (row.secret ? Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase : 0)
                onAccepted: row.stopTyping()
                onActiveFocusChanged: if (!activeFocus) row.stopTyping()
                Keys.onEscapePressed: row.stopTyping()
                Keys.onBackPressed: row.stopTyping()
                Keys.onUpPressed: row.stopTyping()
                Keys.onDownPressed: row.stopTyping()
            }
        }
    }
}
