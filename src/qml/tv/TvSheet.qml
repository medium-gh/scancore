import QtQuick
import Scancore

// A choice on the TV: a sheet at the right over the dimmed screen, its
// options one under another (a setting's values, Delete or Keep, the
// avatar's menu). Up and Down move, Select picks, Back closes.
FocusScope {
    id: sheet
    anchors.fill: parent
    visible: shown > 0
    z: 50

    property string kicker
    property string title
    // [{ label, value, icon, danger, sample }]
    property var options: []
    property var selected: undefined
    property int current: 0
    // Dims the screen behind less (a setting seen as it changes).
    property bool light: false
    // (value) called as the focus moves (the subtitle size shown live).
    property var preview: null
    property var onPick: null
    property Item returnTo: null

    signal picked(var value)
    signal dismissed()

    property real shown: 0
    Behavior on shown { NumberAnimation { duration: Tv.ms(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive } }

    function show(opts) {
        kicker = opts.kicker || ""
        title = opts.title || ""
        options = opts.options || []
        selected = opts.selected
        light = !!opts.light
        preview = opts.preview || null
        onPick = opts.onPick || null
        returnTo = Window.activeFocusItem
        const at = options.findIndex(o => o.value === selected)
        current = Math.max(0, at)
        shown = 1
        forceActiveFocus()
        Qt.callLater(() => { const r = rows.itemAt(current); if (r) r.forceActiveFocus() })
    }
    function close() {
        shown = 0
        if (returnTo) returnTo.forceActiveFocus()
        dismissed()
    }
    function choose(i) {
        const o = options[i]
        if (!o) return
        selected = o.value
        const f = onPick
        close()
        picked(o.value)
        if (f) f(o.value)
    }
    function move(d) {
        const n = Math.max(0, Math.min(options.length - 1, current + d))
        current = n
        const r = rows.itemAt(n)
        if (r) r.forceActiveFocus()
        if (preview) preview(options[n].value)
    }

    Keys.onPressed: (event) => {
        switch (event.key) {
        case Qt.Key_Up: move(-1); break
        case Qt.Key_Down: move(1); break
        case Qt.Key_Left: case Qt.Key_Right: break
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
        opacity: (sheet.light ? 0.15 : 0.55) * sheet.shown
        TapHandler { onTapped: sheet.close() }
    }

    Rectangle {
        id: panel
        y: 40
        width: 600
        height: parent.height - 80
        x: parent.width - width - 40 + 60 * (1 - sheet.shown)
        opacity: Math.min(1, sheet.shown * 1.6)
        radius: 30
        color: Tv.surface
        border.width: 1.5
        border.color: Tv.border

        Column {
            x: 32
            y: 48
            width: parent.width - 64
            Text {
                x: 18
                visible: text.length > 0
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
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Item { width: 1; height: 34 }
            Flickable {
                id: list
                width: parent.width
                height: panel.height - y - 96 - 48
                contentHeight: optionColumn.height
                clip: true
                interactive: false
                Behavior on contentY { NumberAnimation { duration: Tv.move; easing.type: Easing.OutCubic } }
                Column {
                    id: optionColumn
                    width: parent.width
                    spacing: 6
                    Repeater {
                        id: rows
                        model: sheet.options
                        TvControl {
                            id: opt
                            required property var modelData
                            required property int index
                            width: optionColumn.width
                            height: 92
                            onActivated: sheet.choose(index)
                            onActiveFocusChanged: if (activeFocus) {
                                sheet.current = index
                                if (y < list.contentY) list.contentY = y
                                else if (y + height > list.contentY + list.height) list.contentY = y + height - list.height
                            }
                            opacity: Tv.phase(sheet.shown * 1000, 80 + index * 30, 500, Tv.arrive)
                            transform: Translate { x: 24 * (1 - opt.opacity) }
                            Rectangle {
                                anchors.fill: parent
                                radius: 20
                                color: opt.focused ? Tv.focus : "transparent"
                                Behavior on color { ColorAnimation { duration: Tv.quick } }
                            }
                            Row {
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
                                    text: opt.modelData.label
                                    color: opt.focused ? (opt.modelData.danger ? "#b91c1c" : Tv.focusInk) : opt.modelData.danger ? Tv.danger : Tv.text
                                    font.family: Tv.sans
                                    font.pixelSize: 26
                                    font.weight: Font.DemiBold
                                    font.variableAxes: ({ "wght": 600 })
                                }
                            }
                            // What a menu row is set to now (the player's Audio: English).
                            Row {
                                anchors.right: parent.right
                                anchors.rightMargin: 26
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
                                visible: sheet.selected !== undefined && opt.modelData.value === sheet.selected
                                name: "check"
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
