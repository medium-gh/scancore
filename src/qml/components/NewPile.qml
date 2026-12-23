import QtQuick
import QtQuick.Controls.Basic
import Scancore

// What came out of the titles in the library since they were last looked at:
// how many, and the first covers in a pile. A tap deals them out where it
// stands, into rows that each open their page or go on with it at once.
Item {
    id: pile
    // Library.fresh()'s titles.
    property var items: []
    // The ones on the tile: they stay on it while it leaves.
    property var held: []
    onItemsChanged: {
        if (items.length || !held.length || !visible || Motion.reduced) { leave.stop(); gone = 0; held = items }
        else leave.restart()
        if (!items.length) open = false
    }
    Component.onCompleted: held = items
    readonly property bool hasContent: held.length > 0
    readonly property int most: 5
    readonly property int rows: Math.min(held.length, most)
    readonly property int over: held.length - rows
    readonly property int total: held.reduce((sum, it) => sum + (Number(it.count) || 1), 0)

    property bool open: false
    property real dealt: open ? 1 : 0
    readonly property var glide: [0.05, 0.7, 0.1, 1, 1, 1]
    Behavior on dealt { NumberAnimation { duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: pile.glide } }
    // Its going, once there is nothing new left.
    property real gone: 0
    SequentialAnimation {
        id: leave
        NumberAnimation { target: pile; property: "gone"; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
        ScriptAction { script: { pile.held = pile.items; pile.gone = 0 } }
    }

    readonly property real by: Math.max(1, Theme.textScale)
    readonly property int headHeight: Math.round(58 * by)
    readonly property int rowHeight: Math.round(68 * by)
    readonly property int shut: Math.round(100 * by)
    readonly property int opened: headHeight + rows * rowHeight + (over > 0 ? 48 : 8)
    width: parent ? parent.width : 400
    height: Math.round((shut + (opened - shut) * dealt) * (1 - gone))
    opacity: 1 - gone
    clip: gone > 0

    // The first names, as many as there is room for.
    FontMetrics { id: metrics; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
    readonly property string names: {
        const titles = held.map(it => it.title || ""), room = panel.width - 32 - pileWidth - 12
        const said = (n) => titles.length === 2 && n === 2 ? qsTr("%1 and %2").arg(titles[0]).arg(titles[1])
            : titles.length <= n ? titles.join(", ") : qsTr("%1 and %2 more").arg(titles.slice(0, n).join(", ")).arg(titles.length - n)
        for (let n = Math.min(3, titles.length); n > 1; --n)
            if (metrics.advanceWidth(said(n)) <= room) return said(n)
        return said(1)
    }
    readonly property real pileWidth: 56 + 14 * Math.min(2, Math.max(0, held.length - 1))

    Rectangle {
        id: panel
        x: Theme.gutter
        width: parent.width - 2 * Theme.gutter
        height: parent.height
        radius: Theme.radiusXl
        color: Theme.glass ? "transparent" : lid.pressed && !pile.open || lid.hovered && !pile.open ? Theme.surface2 : Theme.surface
        GlassCard { radius: parent.radius; hovered: (lid.pressed || lid.hovered) && !pile.open }
        scale: lid.pressed && !pile.open ? 0.985 : 1
        clip: pile.dealt > 0 && pile.dealt < 1
        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
        Behavior on color { ColorAnimation { duration: Motion.fast } }

        // Shut: all of it opens. Open: its head shuts it.
        AbstractButton {
            id: lid
            width: parent.width
            height: pile.open ? pile.headHeight : parent.height
            hoverEnabled: !Theme.touch
            focusPolicy: Qt.TabFocus
            Accessible.name: number.text + (pile.open ? "" : ": " + pile.names)
            Accessible.role: Accessible.Button
            onClicked: pile.open = !pile.open
            background: null
            contentItem: null
            Rectangle {
                visible: lid.visualFocus
                anchors.fill: parent
                radius: panel.radius
                color: "transparent"
                border.width: 2
                border.color: Theme.accent
            }
        }
        Text {
            id: number
            x: 16
            y: Math.round((26 - 11 * pile.dealt) * pile.by)
            text: qsTr("%1 new").arg(pile.total)
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Math.round(22 * Theme.textScale)
            font.weight: Font.DemiBold
            font.letterSpacing: -0.2
        }
        Text {
            x: 16
            y: Math.round(56 * pile.by)
            width: panel.width - 32 - pile.pileWidth - 12
            visible: opacity > 0
            opacity: pile.open ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            text: pile.names
            textFormat: Text.PlainText
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            elide: Text.ElideRight
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 4
            y: Math.round((pile.headHeight - height) / 2)
            visible: opacity > 0
            enabled: pile.open
            opacity: pile.open ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.normal } }
            AbstractButton {
                id: clear
                height: 44
                width: clearText.implicitWidth + 24
                focusPolicy: Qt.TabFocus
                Accessible.name: clearText.text
                onClicked: { pile.open = false; Library.markAllSeen() }
                background: Rectangle { visible: clear.visualFocus; radius: 8; color: "transparent"; border.width: 2; border.color: Theme.accent }
                contentItem: Item {
                    Text {
                        id: clearText
                        anchors.centerIn: parent
                        text: qsTr("Clear")
                        color: clear.pressed || clear.hovered ? Theme.text : Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.DemiBold
                    }
                }
            }
            IconButton {
                diameter: 44
                iconSize: 20
                iconName: "chevron-up"
                tip: qsTr("Close")
                onClicked: pile.open = false
            }
        }

        // ------------------------------------------------ the rows
        Repeater {
            model: pile.most
            Item {
                id: slot
                required property int index
                readonly property var one: pile.held[index] || null
                // The first three lie in the pile.
                readonly property bool piled: index < 3
                visible: !!one && (piled || pile.dealt > 0)
                width: panel.width
                height: pile.rowHeight
                y: pile.headHeight + index * pile.rowHeight
                z: pile.most - index
                // Dealt one after the other.
                property real flown: pile.open ? 1 : 0
                Behavior on flown {
                    SequentialAnimation {
                        PauseAnimation { duration: Motion.ms(30 * slot.index) }
                        NumberAnimation { duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: pile.glide }
                    }
                }
                property real said: pile.open ? 1 : 0
                Behavior on said {
                    SequentialAnimation {
                        PauseAnimation { duration: pile.open ? Motion.ms(80 + 35 * slot.index) : 0 }
                        NumberAnimation { duration: pile.open ? Motion.normal : Motion.fast; easing.type: Easing.OutCubic }
                    }
                }

                TitleButton {
                    id: line
                    enabled: pile.open
                    anchors.fill: parent
                    item: slot.one || ({})
                    radius: Theme.radiusLg
                    picture: cover
                    onOpened: (it, picture) => { Library.markSeen(it.id); Router.openSeries(it, picture) }
                    background: Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        radius: Theme.radiusLg
                        color: Theme.surface2
                        opacity: line.pressed || line.hovered ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                    }
                    contentItem: Item {
                        opacity: slot.said
                        visible: slot.said > 0
                        Column {
                            x: 72 + 14 * (1 - slot.said)
                            width: go.x - 72 - 8
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text {
                                width: parent.width
                                text: line.item.title || ""
                                textFormat: Text.PlainText
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Math.round(15 * Theme.textScale)
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: slot.one ? [Router.freshLine(slot.one), Number(slot.one.at) > 0 ? App.relativeTime(slot.one.at) : ""].filter(Boolean).join(" · ") : ""
                                textFormat: Text.PlainText
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                                elide: Text.ElideRight
                            }
                        }
                        IconButton {
                            id: go
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            diameter: 44
                            iconSize: 20
                            iconColor: Theme.text
                            iconName: line.item.media === "anime" ? "play-filled" : line.item.media === "novel" ? "book-text" : "book-open"
                            tip: line.item.media === "anime" ? qsTranslate("ResumeCard", "Continue watching") : qsTranslate("ResumeCard", "Continue reading")
                            onClicked: { Library.markSeen(line.item.id); Router.resume(line.item) }
                        }
                    }
                }
                // Its cover: from its place in the pile to its row.
                Item {
                    id: card
                    readonly property real f: slot.piled ? slot.flown : 1
                    readonly property real small: [1, 50 / 56, 44 / 56][slot.index] || 1
                    readonly property real pileX: panel.width - 16 - 56 - 14 * slot.index
                    readonly property real pileY: (pile.shut - 80 * small) / 2 - slot.y
                    width: 56 * small + (42 - 56 * small) * f
                    height: 80 * small + (58 - 80 * small) * f
                    x: pileX + (16 - pileX) * f + (slot.piled ? 0 : 14 * (1 - slot.said))
                    y: pileY + ((pile.rowHeight - 58) / 2 - pileY) * f
                    opacity: slot.piled ? 1 : slot.said
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -3
                        radius: cover.radius + 3
                        color: Theme.palette.surface
                        opacity: 1 - card.f
                        visible: opacity > 0 && slot.index < pile.rows - 1
                    }
                    Cover {
                        id: cover
                        anchors.fill: parent
                        // (Decoded once, whatever its size on the way.)
                        decodeWidth: 56
                        radius: Math.round(9 * Theme.roundness)
                        source: slot.one ? slot.one.cover || "" : ""
                        referer: line.referer
                    }
                }
            }
        }
        AbstractButton {
            id: all
            visible: pile.over > 0 && pile.dealt > 0
            enabled: pile.open
            opacity: pile.dealt
            y: pile.headHeight + pile.rows * pile.rowHeight
            width: parent.width
            height: 44
            focusPolicy: Qt.TabFocus
            Accessible.name: allText.text
            onClicked: Router.openUpdates()
            background: Rectangle { visible: all.visualFocus; radius: 12; color: "transparent"; border.width: 2; border.color: Theme.accent }
            contentItem: Item {
                Text {
                    id: allText
                    x: 72
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("%1 more").arg(pile.over)
                    color: all.pressed || all.hovered ? Theme.text : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                }
                Icon {
                    anchors.right: parent.right
                    anchors.rightMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron-right"
                    size: 20
                    color: Theme.textMuted
                }
            }
        }
    }
}
