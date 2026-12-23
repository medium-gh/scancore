import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The player's one panel: its settings, the subtitles, the episodes. Up from
// the bottom on a phone held upright, in from the right on its side, and a
// card over the bar on a computer. A row with choices opens them in place;
// Back or a tap outside closes it.
//   sections: [{key, icon, label, value, under, look, keep,
//               choices: [{label, detail, selected, closes, pick}]}]
//             under: shown at the end of that section, not in the main list;
//             look: "chips" a few short choices side by side, "switch" off
//             and on (its two choices), else a list;
//             keep: a choice leaves it open, to go on from there
//   actions:  [{icon, label, run, enabled}]
Item {
    id: panel
    property var sections: []
    property var actions: []
    property string form: "sheet"   // or "side", "card"
    // The section "episodes": the list itself.
    property var episodes: []
    property int episodeIndex: 0
    property Component episodeRow: null
    // The section whose choices show ("" for the main list).
    property string page: ""
    // Where it was opened at: Back closes it there.
    property string entry: ""
    // A choice was made and the panel stays: its sections again, please.
    signal stale()
    readonly property var nested: page === "" ? [] : sections.filter(s => s.under === page)
    property bool opened: false
    readonly property var current: sections.find(s => s.key === page) || null
    readonly property bool listing: page === "episodes" && episodeRow !== null
    // 0 away, 1 in place.
    property real slide: opened ? 1 : 0
    Behavior on slide { NumberAnimation { duration: panel.opened ? Motion.slow : Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: panel.opened ? Motion.decelerate : Motion.standard } }

    anchors.fill: parent
    visible: slide > 0.001
    z: 20

    function open(section) {
        // (One without that section, say a film's episodes: the main list.)
        entry = section && sections.some(s => s.key === section) ? section : ""
        page = entry
        opened = true
        box.forceActiveFocus()
    }
    function close() { opened = false }
    onVisibleChanged: if (!visible) page = entry = ""
    function up() {
        if (page === entry) close()
        else turnTo((current && current.under) || "", -1)
    }
    // Back: out of a section first, then closed. True when it did something.
    function back() {
        if (!opened) return false
        up()
        return true
    }
    // Another page: it comes from the side it lies on.
    function turnTo(key, way) {
        page = key
        turn.way = way
        turn.restart()
    }
    ParallelAnimation {
        id: turn
        property int way: 1
        NumberAnimation { target: body; property: "x"; from: 28 * turn.way; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic }
        NumberAnimation { target: body; property: "opacity"; from: 0; to: 1; duration: Motion.normal }
    }

    // Outside the panel: a tap closes it, and nothing reaches the video.
    MouseArea {
        anchors.fill: parent
        enabled: panel.opened
        onClicked: panel.close()
        onWheel: (wheel) => wheel.accepted = true
        Rectangle { anchors.fill: parent; color: "black"; opacity: panel.slide * (panel.form === "sheet" ? 0.5 : panel.form === "side" ? 0.3 : 0) }
    }

    Rectangle {
        id: box
        focus: true
        Keys.onEscapePressed: panel.back()
        Keys.onBackPressed: (event) => event.accepted = panel.back()
        readonly property bool side: panel.form === "side"
        readonly property bool sheet: panel.form === "sheet"
        // Past the screen's edge by its own corners, so only those inside
        // are round.
        readonly property real beyond: panel.form === "card" ? 0 : radius
        readonly property real tallest: side ? panel.height : sheet ? Math.round(panel.height * 0.76) : panel.height - 88 - 84
        readonly property real wanted: head.height + (panel.listing ? tallest : panel.page === "" ? mainColumn.implicitHeight : choices.contentHeight) + 12
        width: (side ? Math.min(400, Math.max(320, panel.width * 0.44)) : sheet ? Math.min(panel.width, 560) : 372) + (side ? beyond : 0)
        height: (side ? panel.height : Math.min(tallest, wanted)) + (sheet ? beyond : 0)
        Behavior on height { enabled: panel.slide > 0.99; NumberAnimation { duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
        x: side ? panel.width - (width - beyond) * panel.slide : sheet ? (panel.width - width) / 2 : panel.width - width - 16
        y: side ? 0 : sheet ? panel.height - (height - beyond) * panel.slide : panel.height - height - 88 + 14 * (1 - panel.slide)
        opacity: panel.form === "card" ? panel.slide : 1
        radius: PlayerLook.radius + 4
        // (Over the page's text nothing may show through.)
        color: panel.form === "card" ? PlayerLook.ink : "#121214"
        border.width: 1
        border.color: PlayerLook.line
        clip: panel.form === "card"
        // Taps inside stay inside.
        MouseArea { anchors.fill: parent; onWheel: (wheel) => wheel.accepted = true }

        Item {
            id: head
            width: box.width - (box.side ? box.beyond : 0)
            height: box.sheet ? 56 : 52
            Rectangle {
                visible: box.sheet
                anchors.horizontalCenter: parent.horizontalCenter
                y: 7
                width: 34
                height: 4
                radius: 2
                color: PlayerLook.held
            }
            PlayerButton {
                id: backButton
                visible: panel.page !== panel.entry
                x: 8
                anchors.verticalCenter: title.verticalCenter
                iconName: "arrow-left"
                tip: qsTr("Back")
                onClicked: panel.up()
            }
            Text {
                id: title
                anchors.left: backButton.visible ? backButton.right : parent.left
                anchors.leftMargin: backButton.visible ? 4 : 20
                anchors.right: nowText.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: box.sheet ? 5 : 2
                text: panel.current ? panel.current.label : qsTr("Settings")
                color: PlayerLook.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd + 1
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            // How far a timing or a size has come.
            Text {
                id: nowText
                anchors.right: closeButton.left
                anchors.rightMargin: 8
                anchors.verticalCenter: title.verticalCenter
                text: panel.current && panel.current.keep ? panel.current.value : ""
                color: PlayerLook.dim
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.features: { "tnum": 1 }
            }
            PlayerButton {
                id: closeButton
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: title.verticalCenter
                iconName: "x"
                iconColor: PlayerLook.dim
                tip: qsTr("Close")
                onClicked: panel.close()
            }
        }

        Item {
            id: body
            anchors.top: head.bottom
            width: head.width
            height: box.height - head.height - (box.sheet ? box.beyond : 0) - (box.side ? 0 : 6)

            // The main list: one row per setting, then what to do.
            Flickable {
                id: mainFlick
                maximumFlickVelocity: Motion.flickVelocity
                flickDeceleration: Motion.flickDeceleration
                visible: panel.page === ""
                anchors.fill: parent
                contentHeight: mainColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScScrollBar {}
                Column {
                    id: mainColumn
                    width: parent.width
                    bottomPadding: 6
                    Repeater {
                        model: panel.sections.filter(s => !s.under)
                        PanelRow {
                            required property var modelData
                            iconName: modelData.icon
                            label: modelData.label
                            value: modelData.value || ""
                            chevron: true
                            onClicked: panel.turnTo(modelData.key, 1)
                        }
                    }
                    Item { width: 1; height: panel.sections.length > 0 && panel.actions.length > 0 ? 10 : 0 }
                    Grid {
                        id: tiles
                        x: 12
                        width: parent.width - 24
                        columns: 4
                        spacing: 6
                        Repeater {
                            model: panel.actions
                            AbstractButton {
                                id: tile
                                required property var modelData
                                width: (tiles.width - (tiles.columns - 1) * tiles.spacing) / tiles.columns
                                height: 72
                                hoverEnabled: true
                                focusPolicy: Qt.TabFocus
                                enabled: modelData.enabled !== false
                                opacity: enabled ? 1 : 0.4
                                Accessible.name: modelData.label
                                background: Rectangle {
                                    radius: Theme.radiusMd
                                    color: tile.pressed ? PlayerLook.held : tile.hovered && !App.mobile ? PlayerLook.wash : Qt.rgba(1, 1, 1, 0.05)
                                    border.width: tile.visualFocus ? 2 : 0
                                    border.color: PlayerLook.text
                                }
                                contentItem: Item {
                                    Icon {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: 11
                                        name: tile.modelData.icon
                                        size: 19
                                        color: PlayerLook.text
                                    }
                                    Text {
                                        x: 3
                                        y: 35
                                        width: parent.width - 6
                                        height: 32
                                        text: tile.modelData.label
                                        color: PlayerLook.dim
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.textXs
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                }
                                onClicked: {
                                    panel.close()
                                    modelData.run()
                                }
                            }
                        }
                    }
                }
            }

            // One setting: its choices, then what belongs to it.
            Flickable {
                id: choices
                maximumFlickVelocity: Motion.flickVelocity
                flickDeceleration: Motion.flickDeceleration
                visible: panel.page !== "" && !panel.listing
                anchors.fill: parent
                contentHeight: choiceColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScScrollBar {}
                readonly property bool chips: !!panel.current && panel.current.look === "chips"
                // The chosen one in view.
                readonly property string shows: panel.page
                onShowsChanged: {
                    contentY = 0
                    const at = panel.current && !chips ? panel.current.choices.findIndex(c => c.selected) : -1
                    if (at > 4) Qt.callLater(() => contentY = Math.max(0, Math.min(contentHeight - height, at * 46 - height / 2)))
                }
                Column {
                    id: choiceColumn
                    width: parent.width
                    bottomPadding: 8
                    Repeater {
                        model: panel.current && !choices.chips && !panel.listing ? panel.current.choices : []
                        PanelRow {
                            required property var modelData
                            label: modelData.label
                            value: modelData.detail || ""
                            chosen: modelData.selected === true
                            choice: true
                            onClicked: panel.choose(panel.current, modelData)
                        }
                    }
                    Options { visible: choices.chips; of: choices.chips ? panel.current : null }
                    Item { visible: panel.nested.length > 0; width: 1; height: 8 }
                    Rectangle { visible: panel.nested.length > 0; x: 20; width: parent.width - 40; height: 1; color: PlayerLook.line }
                    Item { visible: panel.nested.length > 0; width: 1; height: 6 }
                    Repeater {
                        model: panel.nested
                        Column {
                            id: part
                            required property var modelData
                            readonly property string look: modelData.look || ""
                            width: choiceColumn.width
                            bottomPadding: look === "chips" ? 10 : 0
                            PanelRow {
                                iconName: part.modelData.icon
                                label: part.modelData.label
                                value: part.look === "switch" ? "" : part.modelData.value || ""
                                chevron: part.look === ""
                                turnsOn: part.look === "switch"
                                on: turnsOn && part.modelData.choices[1].selected === true
                                enabled: part.look !== "chips"
                                opacity: 1
                                onClicked: {
                                    if (turnsOn) panel.choose(part.modelData, part.modelData.choices[on ? 0 : 1])
                                    else panel.turnTo(part.modelData.key, 1)
                                }
                            }
                            Options { visible: part.look === "chips"; of: visible ? part.modelData : null }
                        }
                    }
                }
            }

            // The episodes, as they are listed under the picture.
            Loader {
                anchors.fill: parent
                active: panel.listing
                sourceComponent: ListView {
                    id: list
                    maximumFlickVelocity: Motion.flickVelocity
                    flickDeceleration: Motion.flickDeceleration
                    WheelScroll {}
                    leftMargin: 8
                    rightMargin: 8
                    bottomMargin: 10
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: panel.episodes
                    delegate: panel.episodeRow
                    ScrollBar.vertical: ScScrollBar {}
                    Component.onCompleted: positionViewAtIndex(panel.episodeIndex, ListView.Center)
                }
            }
        }
    }

    function choose(section, choice) {
        const keep = section && (section.keep || section.look === "switch") && !choice.closes
        choice.pick()
        if (keep) stale()
        else close()
    }

    // A few short choices, side by side.
    component Options: Flow {
        id: options
        property var of: null
        x: 20
        width: parent.width - 36
        spacing: 6
        Repeater {
            model: options.of ? options.of.choices : []
            PlayerChip {
                required property var modelData
                text: modelData.label
                selected: modelData.selected === true
                onClicked: panel.choose(options.of, modelData)
            }
        }
    }

    component PanelRow: AbstractButton {
        id: row
        property string iconName
        property string label
        property string value
        property bool chevron: false
        // One of a list: a check when it is the one chosen.
        property bool choice: false
        property bool chosen: false
        property bool turnsOn: false
        property bool on: false
        width: parent ? parent.width : 300
        height: 46
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        background: Rectangle {
            x: 8
            width: row.width - 16
            height: row.height
            radius: Theme.radiusMd
            color: row.pressed ? PlayerLook.held : row.hovered && row.enabled && !App.mobile ? PlayerLook.wash : "transparent"
            border.width: row.visualFocus ? 2 : 0
            border.color: PlayerLook.text
        }
        contentItem: Item {
            Icon {
                id: rowIcon
                x: 20
                anchors.verticalCenter: parent.verticalCenter
                name: row.choice ? "check" : row.iconName
                size: 18
                color: PlayerLook.text
                visible: !row.choice || row.chosen
            }
            Text {
                x: 52
                width: parent.width - x - 20 - (row.value ? valueText.width + 10 : 0) - (row.chevron || row.turnsOn ? 40 : 0)
                anchors.verticalCenter: parent.verticalCenter
                text: row.label
                color: row.choice && !row.chosen ? Qt.rgba(1, 1, 1, 0.82) : PlayerLook.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm + 1
                font.weight: row.chosen ? Font.DemiBold : Font.Medium
                elide: Text.ElideRight
            }
            Text {
                id: valueText
                anchors.right: parent.right
                anchors.rightMargin: row.chevron ? 40 : 20
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, row.width * 0.45)
                text: row.value
                color: PlayerLook.dim
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.features: { "tnum": 1 }
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignRight
            }
            Icon {
                visible: row.chevron
                anchors.right: parent.right
                anchors.rightMargin: 18
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-right"
                size: 16
                color: PlayerLook.faint
            }
            Rectangle {
                visible: row.turnsOn
                anchors.right: parent.right
                anchors.rightMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                width: 40
                height: 24
                radius: PlayerLook.pill(24)
                color: row.on ? PlayerLook.text : PlayerLook.held
                Behavior on color { ColorAnimation { duration: Motion.normal } }
                Rectangle {
                    y: 3
                    x: row.on ? 19 : 3
                    width: 18
                    height: 18
                    radius: PlayerLook.pill(18)
                    color: row.on ? "#0b0b0c" : PlayerLook.text
                    Behavior on x { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                }
            }
        }
    }
}
