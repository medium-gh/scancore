import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A source's search filters as its extension describes them: headings,
// lists, text, check boxes, include/exclude boxes, sorting and groups of
// them. Edits a copy; Apply hands the states back (filtersApplied).
Dialog {
    // Not "sheet": Select and MultiSelect have a sheet property of their
    // own, which their handlers would find first.
    id: filterSheet
    property var defaults: []
    property var states: []
    signal filtersApplied(var states)

    function start(filters, current) {
        defaults = JSON.parse(JSON.stringify(filters))
        states = JSON.parse(JSON.stringify(current && current.length ? current : filters))
        open()
    }
    // How many filters differ from the source's defaults.
    function changes(list, base) {
        let n = 0
        for (let i = 0; i < list.length; ++i) {
            const f = list[i], d = base[i] || {}
            if (!f) continue
            if (f.type === "group") n += changes(f.filters || [], d.filters || [])
            else if (JSON.stringify(f.state) !== JSON.stringify(d.state)) ++n
        }
        return n
    }
    // Sets a state by its path ([index] or [group, index]); a new array so
    // bindings see it.
    function set(path, value) {
        const next = JSON.parse(JSON.stringify(states))
        let f = next[path[0]]
        if (path.length > 1) f = f.filters[path[1]]
        f.state = value
        states = next
    }
    // A group of check boxes and include/exclude boxes from a MultiSelect:
    // the indexes ticked and those left out.
    function setGroup(path, on, out) {
        const next = JSON.parse(JSON.stringify(states))
        const group = next[path[0]]
        ;(group.filters || []).forEach((f, i) => {
            if (!f) return
            if (f.type === "checkbox") f.state = on.indexOf(i) >= 0
            else if (f.type === "tristate") f.state = on.indexOf(i) >= 0 ? 1 : out.indexOf(i) >= 0 ? 2 : 0
        })
        states = next
    }
    // A long group of boxes (a site's 80 genres) is one dropdown with a
    // search, not a wall of chips.
    function longGroup(filter) {
        const children = filter && filter.type === "group" ? (filter.filters || []) : []
        return children.length > 12 && children.every(f => f && (f.type === "checkbox" || f.type === "tristate"))
    }

    parent: Overlay.overlay
    // Centred; with the keyboard up, only as much higher as keeps it clear.
    x: Math.round(((parent ? parent.width : 0) - width) / 2)
    y: Keyboard.dialogY(parent, height)
    width: Math.min(560, (parent ? parent.width : 560) - 32)
    property EasedHeight grown: EasedHeight { of: filterSheet.implicitHeight; shown: filterSheet.visible }
    height: Math.min(grown.height, (parent ? parent.height : 700) - 64)
    modal: true
    focus: true
    padding: 24
    topPadding: 4
    title: ""

    Overlay.modal: Rectangle { color: Theme.overlay }
    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast }
            NumberAnimation { property: "scale"; to: 0.97; duration: Motion.fast }
        }
    }
    background: SurfacePanel {
        radius: Theme.radiusXl
        fill: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
    }

    header: Item {
        implicitHeight: 64
        Text {
            x: 24
            y: 22
            text: qsTr("Filters")
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.textLg
            font.weight: Font.DemiBold
        }
        IconButton { anchors.right: parent.right; anchors.rightMargin: 14; y: 14; iconName: "x"; tip: qsTr("Close"); onClicked: filterSheet.close() }
    }

    footer: Item {
        implicitHeight: 68
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 24
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            ScButton {
                text: qsTr("Reset")
                enabled: filterSheet.changes(filterSheet.states, filterSheet.defaults) > 0
                onClicked: filterSheet.states = JSON.parse(JSON.stringify(filterSheet.defaults))
            }
            ScButton {
                text: qsTr("Apply")
                variant: "primary"
                onClicked: {
                    filterSheet.close()
                    filterSheet.filtersApplied(filterSheet.states)
                }
            }
        }
    }

    contentItem: Flickable {
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        implicitHeight: body.implicitHeight
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        WheelScroll {}
        ScrollBar.vertical: ScScrollBar {}

        Column {
            id: body
            width: parent.width
            spacing: 14
            Repeater {
                model: filterSheet.states
                delegate: FilterItem {
                    required property var modelData
                    required property int index
                    width: body.width
                    filter: modelData
                    path: [index]
                }
            }
        }
    }

    component Label: Text {
        color: Theme.text
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        font.weight: Font.Medium
        wrapMode: Text.Wrap
    }

    // One filter; groups hold more of them.
    component FilterItem: Column {
        // Not "item": inside a Loader that is the Loader's own item.
        id: filterItem
        property var filter: ({})
        property var path: []
        spacing: 8

        // Heading.
        Text {
            visible: filterItem.filter.type === "header"
            width: parent.width
            text: filterItem.filter.name || ""
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.weight: Font.DemiBold
            wrapMode: Text.Wrap
        }
        Rectangle { visible: filterItem.filter.type === "separator"; width: parent.width; height: 1; color: Theme.border }

        // One of a list.
        Row {
            visible: filterItem.filter.type === "select"
            width: parent.width
            spacing: 12
            Label { width: parent.width - pick.width - 12; text: filterItem.filter.name || ""; anchors.verticalCenter: parent.verticalCenter }
            Select {
                id: pick
                width: Math.min(240, filterItem.width * 0.5)
                model: filterItem.filter.type === "select" ? (filterItem.filter.values || []).map((v, i) => ({ value: i, label: v })) : []
                value: filterItem.filter.state || 0
                onPicked: (v) => filterSheet.set(filterItem.path, v)
            }
        }

        // Text.
        Column {
            visible: filterItem.filter.type === "text"
            width: parent.width
            spacing: 6
            Label { width: parent.width; text: filterItem.filter.name || "" }
            InlineField {
                width: parent.width
                text: filterItem.filter.type === "text" ? (filterItem.filter.state || "") : ""
                onEditingFinished: if (text !== (filterItem.filter.state || "")) filterSheet.set(filterItem.path, text)
            }
        }

        // A check box (on its own; inside a group it is a chip).
        Row {
            visible: filterItem.filter.type === "checkbox" && filterItem.path.length === 1
            width: parent.width
            spacing: 12
            Label { width: parent.width - box.width - 12; text: filterItem.filter.name || ""; anchors.verticalCenter: parent.verticalCenter }
            Toggle { id: box; checked: filterItem.filter.state === true; onToggled: filterSheet.set(filterItem.path, checked) }
        }

        // Include / exclude (on its own).
        Row {
            visible: filterItem.filter.type === "tristate" && filterItem.path.length === 1
            width: parent.width
            spacing: 12
            Label { width: parent.width - tri.width - 12; text: filterItem.filter.name || ""; anchors.verticalCenter: parent.verticalCenter }
            TriChip { id: tri; filter: filterItem.filter; path: filterItem.path; text: [qsTr("Any"), qsTr("Include"), qsTr("Exclude")][filterItem.filter.state || 0] }
        }

        // Sorting: by what, and which way.
        Row {
            visible: filterItem.filter.type === "sort"
            width: parent.width
            spacing: 10
            Label { width: parent.width - sortPick.width - direction.width - 20; text: filterItem.filter.name || ""; anchors.verticalCenter: parent.verticalCenter }
            Select {
                id: sortPick
                width: Math.min(240, filterItem.width * 0.5)
                model: filterItem.filter.type === "sort" ? (filterItem.filter.values || []).map((v, i) => ({ value: i, label: v })) : []
                value: filterItem.filter.state ? filterItem.filter.state.index : -1
                onPicked: (v) => filterSheet.set(filterItem.path, { index: v, ascending: filterItem.filter.state ? filterItem.filter.state.ascending : false })
            }
            IconButton {
                id: direction
                anchors.verticalCenter: parent.verticalCenter
                iconName: filterItem.filter.state && filterItem.filter.state.ascending ? "arrow-up" : "arrow-down-wide-narrow"
                tip: filterItem.filter.state && filterItem.filter.state.ascending ? qsTr("Ascending") : qsTr("Descending")
                onClicked: filterSheet.set(filterItem.path, { index: filterItem.filter.state ? filterItem.filter.state.index : 0,
                                                  ascending: !(filterItem.filter.state && filterItem.filter.state.ascending) })
            }
        }

        // A group: check boxes and include/exclude boxes as chips.
        Column {
            id: group
            visible: filterItem.filter.type === "group"
            width: parent.width
            spacing: 8
            readonly property bool isLong: filterSheet.longGroup(filterItem.filter)
            readonly property var boxes: filterItem.filter.type === "group" ? (filterItem.filter.filters || []) : []
            Row {
                visible: group.isLong
                width: parent.width
                spacing: 12
                Label { width: parent.width - many.width - 12; text: filterItem.filter.name || ""; anchors.verticalCenter: parent.verticalCenter }
                MultiSelect {
                    id: many
                    width: Math.min(240, filterItem.width * 0.5)
                    title: filterItem.filter.name || ""
                    deferred: true
                    excludable: group.boxes.some(f => f.type === "tristate")
                    model: group.boxes.map((f, i) => ({ value: i, label: f.name || "" }))
                    selected: group.boxes.map((f, i) => f.state === true || f.state === 1 ? i : -1).filter(i => i >= 0)
                    excluded: group.boxes.map((f, i) => f.state === 2 ? i : -1).filter(i => i >= 0)
                    onPicked: (on, out) => filterSheet.setGroup(filterItem.path, on, out)
                }
            }
            Label { visible: !group.isLong; width: parent.width; text: filterItem.filter.name || "" }
            Flow {
                width: parent.width
                spacing: 6
                Repeater {
                    // A long group shows only what is picked, each one click from gone.
                    model: !group.isLong ? group.boxes
                        : group.boxes.map((f, i) => f.state === true || f.state === 1 || f.state === 2 ? f : null)
                    delegate: Loader {
                        id: child
                        visible: !!modelData
                        required property var modelData
                        required property int index
                        readonly property var childPath: (filterItem.path || []).concat([index])
                        sourceComponent: !modelData ? null
                            : modelData.type === "checkbox" ? checkChip
                            : modelData.type === "tristate" ? triChip : otherChild
                        Component {
                            id: checkChip
                            Chip {
                                text: Router.word(child.modelData.name)
                                checkable: true
                                checked: child.modelData.state === true
                                onClicked: filterSheet.set(child.childPath, checked)
                            }
                        }
                        Component {
                            id: triChip
                            TriChip { filter: child.modelData; path: child.childPath; text: Router.word(child.modelData.name) }
                        }
                        // Lists and text inside a group (rare) take a line each.
                        Component {
                            id: otherChild
                            Row {
                                width: filterItem.width
                                spacing: 12
                                Label { width: parent.width - control.width - 12; text: Router.word(child.modelData.name); anchors.verticalCenter: parent.verticalCenter }
                                Loader {
                                    id: control
                                    sourceComponent: child.modelData.type === "select" ? groupSelect : child.modelData.type === "text" ? groupText : null
                                }
                                Component {
                                    id: groupSelect
                                    Select {
                                        width: Math.min(240, filterItem.width * 0.5)
                                        model: (child.modelData.values || []).map((v, i) => ({ value: i, label: v }))
                                        value: child.modelData.state || 0
                                        onPicked: (v) => filterSheet.set(child.childPath, v)
                                    }
                                }
                                Component {
                                    id: groupText
                                    InlineField {
                                        width: Math.min(240, filterItem.width * 0.5)
                                        text: child.modelData.state || ""
                                        onEditingFinished: if (text !== (child.modelData.state || "")) filterSheet.set(child.childPath, text)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Any → include → exclude, as Mihon's include/exclude boxes.
    component TriChip: Chip {
        property var filter: ({})
        property var path: []
        readonly property int tri: typeof filter.state === "number" ? filter.state : 0
        selected: tri !== 0
        iconName: tri === 1 ? "check" : tri === 2 ? "x" : ""
        dot: tri === 2 ? Theme.danger : "transparent"
        onClicked: filterSheet.set(path, (tri + 1) % 3)
    }
}
