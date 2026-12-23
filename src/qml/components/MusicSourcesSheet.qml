import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The music sources: dragged into the order they are asked and shown in,
// switched off and on, each with its own settings, and new ones added.
Item {
    id: sheet
    property var music: null
    readonly property bool ytm: App.settings.musicMode === "ytm"
    property bool open: false
    // Opened at "Add a source".
    property bool adding: false
    property string expandedKey: ""
    visible: open || slide.running
    z: 21

    ListModel { id: rows }
    function refill() {
        rows.clear()
        for (const s of music.ordered) rows.append({ key: s.key })
    }
    function show(add) {
        refill()
        adding = !!add
        expandedKey = ""
        open = true
        if (adding) Qt.callLater(() => body.contentY = Math.max(0, body.contentHeight - body.height))
        else body.contentY = 0
    }
    function close() { open = false }
    function commit() {
        const keys = []
        for (let i = 0; i < rows.count; i++) keys.push(rows.get(i).key)
        music.setOrder(keys)
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.overlay
        opacity: sheet.open ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.normal } }
        MouseArea { anchors.fill: parent; onClicked: sheet.close(); onWheel: (w) => w.accepted = true }
    }

    SurfacePanel {
        id: panel
        inPage: true
        readonly property bool docked: Theme.compact
        width: docked ? parent.width : Math.min(540, parent.width - 48)
        height: Math.min(content.implicitHeight + head.height + 24 + (docked ? GlassScene.clearance : 0), parent.height * (docked ? 0.88 : 0.86))
        x: (parent.width - width) / 2
        readonly property real shownY: docked ? parent.height - height : (parent.height - height) / 2
        y: sheet.open ? shownY : docked ? parent.height : shownY + 24
        opacity: docked || sheet.open ? 1 : 0
        Behavior on y { NumberAnimation { id: slide; duration: Motion.slow; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: Motion.normal } }
        radius: Theme.radiusXl
        squareBottom: docked
        fill: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
        MouseArea { anchors.fill: parent; onWheel: (w) => w.accepted = true }

        Item {
            id: head
            width: parent.width
            height: 64
            Rectangle {
                visible: panel.docked
                anchors.horizontalCenter: parent.horizontalCenter
                y: 8
                width: 36; height: 4; radius: 2
                color: Theme.borderStrong
            }
            Text {
                x: 20
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 4
                text: sheet.ytm ? qsTr("Music") : qsTr("Music sources")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textXl
                font.weight: Font.Bold
            }
            IconButton {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 4
                iconName: "x"
                tip: qsTr("Close")
                Accessible.name: tip
                onClicked: sheet.close()
            }
        }

        Flickable {
            id: body
            anchors.fill: parent
            anchors.topMargin: head.height
            anchors.bottomMargin: 12 + (panel.docked ? GlassScene.clearance : 0)
            contentHeight: content.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: !sheet.dragging
            Behavior on contentY { enabled: sheet.open; NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }

            Column {
                id: content
                width: body.width
                spacing: 4

                Segmented {
                    x: 20
                    width: parent.width - 40
                    fill: true
                    options: [{ value: "sources", label: qsTr("Sources") }, { value: "ytm", label: "YouTube Music" }]
                    value: sheet.ytm ? "ytm" : "sources"
                    onPicked: (v) => App.setSetting("musicMode", v)
                }
                Item { width: 1; height: 10 }
                Column {
                    id: list
                    visible: !sheet.ytm
                    x: 10
                    width: parent.width - 20
                    spacing: 4
                    Repeater {
                        id: rowRepeater
                        model: rows
                        delegate: sourceRow
                    }
                }

                Text {
                    visible: !sheet.ytm
                    x: 20
                    topPadding: 18
                    bottomPadding: 6
                    text: qsTr("Add a source")
                    color: sheet.adding ? Theme.accent : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                }
                Flow {
                    visible: !sheet.ytm
                    x: 20
                    width: parent.width - 40
                    spacing: 8
                    Repeater {
                        model: [
                            { icon: "puzzle", text: qsTr("Streaming extension"), run: () => { sheet.close(); Router.openExtensions() } },
                            { icon: "folder-open", text: qsTr("Folder on this device"), run: () => { sheet.music.addFolder() } },
                            Music.soundCloudLoginAvailable() && !sheet.music.allSources.some(s => s.key === ":soundcloud")
                                ? { icon: "cloud", text: "SoundCloud", run: () => { sheet.close(); sheet.music.pick(":soundcloud") } } : null
                        ].filter(x => x)
                        AbstractButton {
                            id: kind
                            required property var modelData
                            width: Theme.compact ? (parent.width - 8) / 2 : (parent.width - 16) / 3
                            height: 84
                            hoverEnabled: !Theme.touch
                            onClicked: modelData.run()
                            background: Rectangle {
                                radius: Theme.radiusLg
                                color: kind.hovered ? Theme.surface3 : Theme.surface2
                                border.width: sheet.adding ? 1 : 0
                                border.color: Theme.alpha(Theme.accent, 0.5)
                            }
                            Icon { x: 14; y: 14; name: kind.modelData.icon; size: 20; color: Theme.text }
                            Text {
                                x: 14
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 12
                                width: parent.width - 28
                                text: kind.modelData.text
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
                Item { width: 1; height: 8 }
            }
        }
    }

    property bool dragging: false

    Component {
        id: sourceRow
        Item {
            id: row
            required property string key
            required property int index
            readonly property var source: sheet.music ? sheet.music.sourceOf(key) : null
            readonly property bool on: !!sheet.music && sheet.music.off.indexOf(key) < 0
            readonly property bool first: !!sheet.music && sheet.music.live.length > 0 && sheet.music.live[0].key === key
            readonly property bool bad: !!sheet.music && !!sheet.music.failing && sheet.music.failing.key === key
            readonly property bool expanded: sheet.expandedKey === key && !sheet.dragging
            property real shift: 0
            property bool held: false
            width: list.width
            height: 64 + (expanded ? settings.implicitHeight + 8 : 0)
            z: held ? 2 : 1
            visible: !!source
            transform: Translate { y: row.shift }
            Behavior on height { enabled: !sheet.dragging; NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }

            Rectangle {
                anchors.fill: parent
                radius: Theme.radiusLg
                color: row.held ? Theme.surface3 : row.expanded ? Theme.surface2 : "transparent"
                border.width: row.held ? 1 : 0
                border.color: Theme.borderStrong
            }
            MouseArea {
                width: parent.width
                height: 64
                cursorShape: Qt.PointingHandCursor
                onClicked: sheet.expandedKey = row.expanded ? "" : row.key
            }
            // The handle: drag up or down.
            Item {
                id: grip
                width: 40
                height: 64
                Icon { anchors.centerIn: parent; name: "grip-vertical"; size: 18; color: Theme.textFaint }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    preventStealing: true
                    property real lastY: 0
                    onPressed: (m) => {
                        lastY = mapToItem(list, m.x, m.y).y
                        row.shift = 0
                        row.held = true
                        sheet.dragging = true
                    }
                    onPositionChanged: (m) => {
                        const y = mapToItem(list, m.x, m.y).y
                        row.shift += y - lastY
                        lastY = y
                        const i = row.index
                        const next = i + 1 < rows.count ? rowRepeater.itemAt(i + 1) : null
                        const prev = i > 0 ? rowRepeater.itemAt(i - 1) : null
                        if (next && row.shift > next.height / 2) {
                            rows.move(i, i + 1, 1)
                            row.shift -= next.height + list.spacing
                        } else if (prev && row.shift < -prev.height / 2) {
                            rows.move(i, i - 1, 1)
                            row.shift += prev.height + list.spacing
                        }
                    }
                    onReleased: finish()
                    onCanceled: finish()
                    function finish() {
                        row.held = false
                        row.shift = 0
                        sheet.dragging = false
                        sheet.commit()
                    }
                }
            }
            Rectangle {
                x: 44
                y: 28
                width: 8; height: 8; radius: 4
                color: row.bad ? Theme.warning : row.source ? row.source.color : "transparent"
                opacity: row.on ? 1 : 0.35
            }
            Column {
                x: 62
                y: 13
                width: parent.width - x - toggle.width - 20
                spacing: 2
                Text {
                    width: parent.width
                    text: row.source ? row.source.name : ""
                    color: row.on ? Theme.text : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    text: !row.on ? qsTr("Off") : row.bad ? qsTr("Not answering") : row.first ? qsTr("Answers first")
                        : row.key === "files" ? (sheet.music.folders.length === 0 ? qsTr("No folders") : sheet.music.folders.length === 1 ? qsTr("1 folder") : qsTr("%1 folders").arg(sheet.music.folders.length))
                        : row.key === "saved" ? (sheet.music.saved.length === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(sheet.music.saved.length))
                        : row.source ? row.source.caps.join(" · ") : ""
                    color: row.bad ? Theme.warning : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    elide: Text.ElideRight
                }
            }
            Toggle {
                id: toggle
                anchors.right: parent.right
                anchors.rightMargin: 12
                y: (64 - height) / 2
                checked: row.on
                Accessible.name: row.source ? row.source.name : ""
                onToggled: sheet.music.setOn(row.key, checked)
            }

            // Its settings.
            Column {
                id: settings
                visible: row.expanded
                x: 62
                y: 64
                width: parent.width - x - 14
                spacing: 8
                // Your files: the folders.
                Repeater {
                    model: row.expanded && row.key === "files" ? sheet.music.folders : []
                    Item {
                        required property string modelData
                        width: settings.width
                        height: 32
                        Icon { anchors.verticalCenter: parent.verticalCenter; name: "folder-open"; size: 16; color: Theme.textMuted }
                        Text {
                            x: 24
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - 40
                            text: sheet.music.folderName(modelData)
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            elide: Text.ElideMiddle
                        }
                        IconButton {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "x"
                            tip: qsTr("Remove")
                            onClicked: App.setSetting("musicFolders", sheet.music.folders.filter(f => f !== modelData))
                        }
                    }
                }
                Flow {
                    width: settings.width
                    spacing: 8
                    ScButton {
                        visible: row.key === "files"
                        compact: true
                        iconName: "plus"
                        text: qsTr("Add a folder")
                        onClicked: sheet.music.addFolder()
                    }
                    ScButton {
                        visible: row.key === "files" && sheet.music.folders.length > 0
                        compact: true
                        variant: "ghost"
                        iconName: "refresh-cw"
                        text: qsTr("Look again")
                        onClicked: sheet.music.loadFiles()
                    }
                    ScButton {
                        visible: row.key === "saved"
                        compact: true
                        iconName: "chevron-right"
                        iconAfter: true
                        text: qsTr("Open")
                        onClicked: { sheet.close(); sheet.music.pick(row.key) }
                    }
                    ScButton {
                        visible: row.key === ":soundcloud"
                        compact: true
                        iconName: "chevron-right"
                        iconAfter: true
                        text: Music.soundCloudUser() || qsTr("Open")
                        onClicked: { sheet.close(); sheet.music.pick(row.key) }
                    }
                    Row {
                        visible: !!row.source && row.source.kind === "extension" && sheet.music.hasApp(row.key)
                        height: 32
                        spacing: 10
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Home view")
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                        }
                        Toggle {
                            anchors.verticalCenter: parent.verticalCenter
                            checked: sheet.music.appOff.indexOf(row.key) < 0
                            Accessible.name: qsTr("Home view")
                            onToggled: sheet.music.setAppOn(row.key, checked)
                        }
                    }
                    ScButton {
                        visible: !!row.source && row.source.kind === "extension"
                        compact: true
                        iconName: "puzzle"
                        text: qsTr("Extension settings")
                        onClicked: { sheet.close(); Router.openExtensions() }
                    }
                    ScButton {
                        visible: row.bad
                        compact: true
                        variant: "ghost"
                        iconName: "refresh-cw"
                        text: qsTr("Retry")
                        onClicked: sheet.music.ask(row.key)
                    }
                }
            }
        }
    }
}
