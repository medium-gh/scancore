import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The sources a selective search asks: ticked from every source that is on,
// pinned ones first and the rest by language, with a search over their
// names and sites. "Search" hands the keys back (chosen).
Dialog {
    id: sheet
    // [{key, label, language, languageName, pinned, base}]
    property var sources: []
    property var ticked: []
    property string query: ""
    signal chosen(var keys)
    // Closing hands focus back to the page's search field; on a phone that
    // would bring the keyboard back up over the results.
    onClosed: if (Theme.touch) Qt.callLater(() => Qt.inputMethod.hide())

    function start(list, picks) {
        sources = list || []
        ticked = (picks || []).filter(k => sources.some(s => s.key === k))
        query = ""
        field.text = ""
        open()
    }
    function has(key) { return ticked.indexOf(key) >= 0 }
    function toggle(key) { ticked = has(key) ? ticked.filter(k => k !== key) : ticked.concat([key]) }
    function site(s) { return String(s.base || "").replace(/^https?:\/\/(www\.)?/, "").replace(/\/.*$/, "") }

    readonly property var shown: {
        const q = query.trim().toLowerCase()
        return q ? sources.filter(s => (s.label + " " + (s.languageName || "") + " " + site(s)).toLowerCase().indexOf(q) >= 0) : sources
    }
    // Headings and sources in one list: pinned first, then each language.
    readonly property var rows: {
        const pinned = shown.filter(s => s.pinned)
        const rest = shown.filter(s => !s.pinned).slice().sort((a, b) =>
            (a.languageName || "").localeCompare(b.languageName || "") || a.label.localeCompare(b.label))
        const out = []
        if (pinned.length) out.push({ heading: qsTr("Pinned") })
        for (const s of pinned) out.push(s)
        let last = null
        for (const s of rest) {
            const name = s.languageName || qsTr("Other")
            if (name !== last) { out.push({ heading: name }); last = name }
            out.push(s)
        }
        return out
    }
    readonly property bool anyPinned: sources.some(s => s.pinned)

    parent: Overlay.overlay
    // Centred; with the keyboard up, only as much higher as keeps it clear.
    x: Math.round(((parent ? parent.width : 0) - width) / 2)
    y: Keyboard.dialogY(parent, height)
    width: Math.min(520, (parent ? parent.width : 520) - (Theme.compact ? 16 : 32))
    height: Math.min(Theme.compact ? 10000 : 640, (parent ? parent.height : 700) - (Theme.compact ? 24 : 64))
    modal: true
    focus: true
    padding: 0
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

    contentItem: Item {
        Column {
            id: top
            x: 20
            y: 18
            width: parent.width - 40
            spacing: 12
            Item {
                width: parent.width
                height: 32
                Text {
                    anchors.left: parent.left
                    anchors.right: closeButton.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Sources to search")
                    elide: Text.ElideRight
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textLg
                    font.weight: Font.DemiBold
                }
                IconButton {
                    id: closeButton
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "x"
                    tip: qsTr("Close")
                    onClicked: sheet.close()
                }
            }
            SearchField {
                id: field
                width: parent.width
                placeholderText: qsTr("Find a source")
                onTextChanged: sheet.query = text
            }
            Flow {
                width: parent.width
                spacing: 8
                Chip {
                    text: qsTr("All")
                    iconName: "check-check"
                    onClicked: {
                        const keys = sheet.ticked.slice()
                        for (const s of sheet.shown) if (keys.indexOf(s.key) < 0) keys.push(s.key)
                        sheet.ticked = keys
                    }
                }
                Chip {
                    text: qsTr("None")
                    iconName: "x"
                    onClicked: {
                        const out = sheet.shown.map(s => s.key)
                        sheet.ticked = sheet.ticked.filter(k => out.indexOf(k) < 0)
                    }
                }
                Chip {
                    visible: sheet.anyPinned
                    text: qsTr("Pinned")
                    iconName: "pin"
                    onClicked: sheet.ticked = sheet.sources.filter(s => s.pinned).map(s => s.key)
                }
            }
        }

        ListView {
            id: list
            anchors.top: top.bottom
            anchors.topMargin: 8
            anchors.bottom: foot.top
            anchors.bottomMargin: 8
            width: parent.width
            clip: true
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            boundsBehavior: Flickable.StopAtBounds
            model: sheet.rows
            ScrollBar.vertical: ScScrollBar {}
            delegate: Item {
                id: row
                required property var modelData
                readonly property bool heading: !!modelData.heading
                readonly property bool on: !heading && sheet.has(modelData.key)
                width: ListView.view.width
                height: heading ? 34 : 48
                Text {
                    visible: row.heading
                    x: 20
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 6
                    text: row.heading ? row.modelData.heading : ""
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    font.weight: Font.DemiBold
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 0.6
                }
                Rectangle {
                    visible: !row.heading
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    radius: Theme.radiusMd
                    color: tap.containsMouse ? Theme.alpha(Theme.text, 0.05) : "transparent"
                }
                Rectangle {
                    id: box
                    visible: !row.heading
                    x: 20
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20
                    height: 20
                    radius: 6
                    color: row.on ? Theme.accent : Theme.alpha(Theme.text, 0.06)
                    border.width: row.on ? 0 : 1.5
                    border.color: Theme.alpha(Theme.text, 0.45)
                    Icon { anchors.centerIn: parent; visible: row.on; name: "check"; size: 14; color: Theme.accentInk }
                }
                Column {
                    visible: !row.heading
                    anchors.left: box.right
                    anchors.leftMargin: 12
                    anchors.right: parent.right
                    anchors.rightMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        width: parent.width
                        text: row.heading ? "" : row.modelData.label
                        elide: Text.ElideRight
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                    }
                    Text {
                        width: parent.width
                        visible: text.length > 0
                        text: row.heading ? "" : sheet.site(row.modelData)
                        elide: Text.ElideRight
                        color: Theme.textFaint
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                    }
                }
                MouseArea {
                    id: tap
                    enabled: !row.heading
                    anchors.fill: parent
                    hoverEnabled: !Theme.touch
                    cursorShape: Qt.PointingHandCursor
                    onClicked: sheet.toggle(row.modelData.key)
                }
                Accessible.role: Accessible.CheckBox
                Accessible.name: row.heading ? row.modelData.heading : row.modelData.label
                Accessible.checked: row.on
            }
            Text {
                visible: sheet.rows.length === 0
                anchors.centerIn: parent
                width: parent.width - 40
                horizontalAlignment: Text.AlignHCenter
                text: sheet.sources.length ? qsTr("No source matches.") : qsTr("No sources are on yet. Add some under Extensions.")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                wrapMode: Text.Wrap
            }
        }

        DialogActions {
            id: foot
            x: 20
            width: parent.width - 40
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 18
            ScButton {
                text: qsTr("Cancel")
                onClicked: sheet.close()
            }
            ScButton {
                text: sheet.ticked.length === 1 ? qsTr("Search 1 source") : sheet.ticked.length ? qsTr("Search %1 sources").arg(sheet.ticked.length) : qsTr("Pick a source")
                variant: "primary"
                enabled: sheet.ticked.length > 0
                onClicked: {
                    sheet.close()
                    sheet.chosen(sheet.ticked.slice())
                }
            }
        }
    }
}
