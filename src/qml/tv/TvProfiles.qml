import QtQuick
import Scancore

// Who's watching? The TV's profiles at start (and from the avatar), and
// managing them: a row of avatars, Add profile, and Manage profiles.
TvStage {
    id: picker
    anchors.fill: parent

    property bool manage: false
    // Opened from the app (the avatar): Back returns there.
    property bool fromApp: false
    // The lockup in the corner (hidden while the opening's is there).
    property bool showLockup: true

    // A profile picked to watch as (its PIN asked already when locked).
    signal chosen(var profile)
    // Manage: a profile to edit, or a new one.
    signal edit(var profile)
    signal addNew()
    // Manage from a restricted profile: a PIN of one that sees everything first.
    signal managePin()
    signal closed()

    readonly property var people: Profiles.list
    readonly property bool canAdd: people.length < 6 && (!Profiles.restricted || Profiles.canManage)
    readonly property int tileCount: people.length + (canAdd ? 1 : 0)
    property int current: Math.max(0, people.findIndex(p => p.active))
    // The control focused: a tile, or the button under them.
    property bool onButton: false
    // (profile) => bool: false holds the pick (a PIN asked first).
    property var guard: null
    // What the active profile was watching (the hint under its name).
    property string activeHint: ""
    property var hintTask: null

    // 0 → 1 as a profile is picked: the rest fades, the pick grows.
    property real leaving: 0
    property int leavingIndex: -1
    NumberAnimation {
        id: leaveAnim
        target: picker
        property: "leaving"
        from: 0
        to: 1
        duration: Tv.ms(560)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Tv.travel
        onFinished: picker.chosen(picker.people[picker.leavingIndex])
    }

    function greeting() {
        const h = new Date().getHours()
        return h < 5 ? qsTr("Good night") : h < 12 ? qsTr("Good morning") : h < 18 ? qsTr("Good afternoon") : qsTr("Good evening")
    }

    function focusTile(i) {
        current = Math.max(0, Math.min(tileCount - 1, i))
        onButton = false
        const tile = tiles.itemAt(current) || addTile
        if (current >= people.length) addTile.forceActiveFocus()
        else if (tile) tile.forceActiveFocus()
    }
    function focusButton() {
        onButton = true
        action.forceActiveFocus()
    }
    function open(manageNow) {
        manage = !!manageNow
        leaving = 0
        leavingIndex = -1
        current = Math.max(0, people.findIndex(p => p.active))
        loadHint()
        enter(0)
        Qt.callLater(() => focusTile(current))
    }
    function loadHint() {
        hintTask = Library.continueItems("", 1)
        hintTask.finished.connect((list) => {
            const e = Array.from(list)[0]
            if (!e) { picker.activeHint = ""; return }
            const unit = e.media === "anime" ? VideoPrefs.unitLine(e)
                : e.unitNumber ? qsTr("Ch. ") + e.unitNumber : ""
            picker.activeHint = e.title + (unit ? " · " + unit : "")
        })
    }
    // Into the app as profile i: the rest fades, the pick grows.
    function go(i) {
        leavingIndex = i
        leaveAnim.start()
    }
    function pick(i) {
        if (leavingIndex >= 0) return
        if (i >= people.length) { addNew(); return }
        const p = people[i]
        if (manage) { edit(p); return }
        if (guard && !guard(p)) return
        go(i)
    }

    Keys.onPressed: (event) => {
        if (leavingIndex >= 0) { event.accepted = true; return }
        switch (event.key) {
        case Qt.Key_Left:
            if (!onButton) focusTile(current - 1)
            event.accepted = true
            break
        case Qt.Key_Right:
            if (!onButton) focusTile(current + 1)
            event.accepted = true
            break
        case Qt.Key_Down:
            if (!onButton) focusButton()
            event.accepted = true
            break
        case Qt.Key_Up:
            if (onButton) focusTile(current)
            event.accepted = true
            break
        case Qt.Key_Escape:
        case Qt.Key_Back:
            if (manage) { manage = false; focusTile(current); event.accepted = true }
            else if (fromApp) { closed(); event.accepted = true }
            break
        }
    }

    TvLockup {
        x: 96
        y: 66
        visible: picker.showLockup
        opacity: 1 - picker.leaving
    }

    Column {
        id: column
        anchors.horizontalCenter: parent.horizontalCenter
        y: 252
        opacity: 1 - picker.leaving * (picker.leavingIndex >= 0 ? 1 : 0)

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: (picker.manage ? qsTr("Profiles") : picker.greeting()).toUpperCase()
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 18
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: 18 * 0.14
            opacity: picker.rise(0)
            transform: Translate { y: picker.lift(0) }
        }
        Item { width: 1; height: 14 }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: picker.manage ? qsTr("Manage profiles") : qsTr("Who’s watching?")
            color: Tv.text
            font.family: Tv.display
            font.pixelSize: 68
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: -68 * 0.02
            opacity: picker.rise(70)
            transform: Translate { y: picker.lift(70) }
        }
        Item { width: 1; height: 84 }
    }

    Row {
        id: row
        anchors.horizontalCenter: parent.horizontalCenter
        y: column.y + column.height
        spacing: picker.tileCount > 5 ? 40 : 64

        Repeater {
            id: tiles
            model: picker.people
            TvControl {
                id: tile
                required property var modelData
                required property int index
                readonly property bool picked: picker.leavingIndex === index
                width: 216
                height: tileColumn.height
                onActivated: picker.pick(index)
                onActiveFocusChanged: if (activeFocus) { picker.current = index; picker.onButton = false }
                opacity: picker.rise(160 + index * 80) * (picked ? 1 : 1 - picker.leaving)
                transform: Translate { y: picker.lift(160 + tile.index * 80) }

                Column {
                    id: tileColumn
                    width: parent.width

                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 200
                        height: 200
                        scale: (tile.focused || tile.picked ? Tv.lift : 1) * (tile.picked ? 1 + 0.1 * picker.leaving : 1)
                               * (tile.pressedNow ? 0.97 : 1)
                        Behavior on scale { enabled: !tile.picked; NumberAnimation { duration: Tv.ms(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                        TvAvatar {
                            anchors.fill: parent
                            size: 200
                            profile: tile.modelData
                            opacity: picker.manage ? 0.45 : 1
                            Behavior on opacity { NumberAnimation { duration: Tv.move } }
                        }
                        Icon {
                            anchors.centerIn: parent
                            name: "pencil"
                            size: 52
                            color: "#ffffff"
                            opacity: picker.manage ? 1 : 0
                            scale: picker.manage ? 1 : 0.8
                            Behavior on opacity { NumberAnimation { duration: Tv.move } }
                            Behavior on scale { NumberAnimation { duration: Tv.move; easing.type: Easing.OutBack } }
                        }
                        TvRing {
                            on: tile.focused && picker.leavingIndex < 0
                            radius: 100
                            gapWidth: 8
                            ringWidth: 5
                        }
                    }
                    Item { width: 1; height: 30 }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 10
                        Text {
                            text: tile.modelData.name || qsTr("Main")
                            color: tile.focused ? Tv.text : Tv.textMuted
                            font.family: Tv.sans
                            font.pixelSize: 30
                            font.weight: Font.DemiBold
                            font.variableAxes: ({ "wght": 600 })
                            width: Math.min(implicitWidth, 216 - (lockIcon.visible ? 34 : 0))
                            elide: Text.ElideRight
                            Behavior on color { ColorAnimation { duration: Tv.quick } }
                        }
                        Icon {
                            id: lockIcon
                            anchors.verticalCenter: parent.verticalCenter
                            visible: tile.modelData.locked === true
                            name: "lock"
                            size: 24
                            color: Tv.textFaint
                        }
                    }
                    Item { width: 1; height: tile.modelData.maturity === 2 ? 12 : 0 }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: tile.modelData.maturity === 2
                        width: kids.implicitWidth + 30
                        height: 34
                        radius: 17
                        color: "transparent"
                        border.width: 1.5
                        border.color: Tv.borderStrong
                        Text {
                            id: kids
                            anchors.centerIn: parent
                            text: qsTr("Kids")
                            color: Tv.textMuted
                            font.family: Tv.sans
                            font.pixelSize: 22
                            font.weight: Font.DemiBold
                            font.variableAxes: ({ "wght": 600 })
                        }
                    }
                    Item { width: 1; height: 14 }
                    // What this profile was watching (the one open now:
                    // the others' libraries are their own).
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        height: 30
                        spacing: 10
                        readonly property bool shown: tile.modelData.active && picker.activeHint !== "" && !picker.manage
                        opacity: shown && tile.focused ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Tv.move } }
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "play"; size: 16; color: Tv.textFaint }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: picker.activeHint
                            color: Tv.textMuted
                            font.family: Tv.sans
                            font.pixelSize: 22
                        }
                    }
                }
            }
        }

        TvControl {
            id: addTile
            visible: picker.canAdd
            width: 216
            height: 260
            onActivated: picker.pick(picker.people.length)
            onActiveFocusChanged: if (activeFocus) { picker.current = picker.people.length; picker.onButton = false }
            opacity: picker.rise(400) * (1 - picker.leaving)
            transform: Translate { y: picker.lift(400) }
            Rectangle {
                id: addCircle
                anchors.horizontalCenter: parent.horizontalCenter
                width: 200
                height: 200
                radius: 100
                color: addTile.focused ? Tv.surface2 : "transparent"
                border.width: 2
                border.color: Tv.borderStrong
                scale: addTile.focused ? Tv.lift : 1
                Behavior on scale { NumberAnimation { duration: Tv.ms(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                Behavior on color { ColorAnimation { duration: Tv.quick } }
                Icon { anchors.centerIn: parent; name: "plus"; size: 64; color: addTile.focused ? Tv.text : Tv.textMuted }
                TvRing { on: addTile.focused; radius: 100; gapWidth: 8; ringWidth: 5 }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 230
                text: qsTr("Add profile")
                color: addTile.focused ? Tv.text : Tv.textMuted
                font.family: Tv.sans
                font.pixelSize: 30
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
        }
    }

    TvButton {
        id: action
        anchors.horizontalCenter: parent.horizontalCenter
        y: row.y + 350
        kind: picker.manage ? "primary" : "secondary"
        icon: picker.manage ? "" : "pencil"
        text: picker.manage ? qsTr("Done") : qsTr("Manage profiles")
        onActivated: {
            if (!picker.manage && !Profiles.canManage) { picker.managePin(); return }
            picker.manage = !picker.manage
            picker.focusTile(picker.current)
        }
        onActiveFocusChanged: if (activeFocus) picker.onButton = true
        opacity: picker.rise(520) * (1 - picker.leaving)
        transform: Translate { y: picker.lift(520) }
    }
}
