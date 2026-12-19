import QtQuick
import Scancore

// The TV's sections along the top: the phone's floating bar at the top of
// the screen. The section shown is a white pill with its name, the others
// icons; with the remote on the bar the one it is on opens out with its
// name too. Search beside it, the profile at the right.
FocusScope {
    id: bar
    width: parent ? parent.width : 1920
    height: 168

    property string current: "home"
    // Hidden while a page scrolls its rows (it comes back at the top).
    property bool shown: true
    readonly property var tabs: [
        { key: "home", label: qsTr("Home"), icon: "house" },
        { key: "comics", label: qsTr("Comics"), icon: "book-open" },
        { key: "novels", label: qsTr("Novels"), icon: "book-text" },
        { key: "anime", label: qsTranslate("ShowsPage", "Shows"), icon: "tv" },
        { key: "music", label: qsTr("Music"), icon: "volume-2" },
        { key: "library", label: qsTr("Library"), icon: "library" }
    ]
    // Where the remote is on the bar: a tab, "search" or "profile".
    property int focusIndex: 0
    readonly property int count: tabs.length + 2
    readonly property bool engaged: activeFocus

    signal navigate(string key)
    signal openProfile()
    // Down from the bar: the page's first control.
    signal leave()

    function enterBar(key) {
        const i = key === "search" ? tabs.length : tabs.findIndex(t => t.key === (key || current))
        focusIndex = Math.max(0, i)
        stopAt(focusIndex).forceActiveFocus()
    }
    function stopAt(i) {
        return i < tabs.length ? tabRepeater.itemAt(i) : i === tabs.length ? searchOrb : avatarStop
    }
    function step(d) {
        const n = Math.max(0, Math.min(count - 1, focusIndex + d))
        focusIndex = n
        stopAt(n).forceActiveFocus()
    }

    opacity: shown ? 1 : 0
    visible: opacity > 0
    enabled: shown
    transform: Translate { y: bar.shown ? 0 : -40 }
    Behavior on opacity { NumberAnimation { duration: Tv.settle; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive } }

    Keys.onPressed: (event) => {
        switch (event.key) {
        case Qt.Key_Left: step(-1); break
        case Qt.Key_Right: step(1); break
        case Qt.Key_Down: leave(); break
        case Qt.Key_Up: break
        default: return
        }
        event.accepted = true
    }

    TvLockup { x: 96; y: 66 }

    Row {
        id: middle
        anchors.horizontalCenter: parent.horizontalCenter
        y: 44
        spacing: 14

        Rectangle {
            id: capsule
            width: tabsRow.width + 16
            height: 80
            radius: 40
            color: Tv.surface
            border.width: 1.5
            border.color: Tv.borderStrong
            Behavior on width { NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }

            Row {
                id: tabsRow
                x: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater {
                    id: tabRepeater
                    model: bar.tabs
                    TvControl {
                        id: tab
                        required property var modelData
                        required property int index
                        readonly property bool isCurrent: bar.current === modelData.key
                        readonly property bool open: isCurrent || focused
                        // The one white thing: the tab the remote is on,
                        // else (the remote elsewhere) the section shown.
                        readonly property bool lit: focused || (isCurrent && !bar.engaged)
                        width: open ? tabLabel.implicitWidth + 28 + 12 + 24 + 28 : 62
                        height: 62
                        onActiveFocusChanged: if (activeFocus) bar.focusIndex = index
                        onActivated: bar.navigate(modelData.key)
                        Behavior on width { NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                        Rectangle {
                            anchors.fill: parent
                            radius: 31
                            color: tab.lit ? Tv.focus : tab.open ? Tv.surface3 : "transparent"
                            scale: tab.pressedNow ? 0.94 : 1
                            Behavior on color { ColorAnimation { duration: Tv.quick } }
                            Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
                        }
                        Item {
                            anchors.fill: parent
                            clip: true
                            Icon {
                                x: tab.open ? 24 : 17
                                anchors.verticalCenter: parent.verticalCenter
                                name: tab.modelData.icon
                                size: 28
                                color: tab.lit ? Tv.focusInk : tab.open ? Tv.text : Tv.textMuted
                                Behavior on x { NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                            }
                            Text {
                                id: tabLabel
                                x: 24 + 28 + 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: tab.modelData.label
                                color: tab.lit ? Tv.focusInk : Tv.text
                                opacity: tab.open ? 1 : 0
                                font.family: Tv.sans
                                font.pixelSize: 23
                                font.weight: Font.DemiBold
                                font.variableAxes: ({ "wght": 600 })
                                Behavior on opacity { NumberAnimation { duration: Tv.quick } }
                            }
                        }
                    }
                }
            }
        }

        TvControl {
            id: searchOrb
            width: 80
            height: 80
            readonly property bool isCurrent: bar.current === "search"
            readonly property bool lit: focused || (isCurrent && !bar.engaged)
            onActiveFocusChanged: if (activeFocus) bar.focusIndex = bar.tabs.length
            onActivated: bar.navigate("search")
            Rectangle {
                anchors.fill: parent
                radius: 40
                color: searchOrb.lit ? Tv.focus : searchOrb.isCurrent ? Tv.surface3 : Tv.surface
                border.width: 1.5
                border.color: searchOrb.lit ? Tv.focus : Tv.borderStrong
                scale: searchOrb.pressedNow ? 0.94 : 1
                Behavior on color { ColorAnimation { duration: Tv.quick } }
                Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
                Icon { anchors.centerIn: parent; name: "search"; size: 30; color: searchOrb.lit ? Tv.focusInk : Tv.text }
            }
        }
    }

    TvControl {
        id: avatarStop
        x: bar.width - 96 - 56
        y: 62
        width: 56
        height: 56
        onActiveFocusChanged: if (activeFocus) bar.focusIndex = bar.count - 1
        onActivated: bar.openProfile()
        TvAvatar {
            anchors.fill: parent
            size: 56
            profile: Profiles.list.find(p => p.active) || ({})
            scale: avatarStop.focused ? 1.08 : 1
            Behavior on scale { NumberAnimation { duration: Tv.ms(200); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            TvRing { on: avatarStop.focused; radius: 28 }
        }
    }
}
