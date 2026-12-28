import QtQuick
import Scancore

// A choice on the TV: a sheet at the right over the dimmed screen, its
// options one under another (a setting's values, Delete or Keep, the
// avatar's menu). Up and Down move, Select picks, Back closes.
//   show({ kicker, title, text, options, selected, onPick })
//   several: Select ticks and unticks, the sheet stays: { several: true,
//            picked: [values], onPick: (values, excluded) => … }; with
//            excludable, a second Select leaves it out: { excluded: [values] }
//   link:    a page of the web for a phone: { link: address }
//   Words with no options are something to read: Up and Down scroll them.
FocusScope {
    id: sheet
    anchors.fill: parent
    visible: open || panel.x < panel.outside
    z: 50

    property bool open: false
    property string kicker
    property string title
    property string text
    // [{ label, value, icon, danger, sample, font, detail, last }]
    // (last: Select picks it, no menu of its own follows: no arrow.)
    property var options: []
    property var selected: undefined
    readonly property bool reading: options.length === 0 && text.length > 0
    property bool several: false
    property var picked: []
    property bool excludable: false
    property var excluded: []
    property string link
    // Its address is not said under the code (too long to type).
    property bool bare: false
    property int current: 0
    // Dims the screen behind less (a setting seen as it changes).
    property bool light: false
    // (value) called as the focus moves (the subtitle size shown live).
    property var preview: null
    property var onPick: null
    property Item returnTo: null

    signal dismissed()

    function show(opts) {
        kicker = opts.kicker || ""
        title = opts.title || ""
        text = opts.text || ""
        link = opts.link || ""
        bare = !!opts.bare
        several = !!opts.several
        picked = opts.picked || []
        excludable = !!opts.excludable
        excluded = opts.excluded || []
        options = link ? [{ label: qsTr("Done"), value: true }] : opts.options || []
        selected = opts.selected
        light = !!opts.light
        preview = opts.preview || null
        onPick = opts.onPick || null
        if (!open) returnTo = Window.activeFocusItem
        // The answer already given, else one that can be taken back.
        const at = several ? options.findIndex(o => picked.indexOf(o.value) >= 0) : options.findIndex(o => o.value === selected)
        current = at >= 0 ? at : Math.max(0, options.findIndex(o => !o.danger))
        away.stop()
        list.still = true
        list.contentY = 0
        rows.come++
        open = true
        arrive.restart()
        forceActiveFocus()
        focusRow()
        Qt.callLater(() => { if (sheet) { focusRow(); list.still = false } })
    }
    // More of what is looked for came in while it is open: the row one is on
    // stays (found again by its `id`), and nothing slides in once more.
    function refill(opts) {
        const on = current, was = options[on], y = list.contentY
        list.still = true
        rows.quiet = true
        options = opts.options || []
        selected = opts.selected
        onPick = opts.onPick || null
        const same = on > 0 && was && was.id ? options.findIndex(o => o.id === was.id) : on
        current = Math.max(0, Math.min(options.length - 1, same >= 0 ? same : on))
        list.contentY = y
        focusRow()
        Qt.callLater(() => { if (sheet) { focusRow(); list.still = false; rows.quiet = false } })
    }
    function focusRow() { const r = rows.itemAt(current); if (r) { r.forceActiveFocus(); list.reveal(r) } }
    function close() {
        if (!open) return
        open = false
        arrive.stop()
        away.restart()
        if (returnTo) returnTo.forceActiveFocus()
        dismissed()
    }
    function choose(i) {
        const o = options[i]
        if (!o) return
        const f = onPick
        if (several) {
            const on = picked.indexOf(o.value) >= 0, out = excluded.indexOf(o.value) >= 0
            picked = on || out ? picked.filter(v => v !== o.value) : picked.concat([o.value])
            excluded = on && excludable ? excluded.concat([o.value]) : excluded.filter(v => v !== o.value)
            if (f) f(picked, excluded)
            return
        }
        selected = o.value
        close()
        if (f) f(o.value)
    }
    function move(d) {
        if (reading) {
            list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, list.contentY + d * 220))
            return
        }
        const n = Math.max(0, Math.min(options.length - 1, current + d))
        if (n === current) return
        current = n
        focusRow()
        if (preview) preview(options[n].value)
    }

    Keys.onPressed: (event) => {
        switch (event.key) {
        case Qt.Key_Up: move(-1); break
        case Qt.Key_Down: move(1); break
        case Qt.Key_Left: case Qt.Key_Right: break
        case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Select: if (!event.isAutoRepeat) close(); break
        case Qt.Key_Escape: case Qt.Key_Back:
            if (preview) preview(selected)
            close()
            break
        default: return
        }
        event.accepted = true
    }

    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: sheet.open ? (sheet.light ? 0.15 : 0.55) : 0
        Behavior on opacity { NumberAnimation { duration: Tv.ms(sheet.open ? 360 : 240); easing.type: Easing.BezierSpline; easing.bezierCurve: sheet.open ? Tv.arrive : Tv.travel } }
        TapHandler { enabled: sheet.open; onTapped: sheet.close() }
    }

    // Comes in whole from outside the screen: faded, its rows showed
    // through it.
    Rectangle {
        id: panel
        readonly property real place: sheet.width - width - 40
        readonly property real outside: sheet.width + 8
        y: 40
        x: outside
        width: 600
        height: parent.height - 80
        radius: 30
        color: Tv.surface
        border.width: 1.5
        border.color: Tv.border
        NumberAnimation { id: arrive; target: panel; property: "x"; to: panel.place; duration: Tv.ms(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
        NumberAnimation { id: away; target: panel; property: "x"; to: panel.outside; duration: Tv.ms(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.travel }

        Column {
            x: 32
            y: 48
            width: parent.width - 64
            Text {
                x: 18
                visible: text.length > 0
                width: parent.width - 36
                elide: Text.ElideRight
                text: sheet.kicker.toUpperCase()
                color: Tv.textMuted
                font.family: Tv.sans
                font.pixelSize: 18
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
                font.letterSpacing: 18 * 0.14
            }
            Item { width: 1; height: 8 }
            Text {
                x: 18
                width: parent.width - 36
                text: sheet.title
                color: Tv.text
                font.family: Tv.display
                font.pixelSize: 46
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
            }
            Text {
                visible: sheet.text.length > 0 && !sheet.reading
                x: 18
                topPadding: 14
                width: parent.width - 36
                text: sheet.text
                color: Tv.textMuted
                textFormat: Text.PlainText
                font.family: Tv.sans
                font.pixelSize: 24
                lineHeight: 1.25
                wrapMode: Text.Wrap
            }
            Item { width: 1; height: 34 }
            // A page for a phone.
            Loader {
                active: sheet.link.length > 0
                visible: active
                width: parent.width
                sourceComponent: Column {
                    width: parent.width
                    spacing: 26
                    Rectangle {
                        x: 18
                        width: 500
                        height: 500
                        radius: 24
                        color: "#ffffff"
                        Image {
                            anchors.centerIn: parent
                            width: 452
                            height: 452
                            smooth: false
                            source: sheet.link ? Account.qr(sheet.link) : ""
                        }
                    }
                    Text {
                        x: 18
                        width: 500
                        visible: !sheet.bare
                        text: sheet.link.replace(/^https?:\/\//, "")
                        color: Tv.text
                        font.family: Tv.sans
                        font.pixelSize: 26
                        wrapMode: Text.WrapAnywhere
                    }
                    Item { width: 1; height: 4 }
                }
            }
            Flickable {
                id: list
                property bool still: false
                function reveal(r) {
                    const most = Math.max(0, contentHeight - height)
                    if (r.y - 98 < contentY) contentY = Math.max(0, r.y - 98)
                    else if (r.y + r.height + 98 > contentY + height) contentY = Math.min(most, r.y + r.height + 98 - height)
                }
                width: parent.width
                height: panel.height - y - 96
                contentHeight: sheet.reading ? words.height : optionColumn.height
                clip: true
                interactive: false
                Behavior on contentY { enabled: !list.still; NumberAnimation { duration: Tv.move; easing.type: Easing.OutCubic } }
                Text {
                    id: words
                    visible: sheet.reading
                    x: 18
                    width: parent.width - 36
                    text: visible ? sheet.text : ""
                    color: Tv.textSoft
                    textFormat: Text.PlainText
                    font.family: Tv.sans
                    font.pixelSize: 26
                    lineHeight: 1.35
                    wrapMode: Text.Wrap
                }
                Column {
                    id: optionColumn
                    width: parent.width
                    spacing: 6
                    Repeater {
                        id: rows
                        // Counts the times it opened: the rows come in again.
                        property int come: 0
                        // (Those that take the place of others are there at once.)
                        property bool quiet: false
                        model: sheet.options
                        TvControl {
                            id: opt
                            required property var modelData
                            required property int index
                            readonly property bool barred: sheet.excluded.indexOf(modelData.value) >= 0
                            readonly property bool ticked: sheet.several ? sheet.picked.indexOf(modelData.value) >= 0
                                : sheet.selected !== undefined && modelData.value === sheet.selected
                            width: optionColumn.width
                            height: 92
                            onActivated: sheet.choose(index)
                            onActiveFocusChanged: if (activeFocus) sheet.current = index
                            property real shift: 24
                            opacity: 0
                            transform: Translate { x: opt.shift }
                            readonly property int come: rows.come
                            onComeChanged: enter.restart()
                            Component.onCompleted: if (rows.quiet) { opacity = 1; shift = 0 } else enter.restart()
                            SequentialAnimation {
                                id: enter
                                ScriptAction { script: { opt.opacity = 0; opt.shift = 24 } }
                                PauseAnimation { duration: Tv.ms(80 + Math.min(opt.index, 12) * 30) }
                                ParallelAnimation {
                                    NumberAnimation { target: opt; property: "opacity"; to: 1; duration: Tv.ms(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
                                    NumberAnimation { target: opt; property: "shift"; to: 0; duration: Tv.ms(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: 20
                                color: opt.focused ? Tv.focus : "transparent"
                                scale: opt.pressedNow ? 0.98 : 1
                                Behavior on color { ColorAnimation { duration: Tv.quick } }
                                Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
                            }
                            Row {
                                id: name
                                x: 26
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 22
                                Text {
                                    visible: !!opt.modelData.sample
                                    width: 64
                                    horizontalAlignment: Text.AlignHCenter
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Aa"
                                    color: opt.focused ? Tv.focusInk : Tv.text
                                    font.family: Tv.sans
                                    font.weight: Font.DemiBold
                                    font.variableAxes: ({ "wght": 600 })
                                    font.pixelSize: opt.modelData.sample || 26
                                }
                                Icon {
                                    visible: !!opt.modelData.icon
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: opt.modelData.icon || ""
                                    size: 28
                                    color: opt.focused ? Tv.focusInk : opt.modelData.danger ? Tv.danger : Tv.text
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, opt.width - 52 - (opt.modelData.icon ? 50 : 0) - (opt.modelData.sample ? 86 : 0)
                                                                   - (setTo.visible ? setTo.width + 20 : 0) - (opt.ticked || opt.barred ? 50 : 0))
                                    text: opt.modelData.label
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 2
                                    lineHeight: 0.95
                                    elide: Text.ElideRight
                                    color: opt.focused ? (opt.modelData.danger ? "#b91c1c" : Tv.focusInk) : opt.modelData.danger ? Tv.danger : Tv.text
                                    font.family: opt.modelData.font || Tv.sans
                                    font.pixelSize: 26
                                    font.weight: Font.DemiBold
                                    font.variableAxes: ({ "wght": 600 })
                                }
                            }
                            // What a menu row is set to now (the player's Audio: English).
                            Row {
                                id: setTo
                                anchors.right: parent.right
                                anchors.rightMargin: opt.ticked || opt.barred ? 72 : 26
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !!opt.modelData.detail
                                spacing: 10
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: opt.modelData.detail || ""
                                    color: opt.focused ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.62) : Tv.textMuted
                                    font.family: Tv.sans
                                    font.pixelSize: 24
                                    elide: Text.ElideRight
                                    width: Math.min(implicitWidth, 220)
                                }
                                Icon {
                                    visible: !opt.modelData.last && !opt.ticked && !opt.barred
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "chevron-right"
                                    size: 24
                                    color: opt.focused ? Tv.focusInk : Tv.textFaint
                                }
                            }
                            Icon {
                                anchors.right: parent.right
                                anchors.rightMargin: 26
                                anchors.verticalCenter: parent.verticalCenter
                                visible: opt.ticked || opt.barred
                                name: opt.barred ? "x" : "check"
                                size: 30
                                color: opt.focused ? Tv.focusInk : Tv.text
                            }
                        }
                    }
                }
            }
        }
    }
}
