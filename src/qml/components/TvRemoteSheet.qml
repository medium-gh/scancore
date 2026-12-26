import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The remote control of a TV (TvRemote). A field with arrows and OK, which
// takes swipes too, and the buttons there are no swipes for; the TV's code
// the first time. On a computer the arrow keys, Enter and Backspace (back)
// do the same. Opened without a TV, it asks which one.
SheetDialog {
    id: sheet
    // Can be opened there: one of SCANCORE's own links.
    property string link: ""
    property bool typing: false
    readonly property string at: TvRemote.state
    readonly property bool pairs: at === "asking" || at === "code" || at === "checking"
    readonly property bool there: at === "ready"
    readonly property var found: Array.from(Cast.devices).filter(d => d.remote > 0).concat(Array.from(TvRemote.others))
    // Not only for a moment.
    readonly property bool gone: at === "lost" && TvRemote.tries > 3
    property bool wrong: false

    function show(device, to) {
        link = to || ""
        typing = false
        wrong = false
        if (device) TvRemote.use(device)
        else Cast.search()
        open()
    }
    function type() {
        typing = true
        input.text = TvRemote.text
        TvRemote.startTyping()
        input.forceActiveFocus()
    }
    function stopTyping() {
        typing = false
        toPad()
    }
    // (A scope hands the focus on to what had it last in there: the field,
    // hidden by now, which would keep the arrows and Escape.)
    function toPad() {
        input.focus = false
        keys.forceActiveFocus()
    }

    heading: TvRemote.name || qsTr("TV remote")
    panelWidth: 360
    gap: 0
    // (The TV's keyboard may have been up before, or since.)
    onOpened: {
        if (at === "code") code.focusInput()
        else if (typing) input.forceActiveFocus()
        else if (TvRemote.keyboard) type()
        else toPad()
    }
    onClosed: TvRemote.leave()

    Connections {
        target: TvRemote
        enabled: sheet.visible
        function onStateChanged() {
            if (TvRemote.state === "code") {
                sheet.wrong = false
                code.clear()
                // (Once it takes the focus.)
                Qt.callLater(code.focusInput)
            } else if (TvRemote.state === "ready" && !sheet.typing) {
                sheet.toPad()
            }
        }
        function onWrongCode() {
            sheet.wrong = true
            code.clear()
            code.focusInput()
        }
        // What somebody writes on the TV itself is seen here too.
        function onFieldChanged() {
            if (input.text !== TvRemote.text) input.text = TvRemote.text
        }
        function onKeyboardChanged() {
            if (TvRemote.keyboard && !sheet.typing) sheet.type()
            else if (!TvRemote.keyboard && sheet.typing) sheet.stopTyping()
        }
    }

    component Key: IconButton {
        property string sends
        diameter: 52
        iconSize: 20
        filled: true
        iconColor: Theme.text
        onClicked: TvRemote.press(sends)
    }

    component Words: Text {
        width: parent ? parent.width : 300
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        wrapMode: Text.Wrap
    }

    FocusScope {
        id: keys
        width: parent.width
        height: whole.implicitHeight
        focus: true
        readonly property var names: ({ [Qt.Key_Up]: "up", [Qt.Key_Down]: "down", [Qt.Key_Left]: "left", [Qt.Key_Right]: "right",
                                        [Qt.Key_Return]: "ok", [Qt.Key_Enter]: "ok", [Qt.Key_Backspace]: "back", [Qt.Key_Home]: "home",
                                        [Qt.Key_Space]: "play", [Qt.Key_Plus]: "volumeUp", [Qt.Key_Minus]: "volumeDown",
                                        [Qt.Key_VolumeUp]: "volumeUp", [Qt.Key_VolumeDown]: "volumeDown" })
        Keys.onPressed: (event) => {
            const name = sheet.pairs ? undefined : names[event.key]
            // A letter, and a field is open on the TV: it goes in there.
            if (!name && sheet.there && !input.activeFocus && TvRemote.field && TvRemote.canType && /^[^\s\x00-\x1f\x7f]/.test(event.text)
                && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                event.accepted = true
                sheet.type()
                // (Counts as edited there, so it is sent.)
                return input.insert(input.length, event.text)
            }
            // (While typing they are the field's, but for the volume.)
            if (!name || (input.activeFocus && !name.startsWith("volume"))) return
            event.accepted = true
            TvRemote.press(name)
            pad.shown = name
            fade.restart()
        }

        Column {
            id: whole
            width: parent.width

            // ---------------------------------------------------- which one
            Reveal {
                open: sheet.at === ""
                Repeater {
                    model: sheet.found
                    SheetRow {
                        required property var modelData
                        iconName: "tv"
                        text: modelData.name
                        onClicked: TvRemote.use(modelData)
                    }
                }
                Item {
                    visible: sheet.found.length === 0
                    width: parent.width
                    height: 52
                    Spinner { visible: Cast.searching; anchors.centerIn: parent }
                    Words { visible: !Cast.searching; anchors.verticalCenter: parent.verticalCenter; text: qsTranslate("PlayOn", "No speakers or TVs found") }
                }
            }

            // ------------------------------------------------ the TV's code
            Reveal {
                open: sheet.pairs
                Column {
                    width: parent.width
                    spacing: 16
                    Words { text: qsTr("Enter the code shown on the TV") }
                    Item {
                        width: parent.width
                        height: code.height
                        CodeBoxes {
                            id: code
                            enabled: sheet.at === "code"
                            opacity: sheet.at === "asking" ? 0.4 : 1
                            invalid: sheet.wrong
                            label: qsTr("Enter the code shown on the TV")
                            onTextChanged: if (text.length) sheet.wrong = false
                            onCompleted: (all) => TvRemote.enterCode(all)
                        }
                    }
                    Item {
                        width: parent.width
                        height: 24
                        Spinner { visible: sheet.at !== "code"; anchors.centerIn: parent }
                        Text {
                            visible: sheet.wrong
                            anchors.centerIn: parent
                            text: qsTranslate("TvPinPad", "Wrong code")
                            color: Theme.danger
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                        }
                    }
                }
            }

            // ------------------------------------------------- it did not work
            Reveal {
                open: sheet.at === "failed" || sheet.gone
                Column {
                    width: parent.width
                    spacing: 14
                    bottomPadding: sheet.gone ? 18 : 6
                    Words { text: TvRemote.expired ? qsTranslate("TvSignIn", "That code ran out") : qsTr("The TV does not answer") }
                    Row {
                        spacing: 8
                        ScButton {
                            text: TvRemote.expired ? qsTranslate("TvSignIn", "New code") : qsTranslate("StateView", "Try again")
                            onClicked: TvRemote.again()
                        }
                        ScButton {
                            visible: sheet.gone
                            variant: "ghost"
                            text: qsTranslate("ConnectionsSettings", "Forget")
                            onClicked: { TvRemote.forget(); sheet.close() }
                        }
                    }
                }
            }

            // ----------------------------------------------------- the remote
            Reveal {
                open: !sheet.pairs && sheet.at !== "failed" && sheet.at !== ""
                Column {
                    width: Math.min(300, parent.width)
                    anchors.horizontalCenter: parent.horizontalCenter
                    opacity: sheet.at === "lost" ? 0.5 : 1
                    Behavior on opacity { NumberAnimation { duration: Motion.normal } }

                    Reveal {
                        open: sheet.typing
                        InlineField {
                            id: input
                            width: parent.width
                            implicitHeight: 44
                            placeholderText: TvRemote.hint
                            echoMode: TvRemote.secret ? TextInput.Password : TextInput.Normal
                            inputMethodHints: TvRemote.secret ? Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase : Qt.ImhNoPredictiveText
                            onTextEdited: TvRemote.type(text)
                            onAccepted: TvRemote.enter()
                            Accessible.name: qsTranslate("SettingsPage", "Keyboard")
                            Keys.onUpPressed: TvRemote.press("up")
                            Keys.onDownPressed: TvRemote.press("down")
                            // (Not the sheet's yet.)
                            Keys.onShortcutOverride: (event) => event.accepted = event.key === Qt.Key_Escape
                            Keys.onEscapePressed: sheet.stopTyping()
                        }
                        Item { width: 1; height: 16 }
                    }

                    // A phone's keyboard needs the room.
                    Reveal {
                        open: !(sheet.typing && sheet.covered > 0)
                        Item {
                            id: pad
                            // The arrow (or "ok") under the finger, or just sent.
                            property string shown: ""
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 240
                            height: 240
                            Timer { id: fade; interval: 140; onTriggered: pad.shown = "" }

                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: Theme.glass ? "transparent" : Theme.surface2
                                GlassControl { visible: Theme.glass; radius: parent.radius }
                            }
                            Repeater {
                                model: [{ sends: "up", icon: "chevron-up", x: 0, y: -1 }, { sends: "down", icon: "chevron-down", x: 0, y: 1 },
                                        { sends: "left", icon: "chevron-left", x: -1, y: 0 }, { sends: "right", icon: "chevron-right", x: 1, y: 0 }]
                                Icon {
                                    required property var modelData
                                    readonly property bool down: pad.shown === modelData.sends
                                    x: (pad.width - width) / 2 + modelData.x * (down ? 88 : 84)
                                    y: (pad.height - height) / 2 + modelData.y * (down ? 88 : 84)
                                    Behavior on x { NumberAnimation { duration: Motion.fast } }
                                    Behavior on y { NumberAnimation { duration: Motion.fast } }
                                    name: modelData.icon
                                    size: 24
                                    color: down ? Theme.text : Theme.textMuted
                                }
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: 92
                                height: 92
                                radius: 46
                                color: pad.shown === "ok" ? Theme.alpha(Theme.text, 0.12) : Theme.glass ? Theme.alpha(Theme.text, 0.06) : Theme.surface
                                scale: pad.shown === "ok" ? 0.94 : 1
                                Behavior on scale { NumberAnimation { duration: Motion.fast } }
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Text {
                                    visible: !wait.visible
                                    anchors.centerIn: parent
                                    text: "OK"
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textLg
                                    font.weight: Font.DemiBold
                                }
                                Spinner { id: wait; visible: !sheet.there; anchors.centerIn: parent }
                            }

                            // Pressed: the arrow there, or OK; kept down, so is
                            // the TV's key. Moved: a swipe, one step for every
                            // stretch of the way.
                            MouseArea {
                                id: touch
                                anchors.fill: parent
                                preventStealing: true
                                readonly property real stretch: 44
                                property real fromX: 0
                                property real fromY: 0
                                property bool swiped: false
                                property string kept: ""
                                function under(x, y) {
                                    const dx = x - width / 2, dy = y - height / 2
                                    if (Math.hypot(dx, dy) < 50) return "ok"
                                    return Math.abs(dx) > Math.abs(dy) ? (dx < 0 ? "left" : "right") : dy < 0 ? "up" : "down"
                                }
                                function letGo() {
                                    keeps.stop()
                                    if (kept) TvRemote.release(kept)
                                    kept = ""
                                    fade.restart()
                                }
                                onPressed: (mouse) => {
                                    fromX = mouse.x
                                    fromY = mouse.y
                                    swiped = false
                                    fade.stop()
                                    pad.shown = under(mouse.x, mouse.y)
                                    keeps.restart()
                                    if (!sheet.typing) sheet.toPad()
                                }
                                onPositionChanged: (mouse) => {
                                    if (kept) return
                                    const dx = mouse.x - fromX, dy = mouse.y - fromY
                                    if (Math.max(Math.abs(dx), Math.abs(dy)) < (swiped ? stretch : stretch / 2)) return
                                    keeps.stop()
                                    swiped = true
                                    fromX = mouse.x
                                    fromY = mouse.y
                                    pad.shown = Math.abs(dx) > Math.abs(dy) ? (dx < 0 ? "left" : "right") : dy < 0 ? "up" : "down"
                                    TvRemote.press(pad.shown)
                                }
                                onReleased: {
                                    if (!swiped && !kept) TvRemote.press(pad.shown)
                                    letGo()
                                }
                                onCanceled: letGo()
                                Timer {
                                    id: keeps
                                    interval: 400
                                    onTriggered: {
                                        touch.kept = pad.shown
                                        TvRemote.hold(touch.kept)
                                    }
                                }
                            }
                        }
                        Item { width: 1; height: 20 }
                    }

                    Row {
                        id: firstRow
                        readonly property real between: (parent.width - 4 * 52) / 3
                        spacing: between
                        Key { iconName: "arrow-left"; sends: "back"; tip: qsTranslate("Keymap", "Back") }
                        Key { iconName: "house"; sends: "home"; tip: qsTranslate("Sidebar", "Home") }
                        Key { iconName: "play"; sends: "play"; tip: qsTranslate("Keymap", "Play or pause") }
                        Key {
                            iconName: "keyboard"
                            tip: qsTranslate("SettingsPage", "Keyboard")
                            enabled: TvRemote.canType || !sheet.there
                            active: sheet.typing
                            onClicked: sheet.typing ? sheet.stopTyping() : sheet.type()
                        }
                    }
                    Item { width: 1; height: 14 }
                    Row {
                        spacing: firstRow.between
                        Key { iconName: "power"; sends: "power"; tip: qsTr("Power"); iconColor: TvRemote.on ? Theme.text : Theme.textFaint }
                        // Quieter, silent (its number for a moment after a
                        // change), louder.
                        Rectangle {
                            width: 3 * 52 + 2 * firstRow.between
                            height: 52
                            radius: 26
                            color: Theme.glass ? "transparent" : Theme.surface2
                            GlassControl { visible: Theme.glass; radius: parent.radius }
                            Key { filled: false; iconName: "minus"; sends: "volumeDown"; tip: qsTranslate("Keymap", "Volume down"); autoRepeat: true }
                            Key {
                                id: loud
                                anchors.horizontalCenter: parent.horizontalCenter
                                filled: false
                                iconName: level.running ? "" : TvRemote.muted ? "volume-x" : "volume-2"
                                sends: "mute"
                                tip: qsTranslate("Keymap", "Mute")
                                Text {
                                    visible: level.running
                                    anchors.centerIn: parent
                                    text: TvRemote.volume
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textLg
                                    font.weight: Font.DemiBold
                                }
                                Timer { id: level; interval: 1500 }
                                Connections {
                                    target: TvRemote
                                    property int last: -1
                                    function onVolumeChanged() {
                                        if (last >= 0 && TvRemote.volume >= 0 && last !== TvRemote.volume && !TvRemote.muted) level.restart()
                                        else if (TvRemote.muted) level.stop()
                                        last = TvRemote.volume
                                    }
                                }
                            }
                            Key { anchors.right: parent.right; filled: false; iconName: "plus"; sends: "volumeUp"; tip: qsTranslate("Keymap", "Volume up"); autoRepeat: true }
                        }
                    }
                    Reveal {
                        open: sheet.link.length > 0 && TvRemote.scancore && sheet.there
                        gap: 14
                        ScButton {
                            width: parent.width
                            text: qsTr("Open on the TV")
                            iconName: "tv"
                            onClicked: TvRemote.open(sheet.link)
                        }
                    }
                }
            }
        }
    }
}
