import QtQuick
import Scancore

// A profile on the TV, new or to change: its name, colour, what it can
// watch and its lock, beside how it will look.
TvStage {
    id: edit
    anchors.fill: parent

    property var profile: null
    readonly property bool isNew: !profile
    readonly property var colors: ["#6366f1", "#ec4899", "#10b981", "#f59e0b", "#0ea5e9", "#ef4444", "#8b5cf6", "#14b8a6"]
    readonly property var levels: [qsTr("All titles"), qsTr("No 18+"), qsTr("Kids")]

    property string name: ""
    property int colorIndex: 0
    property int level: 0
    property bool locked: false
    // A PIN chosen here, saved with the rest ("" with locked off: removed).
    property string newPin: ""
    property bool pinChanged: false

    signal done()

    function open(p) {
        field.visible = false
        profile = p || null
        name = p ? p.name : ""
        colorIndex = Math.max(0, colors.indexOf(p ? p.color : colors[Profiles.list.length % colors.length]))
        level = p ? (p.maturity || 0) : 0
        locked = p ? p.locked === true : false
        newPin = ""
        pinChanged = false
        pinLoader.active = false
        enter(0)
        Qt.callLater(() => (isNew ? nameRow : maturityRow).forceActiveFocus())
    }

    readonly property var order: [nameRow, colourRow, maturityRow, lockRow, pinRow, saveButton]
    function step(from, d) {
        const list = order.filter(i => i.visible)
        let at = list.indexOf(from)
        if (at < 0) at = list.indexOf(saveButton)
        const next = list[Math.max(0, Math.min(list.length - 1, at + d))]
        if (next) next.forceActiveFocus()
    }

    function save() {
        const clean = name.trim()
        if (!clean) { nameRow.forceActiveFocus(); startTyping(); return }
        let id = profile ? profile.id : ""
        if (isNew) id = Profiles.add(clean, colors[colorIndex])
        else Profiles.rename(id, clean, colors[colorIndex])
        if (!profile || level !== profile.maturity) Profiles.setMaturity(id, level)
        if (pinChanged) Profiles.setPin(id, locked ? newPin : "")
        else if (isNew && locked && newPin) Profiles.setPin(id, newPin)
        done()
    }

    // Back: the sheet or the PIN first.
    function back() {
        if (field.visible) { field.visible = false; nameRow.forceActiveFocus(); return true }
        if (confirm.visible) { confirm.close(); return true }
        if (pinLoader.active) { pinLoader.active = false; lockRow.forceActiveFocus(); return true }
        return false
    }
    function startTyping() {
        field.text = name
        field.visible = true
        field.forceActiveFocus()
        field.selectAll()
        Router.shell.showTvKeyboard()
    }
    function choosePin() {
        pinLoader.active = true
        pinLoader.item.open({ name: name || qsTr("New profile"), color: colors[colorIndex] }, "choose")
    }

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) {
            done()
            event.accepted = true
        }
    }

    TvButton {
        id: backButton
        x: 96
        y: 64
        icon: "arrow-left"
        activeFocusOnTab: false
        onActivated: edit.done()
        opacity: edit.rise(0)
    }
    Text {
        x: 192
        y: 64
        height: 72
        verticalAlignment: Text.AlignVCenter
        text: edit.isNew ? qsTr("Add profile") : qsTr("Edit profile")
        color: Tv.text
        font.family: Tv.display
        font.pixelSize: 44
        font.weight: Font.DemiBold
        font.variableAxes: ({ "wght": 600 })
        opacity: edit.rise(0)
    }

    // How it will look.
    Column {
        x: 160
        y: 220
        width: 420
        opacity: edit.rise(0)
        transform: Translate { y: edit.lift(0) }
        TvAvatar {
            anchors.horizontalCenter: parent.horizontalCenter
            size: 260
            profile: ({ name: edit.name || (edit.profile ? qsTr("Main") : "?"), color: edit.colors[edit.colorIndex] })
        }
        Item { width: 1; height: 36 }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: edit.name || (edit.profile ? qsTr("Main") : " ")
            color: Tv.text
            font.family: Tv.display
            font.pixelSize: 52
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            elide: Text.ElideRight
        }
        Item { width: 1; height: 12 }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: [edit.levels[edit.level], edit.locked ? qsTr("Locked") : ""].filter(s => s).join(" · ")
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 23
        }
    }

    Column {
        x: 720
        y: 176
        width: 1040
        spacing: 30
        opacity: edit.rise(90)
        transform: Translate { y: edit.lift(90) }

        TvGroup {
            width: parent.width
            label: qsTr("Profile")
            TvRow {
                id: nameRow
                editing: field.activeFocus
                width: parent.width
                label: qsTr("Name")
                icon: "user"
                tint: "#818cf8"
                value: field.visible ? "" : edit.name
                keys: (event) => {
                    if (event.key === Qt.Key_Up) { edit.step(nameRow, -1); return true }
                    if (event.key === Qt.Key_Down) { edit.step(nameRow, 1); return true }
                    return false
                }
                onActivated: edit.startTyping()
                TextInput {
                    id: field
                    visible: false
                    anchors.right: parent.right
                    anchors.rightMargin: 64
                    anchors.verticalCenter: parent.verticalCenter
                    width: 420
                    horizontalAlignment: TextInput.AlignRight
                    color: Tv.focusInk
                    selectionColor: Tv.focusInk
                    selectedTextColor: Tv.focus
                    font.family: Tv.sans
                    font.pixelSize: 26
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                    maximumLength: 24
                    inputMethodHints: Qt.ImhNoPredictiveText
                    onAccepted: { edit.name = text.trim(); visible = false; nameRow.forceActiveFocus() }
                    onActiveFocusChanged: if (!activeFocus && visible) { edit.name = text.trim(); visible = false }
                    Keys.onEscapePressed: { visible = false; nameRow.forceActiveFocus() }
                    Keys.onBackPressed: { visible = false; nameRow.forceActiveFocus() }
                }
            }
            TvRow {
                id: colourRow
                width: parent.width
                label: qsTr("Colour")
                icon: "palette"
                tint: "#c084fc"
                kind: "swatches"
                swatches: edit.colors
                swatch: edit.colorIndex
                onStepped: (d) => edit.colorIndex = (edit.colorIndex + d + edit.colors.length) % edit.colors.length
                onActivated: edit.colorIndex = (edit.colorIndex + 1) % edit.colors.length
                Keys.onUpPressed: edit.step(colourRow, -1)
                Keys.onDownPressed: edit.step(colourRow, 1)
            }
        }
        TvGroup {
            width: parent.width
            label: qsTr("What %1 can watch").arg(edit.name || qsTr("they"))
            TvRow {
                id: maturityRow
                width: parent.width
                label: qsTr("Maturity")
                icon: "shield"
                tint: "#34d399"
                kind: "segmented"
                choices: edit.levels
                choice: edit.level
                onStepped: (d) => edit.level = Math.max(0, Math.min(2, edit.level + d))
                onActivated: edit.level = (edit.level + 1) % 3
                Keys.onUpPressed: edit.step(maturityRow, -1)
                Keys.onDownPressed: edit.step(maturityRow, 1)
            }
        }
        TvGroup {
            width: parent.width
            label: qsTr("Lock")
            TvRow {
                id: lockRow
                width: parent.width
                label: qsTr("Profile lock")
                icon: "lock"
                tint: "#f87171"
                kind: "toggle"
                checked: edit.locked
                onActivated: {
                    if (edit.locked) { edit.locked = false; edit.newPin = ""; edit.pinChanged = true }
                    else edit.choosePin()
                }
                Keys.onUpPressed: edit.step(lockRow, -1)
                Keys.onDownPressed: edit.step(lockRow, 1)
            }
            TvRow {
                id: pinRow
                width: parent.width
                visible: edit.locked
                label: qsTr("Change PIN")
                icon: "key"
                tint: "#f59e0b"
                onActivated: edit.choosePin()
                Keys.onUpPressed: edit.step(pinRow, -1)
                Keys.onDownPressed: edit.step(pinRow, 1)
            }
        }
        Row {
            spacing: 18
            TvButton {
                id: saveButton
                kind: "primary"
                text: qsTr("Save")
                onActivated: edit.save()
                Keys.onUpPressed: edit.step(saveButton, -1)
                Keys.onRightPressed: if (deleteButton.visible) deleteButton.forceActiveFocus()
            }
            TvButton {
                id: deleteButton
                visible: !edit.isNew && !edit.profile.active
                kind: "danger"
                icon: "trash"
                text: qsTr("Delete profile")
                onActivated: confirm.show({
                    kicker: edit.name,
                    title: qsTr("Delete this profile?"),
                    options: [{ label: qsTr("Delete"), value: "delete", icon: "trash", danger: true },
                              { label: qsTr("Keep"), value: "keep" }],
                    onPick: (v) => { if (v === "delete" && Profiles.remove(edit.profile.id)) edit.done() }
                })
                Keys.onUpPressed: edit.step(saveButton, -1)
                Keys.onLeftPressed: saveButton.forceActiveFocus()
            }
        }
    }

    TvSheet { id: confirm }

    Loader {
        id: pinLoader
        anchors.fill: parent
        active: false
        z: 60
        sourceComponent: Rectangle {
            color: Tv.bg
            property alias pad: inner
            function open(p, m) { inner.open(p, m) }
            TvPinPad {
                id: inner
                onAccepted: (pin) => {
                    edit.newPin = pin
                    edit.locked = true
                    edit.pinChanged = true
                    pinLoader.active = false
                    lockRow.forceActiveFocus()
                }
                onCancelled: { pinLoader.active = false; lockRow.forceActiveFocus() }
            }
        }
    }
}
