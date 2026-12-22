import QtQuick
import Scancore

// A row in a TV settings card: a tinted icon (or a profile), its name and
// what it is set to; focused, the whole row fills. Toggles flip with
// Select; colours and segmented choices step with Left and Right.
TvControl {
    id: row
    property bool editing: false
    readonly property bool highlighted: focused || editing
    property string label
    property string sub
    property string icon
    property color tint: "#a3a3ab"
    // "value" (and a chevron), "toggle", "swatches", "segmented",
    // "action" (no chevron) or "none".
    property string kind: "value"
    property string value
    property bool checked: false
    property var choices: []
    property int choice: 0
    property var swatches: []
    property int swatch: 0
    property var person: null
    property string chip
    property bool locked: false
    property bool danger: false
    // Left (-1) or Right (+1) on a colour or a choice.
    signal stepped(int delta)

    implicitHeight: person ? 100 : 88
    readonly property color ink: highlighted ? Tv.focusInk : danger ? Tv.danger : Tv.text
    readonly property color soft: highlighted ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.62) : Tv.textMuted

    keys: (event) => {
        if (kind !== "swatches" && kind !== "segmented") return false
        // At either end the key goes on (Left: back to what is beside).
        const at = kind === "swatches" ? swatch : choice
        const last = (kind === "swatches" ? swatches.length : choices.length) - 1
        if (event.key === Qt.Key_Left && at > 0) { stepped(-1); return true }
        if (event.key === Qt.Key_Right) { if (at < last) stepped(1); return true }
        return false
    }

    Rectangle {
        anchors.fill: parent
        radius: 18
        color: row.highlighted ? Tv.focus : "transparent"
        scale: row.pressedNow ? 0.985 : 1
        Behavior on color { ColorAnimation { duration: Tv.quick } }
        Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
    }

    Row {
        x: 22
        anchors.verticalCenter: parent.verticalCenter
        spacing: 22
        TvAvatar {
            visible: !!row.person
            anchors.verticalCenter: parent.verticalCenter
            size: 60
            profile: row.person || ({})
        }
        Rectangle {
            visible: !row.person && row.icon.length > 0
            anchors.verticalCenter: parent.verticalCenter
            width: 52
            height: 52
            radius: 26
            color: row.highlighted ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(row.tint.r, row.tint.g, row.tint.b, 0.16)
            Icon {
                anchors.centerIn: parent
                name: row.icon
                size: 26
                color: row.highlighted ? Tv.focusInk : row.tint
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                text: row.label
                color: row.ink
                font.family: Tv.sans
                font.pixelSize: 25
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
            Text {
                visible: row.sub.length > 0
                text: row.sub
                color: row.soft
                font.family: Tv.sans
                font.pixelSize: 20
            }
        }
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 22
        anchors.verticalCenter: parent.verticalCenter
        spacing: 14

        Rectangle {
            visible: row.chip.length > 0
            anchors.verticalCenter: parent.verticalCenter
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
                font.pixelSize: 19
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
        }
        Icon {
            visible: row.locked
            anchors.verticalCenter: parent.verticalCenter
            name: "lock"
            size: 24
            color: row.soft
        }
        Text {
            visible: row.kind === "value" && row.value.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: row.value
            color: row.soft
            font.family: Tv.sans
            font.pixelSize: 24
            width: Math.min(implicitWidth, 420)
            elide: Text.ElideRight
        }
        Icon {
            visible: row.kind === "value"
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-right"
            size: 26
            color: row.soft
        }

        // Colours.
        Row {
            visible: row.kind === "swatches"
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14
            Repeater {
                model: row.kind === "swatches" ? row.swatches : []
                Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool on: index === row.swatch
                    width: 40
                    height: 40
                    radius: 20
                    color: modelData
                    scale: on && row.highlighted ? 1.12 : 1
                    Behavior on scale { NumberAnimation { duration: Tv.quick; easing.type: Easing.OutBack } }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -7
                        radius: 27
                        color: "transparent"
                        border.width: 3
                        border.color: row.highlighted ? Tv.focusInk : Tv.text
                        visible: parent.on
                    }
                }
            }
        }

        // A choice of a few.
        Rectangle {
            visible: row.kind === "segmented"
            anchors.verticalCenter: parent.verticalCenter
            width: segRow.implicitWidth + 10
            height: 58
            radius: 29
            color: "transparent"
            border.width: 1.5
            border.color: row.highlighted ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.25) : Tv.border
            Rectangle {
                // The chosen one, sliding between them.
                id: chosen
                property int made: 0
                readonly property Item at: { App.dependOn(made); return segRepeater.count > row.choice ? segRepeater.itemAt(row.choice) : null }
                property bool placed: false
                onAtChanged: if (at && !placed) Qt.callLater(() => chosen.placed = true)
                x: 5 + (at ? at.x : 0)
                y: 5
                width: at ? at.width : 0
                height: 48
                radius: 24
                color: row.highlighted ? Tv.focusInk : Tv.text
                Behavior on x { enabled: chosen.placed; NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                Behavior on width { enabled: chosen.placed; NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            }
            Row {
                id: segRow
                x: 5
                y: 5
                spacing: 4
                Repeater {
                    id: segRepeater
                    model: row.kind === "segmented" ? row.choices : []
                    onItemAdded: chosen.made++
                    onItemRemoved: chosen.made++
                    Item {
                        required property string modelData
                        required property int index
                        width: segLabel.implicitWidth + 44
                        height: 48
                        Text {
                            id: segLabel
                            anchors.centerIn: parent
                            text: parent.modelData
                            color: parent.index === row.choice ? (row.highlighted ? Tv.focus : Tv.bg) : row.soft
                            font.family: Tv.sans
                            font.pixelSize: 21
                            font.weight: Font.DemiBold
                            font.variableAxes: ({ "wght": 600 })
                            Behavior on color { ColorAnimation { duration: Tv.quick } }
                        }
                    }
                }
            }
        }

        // On or off.
        Rectangle {
            visible: row.kind === "toggle"
            anchors.verticalCenter: parent.verticalCenter
            width: 76
            height: 44
            radius: 22
            color: row.checked ? (row.highlighted ? Tv.focusInk : Tv.text) : (row.highlighted ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.22) : Tv.borderStrong)
            Behavior on color { ColorAnimation { duration: Tv.quick } }
            Rectangle {
                y: 5
                x: row.checked ? 37 : 5
                width: 34
                height: 34
                radius: 17
                color: row.checked ? (row.highlighted ? Tv.focus : Tv.bg) : (row.highlighted ? Tv.focusInk : Tv.textMuted)
                Behavior on x { NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            }
        }
    }
}
