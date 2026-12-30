import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A dropdown that picks several: genres, tags, sources. Closed it is one
// field like Select ("Genres", or "Action, Comedy +2"); open, a list with a
// search box once it is long, where a click ticks a choice. With
// `excludable`, a second click leaves the choice out (a crossed tick), a
// third clears it, as Mihon's filters do.
//
// model: [{value, label}] or plain strings. selected: values ticked.
// excluded: values left out. picked(selected, excluded) on every change.
AbstractButton {
    id: control
    property var model: []
    property var selected: []
    property var excluded: []
    property bool excludable: false
    // The field's name when nothing is picked ("Genres"), and the sheet's
    // title on phones.
    property string placeholder: qsTr("Any")
    property string title: placeholder
    // At most this many can be ticked (0: any number).
    property int limit: 0
    // Picks are handed over when the list closes, not on every click: for
    // a parent that rebuilds this field when its value changes (FilterSheet).
    property bool deferred: false
    signal picked(var selected, var excluded)

    // What the open list shows and edits.
    property var draftSelected: []
    property var draftExcluded: []
    readonly property var shownSelected: menu.visible ? draftSelected : selected
    readonly property var shownExcluded: menu.visible ? draftExcluded : excluded
    function hand(s, x) {
        draftSelected = s
        draftExcluded = x
        if (!deferred) picked(s, x)
    }

    readonly property bool sheet: Theme.compact
    readonly property var options: Array.from(model || []).map(o => typeof o === "object" && o !== null
        ? ({ value: o.value !== undefined ? o.value : o.label, label: Router.word(o.label !== undefined ? o.label : o.value), detail: o.detail || "" })
        : ({ value: o, label: Router.word(o), detail: "" }))
    readonly property int count: shownSelected.length + shownExcluded.length

    function labelOf(value) {
        const o = options.find(x => x.value === value)
        return o ? o.label : String(value)
    }
    readonly property string summary: {
        if (count === 0) return placeholder
        const names = shownSelected.map(labelOf).concat(shownExcluded.map(v => "−" + labelOf(v)))
        return names.length <= 2 ? names.join(", ") : names.slice(0, 2).join(", ") + " +" + (names.length - 2)
    }

    // Any → in → out (excludable) → any.
    function toggle(value) {
        const s = Array.from(draftSelected), x = Array.from(draftExcluded)
        const i = s.indexOf(value), j = x.indexOf(value)
        if (i >= 0) {
            s.splice(i, 1)
            if (excludable) x.push(value)
        } else if (j >= 0) {
            x.splice(j, 1)
        } else {
            if (limit > 0 && s.length >= limit) return
            s.push(value)
        }
        hand(s, x)
    }
    function clear() { hand([], []) }

    hoverEnabled: true
    implicitHeight: 36
    implicitWidth: Math.min(260, Math.max(140, label.implicitWidth + 58))
    font.family: Theme.fontSans
    font.pixelSize: Theme.textSm
    Accessible.name: title
    Accessible.description: summary
    onClicked: menu.opened ? menu.close() : menu.open()

    background: Rectangle {
        radius: Theme.radiusMd
        color: control.count > 0 ? Theme.alpha(Theme.accent, 0.14)
            : control.hovered || menu.visible ? Theme.surface3 : Theme.surface2
        border.width: 1
        border.color: control.visualFocus ? Theme.accent : control.count > 0 ? Theme.alpha(Theme.accent, 0.45) : Theme.border
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Text {
            id: label
            x: 14
            width: parent.width - 14 - (badge.visible ? badge.width + 34 : 30)
            anchors.verticalCenter: parent.verticalCenter
            text: control.summary
            font: control.font
            color: control.count > 0 ? Theme.text : Theme.textMuted
            elide: Text.ElideRight
        }
        Rectangle {
            id: badge
            visible: control.count > 2
            anchors.right: chevron.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(20, n.implicitWidth + 10)
            height: 20
            radius: 10
            color: Theme.accent
            Text { id: n; anchors.centerIn: parent; text: control.count; color: Theme.accentInk; font.family: Theme.fontSans; font.pixelSize: Theme.textXs; font.weight: Font.DemiBold }
        }
        Icon {
            id: chevron
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-down"
            size: 14
            color: Theme.textMuted
            rotation: menu.visible ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
        }
    }

    Popup {
        id: menu
        property string find: ""
        readonly property bool searchable: control.options.length > 12
        readonly property var shown: {
            const q = find.trim().toLowerCase()
            return q ? control.options.filter(o => o.label.toLowerCase().indexOf(q) >= 0) : control.options
        }
        readonly property real safeBottom: control.sheet && parent ? parent.SafeArea.margins.bottom : 0
        parent: control.sheet ? Overlay.overlay : control
        x: control.sheet ? 0 : Math.min(0, (control.Window.window ? control.Window.window.width : 9999) - control.mapToItem(null, 0, 0).x - width - 8)
        // Below the field, or above it when the window ends first; no
        // taller than the side it opens on. Measured as it opens (the
        // field's place in the window is not something a binding follows).
        property real roomBelow: 9999
        property real roomAbove: 0
        readonly property real cap: Math.min(420, Math.max(160, Math.max(roomBelow, roomAbove) - 16))
        y: {
            if (control.sheet) return parent ? parent.height - height : 0
            return roomBelow < height + 16 && roomAbove > roomBelow ? -height - 6 : control.height + 6
        }
        width: control.sheet ? (parent ? parent.width : 400) : Math.max(control.width, 260)
        property EasedHeight grown: EasedHeight { of: Math.min(body.implicitHeight + menu.topPadding + menu.bottomPadding, menu.most); shown: menu.visible }
        readonly property real most: control.sheet ? (parent ? parent.height : 800) * 0.8 : cap
        height: Math.min(grown.height, most)
        padding: control.sheet ? 12 : 6
        topPadding: control.sheet ? 60 : 6
        bottomPadding: control.sheet ? 14 + safeBottom : 6
        modal: control.sheet
        dim: control.sheet
        focus: true
        Overlay.modal: Rectangle { color: Theme.overlay }
        onAboutToShow: {
            const win = control.Window.window
            if (win) {
                roomAbove = control.mapToItem(null, 0, 0).y - 6
                roomBelow = win.height - control.mapToItem(null, 0, control.height).y - 6
            }
            control.draftSelected = Array.from(control.selected)
            control.draftExcluded = Array.from(control.excluded)
        }
        onOpened: { find = ""; if (searchable && !Theme.touch) findField.forceActiveFocus() }
        onClosed: if (control.deferred && (JSON.stringify(control.draftSelected) !== JSON.stringify(Array.from(control.selected))
                                           || JSON.stringify(control.draftExcluded) !== JSON.stringify(Array.from(control.excluded))))
            control.picked(control.draftSelected, control.draftExcluded)
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast }
                NumberAnimation { property: control.sheet ? "y" : "scale"; from: control.sheet ? (menu.parent ? menu.parent.height : 800) : 0.96
                                  to: control.sheet ? (menu.parent ? menu.parent.height - menu.height : 0) : 1
                                  duration: control.sheet ? Motion.slow : Motion.normal; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.instant } }

        background: SurfacePanel {
            radius: Theme.radiusMd
            topLeftRadius: control.sheet ? Theme.radiusXl : Theme.radiusMd
            topRightRadius: control.sheet ? Theme.radiusXl : Theme.radiusMd
            bottomLeftRadius: control.sheet ? 0 : Theme.radiusMd
            bottomRightRadius: control.sheet ? 0 : Theme.radiusMd
            fill: Theme.surface
            border.width: control.sheet ? 0 : 1
            border.color: Theme.borderStrong
            Rectangle {
                visible: control.sheet
                anchors.horizontalCenter: parent.horizontalCenter
                y: 10
                width: 36; height: 4; radius: 2
                color: Theme.alpha(Theme.text, 0.2)
            }
            Text {
                visible: control.sheet
                x: 24
                y: 26
                text: control.title
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textLg
                font.weight: Font.DemiBold
            }
        }

        contentItem: Column {
            id: body
            clip: menu.grown.moving
            spacing: 6
            Item {
                width: parent.width
                height: 34
                visible: menu.searchable || control.count > 0
                ScTextField {
                    id: findField
                    visible: menu.searchable
                    width: parent.width - (clearAll.visible ? clearAll.width + 6 : 0)
                    height: 34
                    leftPadding: 30
                    placeholderText: qsTr("Find")
                    placeholderTextColor: Theme.textFaint
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    text: menu.find
                    onTextEdited: menu.find = text
                    Keys.onEscapePressed: text.length ? (menu.find = "") : menu.close()
                    background: Rectangle { radius: Theme.radiusSm; color: Theme.surface2; border.width: 1; border.color: findField.activeFocus ? Theme.accent : Theme.border }
                    Icon { x: 9; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 14; color: Theme.textFaint }
                }
                ScButton {
                    id: clearAll
                    visible: control.count > 0
                    anchors.right: parent.right
                    height: 34
                    compact: true
                    variant: "plain"
                    text: qsTr("Clear")
                    onClicked: control.clear()
                }
            }
            ListView {
                id: list
                width: parent.width
                implicitHeight: contentHeight
                height: Math.min(contentHeight, (control.sheet ? (menu.parent ? menu.parent.height * 0.8 : 600) : menu.cap) - menu.topPadding - menu.bottomPadding - 40)
                clip: true
                model: menu.shown
                boundsBehavior: Flickable.StopAtBounds
                maximumFlickVelocity: Motion.flickVelocity
                flickDeceleration: Motion.flickDeceleration
                ScrollIndicator.vertical: ScrollIndicator {}
                delegate: ItemDelegate {
                    id: row
                    required property var modelData
                    readonly property bool on: control.shownSelected.indexOf(modelData.value) >= 0
                    readonly property bool out: control.shownExcluded.indexOf(modelData.value) >= 0
                    width: ListView.view.width
                    height: control.sheet ? 46 : 34
                    hoverEnabled: true
                    leftPadding: 10
                    rightPadding: 10
                    onClicked: control.toggle(modelData.value)
                    background: Rectangle {
                        radius: Theme.radiusSm
                        color: row.pressed || row.hovered ? Theme.surface3 : "transparent"
                    }
                    contentItem: Row {
                        spacing: 10
                        Rectangle {
                            width: 18; height: 18; radius: 5
                            anchors.verticalCenter: parent.verticalCenter
                            color: row.on ? Theme.accent : row.out ? Theme.danger : "transparent"
                            border.width: row.on || row.out ? 0 : 1.5
                            border.color: Theme.borderStrong
                            Icon {
                                anchors.centerIn: parent
                                visible: row.on || row.out
                                name: row.out ? "x" : "check"
                                size: 12
                                color: row.out ? "white" : Theme.accentInk
                            }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: row.width - 48
                            text: row.modelData.label
                            color: row.out ? Theme.textMuted : Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: control.sheet ? Theme.textMd : Theme.textSm
                            font.strikeout: row.out
                            elide: Text.ElideRight
                        }
                    }
                }
                Text {
                    visible: list.count === 0
                    anchors.centerIn: parent
                    text: qsTr("Nothing by that name")
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                }
            }
            Text {
                visible: control.excludable
                width: parent.width
                leftPadding: 10
                bottomPadding: 4
                text: qsTr("Click again to leave one out")
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
            }
        }
    }
}
