import QtQuick
import QtQuick.Controls.Basic
import Scancore

// What to do with the rows picked from a list: one bar over the page's foot,
// where a phone has its tabs (which step aside for it: the page's
// `takesBar`). How many are picked, and a button for each thing, by name
// where there is room for that.
// actions: [{text, run, icon, enabled, visible}].
Item {
    id: bar
    property bool open: false
    property int count: 0
    property var actions: []
    // Said until something is picked.
    property string hint: Theme.touch ? qsTr("Tap to pick · hold for a range") : qsTr("Click to pick · Shift+click for a range")
    readonly property var offered: actions.filter(a => a && a.visible !== false)
    readonly property bool overTabs: Router.shell?.barCarries ?? false
    // The room it takes from the end of the list (the tabs' is there already).
    readonly property real room: open && !overTabs ? tall + 24 : 0
    readonly property real tall: Theme.compact ? 64 : 56
    signal closed()

    height: tall + (overTabs ? 18 + (Router.shell?.bottomInset ?? 0) : (Theme.compact ? 14 : 20) + GlassScene.clearance + (Router.shell?.playerRoom ?? 0))
    anchors.bottom: parent ? parent.bottom : undefined
    z: 7
    visible: at > 0.01
    enabled: open
    property real at: open ? 1 : 0
    Behavior on at { enabled: !Motion.reduced; NumberAnimation { duration: bar.open ? Motion.slow : Motion.fast; easing.type: Easing.BezierSpline; easing.bezierCurve: bar.open ? Motion.decelerate : Motion.standard } }

    // (As behind the tabs: the list goes away under it.)
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: parent.height + 40
        visible: !Theme.layered && !Theme.glass && !Theme.eink
        opacity: bar.at
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.alpha(Theme.base, 0) }
            GradientStop { position: 0.62; color: Theme.alpha(Theme.base, 0.92) }
            GradientStop { position: 1; color: Theme.alpha(Theme.base, 0.92) }
        }
    }
    Shadow { target: ground; lift: 0.6; opacity: strength * 0.78 * ground.opacity; visible: !Theme.glass }
    SurfacePanel {
        id: ground
        readonly property real most: bar.width - 2 * (Theme.compact ? 14 : Theme.gutter)
        // (Without room for the names there are the icons.)
        readonly property bool worded: !Theme.compact && 56 + said.implicitWidth + 28 + named.implicitWidth + 10 <= most
        width: Theme.compact ? most : Math.min(most, Math.max(360, 56 + said.implicitWidth + 28 + (worded ? named.implicitWidth : bar.offered.length * 44) + 10))
        height: bar.tall
        anchors.horizontalCenter: parent.horizontalCenter
        y: (1 - bar.at) * (height + 30)
        opacity: Math.min(1, bar.at * 1.6)
        radius: Theme.pill(height)
        inPage: true
        fill: Theme.alpha(Theme.surface, 0.97)
        border.width: 1
        border.color: Theme.borderStrong
        // (Nothing under it is pressed.)
        MouseArea { anchors.fill: parent; hoverEnabled: true }

        IconButton {
            id: leave
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            diameter: 44
            iconSize: 20
            iconName: "x"
            tip: qsTr("Cancel")
            onClicked: bar.closed()
        }
        Text {
            id: said
            anchors.left: leave.right
            anchors.leftMargin: 4
            anchors.right: bar.count > 0 ? tools.left : parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: bar.count > 0 ? qsTr("%1 picked").arg(bar.count) : bar.hint
            elide: Text.ElideRight
            color: bar.count > 0 ? Theme.text : Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: bar.count > 0 ? Font.DemiBold : Font.Normal
            font.features: { "tnum": 1 }
        }
        Item {
            id: tools
            anchors.right: parent.right
            anchors.rightMargin: ground.worded ? 10 : 8
            height: parent.height
            width: ground.worded ? named.implicitWidth : plain.implicitWidth
            opacity: bar.count > 0 ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            Row {
                id: plain
                visible: !ground.worded
                anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: bar.offered
                    IconButton {
                        required property var modelData
                        diameter: 44
                        iconSize: 20
                        iconColor: Theme.text
                        iconName: modelData.icon || ""
                        tip: modelData.text
                        enabled: modelData.enabled !== false
                        onClicked: modelData.run(this)
                    }
                }
            }
            Row {
                id: named
                visible: ground.worded
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Repeater {
                    model: Theme.compact ? [] : bar.offered
                    ScButton {
                        required property var modelData
                        variant: modelData.primary ? "primary" : "secondary"
                        iconName: modelData.icon || ""
                        text: modelData.text
                        enabled: modelData.enabled !== false
                        onClicked: modelData.run(this)
                    }
                }
            }
        }
    }
}
