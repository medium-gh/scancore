import QtQuick
import Scancore

// The Shows page's top card: a few titles in turn, a poster card on phones
// and a wide backdrop on larger screens, with Watch and Details. Swipe or
// tap a dot for another; hovering pauses it.
// items: [{title, kicker, meta, overview, wide, tall, open(), watch()}]
Item {
    id: spot
    property var items: []
    property bool loading: false
    property int index: 0
    readonly property var current: items.length ? items[Math.min(index, items.length - 1)] : null
    readonly property bool phone: Theme.compact
    onItemsChanged: index = 0
    // The next one's logo, ready for its turn.
    property Task logoTask: null
    Timer {
        interval: 1500
        running: spot.visible && spot.items.length > 1 && spot.index >= 0
        onTriggered: {
            const next = spot.items[(spot.index + 1) % spot.items.length].logo
            const known = next ? Shows.knownLogo(next) : ({ none: true })
            spot.logoTask = known.url || known.none ? null : Shows.logo(next)
        }
    }

    width: parent ? parent.width : 800
    height: items.length || loading ? card.height + (phone ? dots.height + 14 : 0) : 0
    visible: height > 0

    function show(i) {
        if (!items.length) return
        index = (i + items.length) % items.length
        timer.restart()
    }
    Timer {
        id: timer
        interval: 8000
        repeat: true
        running: spot.items.length > 1 && spot.visible && !Motion.reduced && !hover.hovered && !swipe.active
        onTriggered: spot.show(spot.index + 1)
    }

    Item {
        id: card
        x: Theme.gutter
        width: parent.width - 2 * Theme.gutter
        height: spot.phone ? Math.round(Math.min(width * 1.32, Math.max(420, (spot.parent?.height || 800) * 0.62)))
                           : Math.round(Math.max(340, Math.min(520, width * 0.42)))

        HoverHandler { id: hover; enabled: !Theme.touch }
        DragHandler {
            id: swipe
            target: null
            yAxis.enabled: false
            dragThreshold: 14
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            property real lastX: 0
            onTranslationChanged: if (active) lastX = translation.x
            onActiveChanged: {
                if (active) { lastX = 0; return }
                if (Math.abs(lastX) > 50) spot.show(spot.index + (lastX < 0 ? 1 : -1))
            }
        }
        TapHandler { onTapped: spot.current?.open() }

        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusXl
            color: Theme.surface
            visible: !spot.current
        }
        Repeater {
            model: spot.items
            Cover {
                required property var modelData
                required property int index
                anchors.fill: parent
                radius: Theme.radiusXl
                source: spot.phone ? (modelData.tall || modelData.wide || "") : (modelData.wide || modelData.tall || "")
                opacity: index === spot.index ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: Motion.ms(700); easing.type: Easing.InOutQuad } }
            }
        }
        // Darkens toward the text so it reads on any picture.
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusXl
            gradient: Gradient {
                GradientStop { position: spot.phone ? 0.38 : 0.3; color: "transparent" }
                GradientStop { position: spot.phone ? 0.72 : 0.8; color: Qt.rgba(0, 0, 0, 0.6) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.92) }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusXl
            visible: !spot.phone
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.62) }
                GradientStop { position: 0.6; color: "transparent" }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusXl
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.08)
        }

        Column {
            id: heroText
            anchors.bottom: parent.bottom
            anchors.bottomMargin: spot.phone ? 22 : 36
            x: spot.phone ? 20 : 40
            width: spot.phone ? parent.width - 40 : Math.min(560, parent.width - 80)
            spacing: spot.phone ? 10 : 12
            visible: !!spot.current
            onVisibleChanged: reveal.restart()
            Connections { target: spot; function onIndexChanged() { reveal.restart() } }
            NumberAnimation { id: reveal; target: heroText; property: "opacity"; from: 0.2; to: 1; duration: Motion.page; easing.type: Easing.OutCubic }

            Text {
                width: parent.width
                horizontalAlignment: spot.phone ? Text.AlignHCenter : Text.AlignLeft
                text: spot.current?.kicker || ""
                visible: text.length > 0
                color: Qt.rgba(1, 1, 1, 0.72)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                font.weight: Font.Bold
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 1.4
            }
            Item {
                width: parent.width
                height: art.ready ? art.height + 4 : name.height
            TitleLogo {
                id: art
                of: spot.current?.logo || null
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 4
                x: spot.phone ? (parent.width - width) / 2 : 0
                mostWidth: spot.phone ? parent.width * 0.82 : 460
                mostHeight: spot.phone ? 120 : 150
                area: spot.phone ? 27000 : 46000
            }
            Text {
                id: name
                anchors.bottom: parent.bottom
                opacity: art.titleShown
                width: parent.width
                horizontalAlignment: spot.phone ? Text.AlignHCenter : Text.AlignLeft
                text: spot.current?.title || ""
                color: "white"
                font.family: Theme.fontDisplay
                font.pixelSize: spot.phone ? 30 : 46
                font.weight: Font.Bold
                font.letterSpacing: -0.8
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                lineHeight: 0.95
            }
            }
            Text {
                width: parent.width
                horizontalAlignment: spot.phone ? Text.AlignHCenter : Text.AlignLeft
                text: [art.rest, spot.current?.meta || ""].filter(Boolean).join("  ·  ")
                visible: text.length > 0
                color: Qt.rgba(1, 1, 1, 0.78)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: !spot.phone && text.length > 0
                text: spot.current?.overview || ""
                color: Qt.rgba(1, 1, 1, 0.78)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                lineHeight: 1.15
            }
            Item { width: 1; height: 4 }
            Row {
                anchors.horizontalCenter: spot.phone ? parent.horizontalCenter : undefined
                spacing: 10
                HeroButton {
                    filled: true
                    iconName: "play"
                    label: qsTr("Watch")
                    onClicked: spot.current?.watch()
                }
                HeroButton {
                    iconName: "info"
                    label: qsTr("Details")
                    onClicked: spot.current?.open()
                }
            }
        }

        Row {
            visible: !spot.phone && spot.items.length > 1
            anchors.right: parent.right
            anchors.rightMargin: 36
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 44
            spacing: 7
            Repeater { model: spot.items.length; Dot { light: true } }
        }
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusXl
            color: Theme.surface
            visible: spot.loading && !spot.items.length
            SequentialAnimation on opacity {
                running: parent.visible
                loops: Animation.Infinite
                NumberAnimation { from: 1; to: 0.55; duration: 800; easing.type: Easing.InOutSine }
                NumberAnimation { from: 0.55; to: 1; duration: 800; easing.type: Easing.InOutSine }
            }
        }
    }

    Row {
        id: dots
        visible: spot.phone && spot.items.length > 1
        anchors.horizontalCenter: parent.horizontalCenter
        y: card.height + 14
        height: 6
        spacing: 6
        Repeater { model: spot.items.length; Dot {} }
    }

    component Dot: Rectangle {
        required property int index
        property bool light: false
        readonly property bool active: index === spot.index
        width: active ? 20 : 6
        height: 6
        radius: 3
        color: light ? Qt.rgba(1, 1, 1, active ? 0.95 : 0.4) : Theme.alpha(Theme.text, active ? 0.9 : 0.25)
        Behavior on width { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent; anchors.margins: -8; cursorShape: Qt.PointingHandCursor; onClicked: spot.show(parent.index) }
    }

    // White or glassy pill: reads the same on any picture and in any theme.
    component HeroButton: Rectangle {
        id: hb
        property bool filled: false
        property string iconName
        property string label
        signal clicked()
        width: row.width + 40
        height: spot.phone ? 44 : 46
        radius: height / 2
        color: filled ? (area.pressed ? "#dcdcdc" : "white") : Qt.rgba(1, 1, 1, area.pressed ? 0.28 : area.containsMouse ? 0.24 : 0.18)
        border.width: filled ? 0 : 1
        border.color: Qt.rgba(1, 1, 1, 0.22)
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 8
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: hb.iconName
                size: 18
                color: hb.filled ? "black" : "white"
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: hb.label
                color: hb.filled ? "black" : "white"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
            }
        }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: hb.clicked()
        }
    }
}
