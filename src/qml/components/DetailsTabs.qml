import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The one row under a details page's top: its parts as words with a line
// under the one showing, and what the list offers at the right. The page
// keeps it in sight under its bar as it scrolls.
Item {
    id: bar
    // [{key, label, count, choice}]: a choice is pressed again to change what
    // it lists.
    property var model: []
    property string current: ""
    property real sides: Theme.gutter
    // Over the list rather than in its place: it needs a ground.
    property bool stuck: false
    // In the player: its own greys, whatever the theme.
    property bool dark: false
    property color ink: dark ? PlayerLook.text : Theme.text
    property color faint: dark ? PlayerLook.quiet : Theme.textFaint
    property color ground: Theme.base
    // From one side to the other.
    property bool edgeToEdge: Theme.compact
    default property alias tools: toolRow.data
    signal picked(string key)
    signal chosen(string key, Item anchor)

    implicitHeight: 48
    width: parent ? parent.width : 400

    // The counts go where there is no room for every word with them, then the
    // words stand closer, and at last they get smaller, if that shows them all.
    property bool tight: false
    property real gap: roomy
    readonly property int full: Math.round(15 * Theme.textScale)
    property int size: full
    onFullChanged: Qt.callLater(fit)
    readonly property real roomy: edgeToEdge ? 20 : 26
    // After the last word: nothing much before the tools.
    readonly property real tail: toolRow.width > 0 ? 4 : sides
    onTailChanged: Qt.callLater(fit)
    function fit() {
        const gaps = Math.max(1, each.count - 1)
        let bare = sides + tail, extra = 0
        for (let i = 0; i < each.count; ++i) { bare += each.itemAt(i)?.bare ?? 0; extra += each.itemAt(i)?.extra ?? 0 }
        tight = bare + extra + gaps * roomy > view.width + 1
        const ends = sides + tail, wide = px => ends + Math.ceil((bare - ends) * px / full)
        const fitting = [full, full - 1, full - 2].find(px => wide(px) + gaps * (px < full ? 11 : 12) <= view.width + 1)
        size = fitting || full
        gap = tight ? Math.max(size < full ? 11 : 12, Math.min(roomy, Math.floor((view.width - wide(size)) / gaps))) : roomy
    }

    BarGround {
        anchors.fill: parent
        color: bar.ground
        plain: bar.dark
        visible: bar.stuck
    }
    Rectangle {
        anchors.bottom: parent.bottom
        x: bar.edgeToEdge ? 0 : bar.sides
        width: parent.width - 2 * x
        height: 1
        color: bar.dark ? PlayerLook.line : Theme.border
    }
    // (Presses between the words stay on the row, not on what is under it.)
    MouseArea { anchors.fill: parent; enabled: bar.stuck }

    Flickable {
        id: view
        width: parent.width - (toolRow.width > 0 ? toolRow.width + Math.min(12, Math.max(0, bar.sides - 8)) : 0)
        onWidthChanged: Qt.callLater(bar.fit)
        height: parent.height
        contentWidth: words.width + bar.sides + bar.tail
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentWidth > width + 1
        clip: interactive
        Row {
            id: words
            x: bar.sides
            height: parent.height
            spacing: bar.gap
            Repeater {
                id: each
                model: bar.model
                AbstractButton {
                    id: tab
                    required property var modelData
                    readonly property bool on: bar.current === modelData.key
                    readonly property string number: modelData.count > 0 ? String(modelData.count) : ""
                    height: words.height
                    // (At the words' full size, whichever they have.)
                    readonly property real bare: Math.ceil(whole.advanceWidth) + (modelData.choice ? 18 : 0)
                    readonly property real extra: number ? 4 + count.implicitWidth : 0
                    onBareChanged: Qt.callLater(bar.fit)
                    onExtraChanged: Qt.callLater(bar.fit)
                    width: label.implicitWidth + (modelData.choice ? 18 : 0) + (bar.tight ? 0 : extra)
                    Accessible.name: modelData.label + (number ? " " + number : "")
                    Accessible.role: Accessible.PageTab
                    hoverEnabled: true
                    onClicked: {
                        if (on && modelData.choice) bar.chosen(modelData.key, tab)
                        else bar.picked(modelData.key)
                        if (x + bar.sides < view.contentX) reveal.to = Math.max(0, x)
                        else if (x + width + bar.sides + bar.tail > view.contentX + view.width) reveal.to = x + width + bar.sides + bar.tail - view.width
                        else return
                        reveal.restart()
                    }
                    contentItem: Item {}
                    background: Item {}
                    TextMetrics { id: whole; text: label.text; font.family: Theme.fontSans; font.pixelSize: bar.full; font.weight: Font.DemiBold }
                    Text {
                        id: label
                        anchors.verticalCenter: parent.verticalCenter
                        text: tab.modelData.label
                        color: tab.on || tab.hovered ? bar.ink : bar.faint
                        font.family: Theme.fontSans
                        font.pixelSize: bar.size
                        font.weight: Font.DemiBold
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                    }
                    Text {
                        id: count
                        visible: tab.number.length > 0 && !bar.tight
                        x: label.width + 4
                        anchors.baseline: label.baseline
                        text: tab.number
                        color: bar.faint
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        font.weight: Font.Medium
                        font.features: { "tnum": 1 }
                    }
                    Icon {
                        visible: tab.modelData.choice === true
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chevron-down"
                        size: 14
                        color: label.color
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        height: 2
                        radius: Theme.retro ? 0 : 1
                        width: tab.on ? parent.width : 0
                        color: bar.ink
                        Behavior on width { NumberAnimation { duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.smoothSettle } }
                    }
                }
            }
        }
        // (More of them past the edge.)
        Rectangle {
            parent: view
            anchors.right: parent.right
            width: 28
            height: parent.height - 1
            visible: view.interactive && view.contentX < view.contentWidth - view.width - 2 && (bar.dark || (!Theme.layered && !Theme.glass))
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.alpha(bar.ground, 0) }
                GradientStop { position: 1; color: bar.ground }
            }
        }
        NumberAnimation { id: reveal; target: view; property: "contentX"; duration: Motion.normal; easing.type: Easing.OutCubic }
    }
    Row {
        id: toolRow
        anchors.right: parent.right
        anchors.rightMargin: bar.sides - 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0
    }
}
