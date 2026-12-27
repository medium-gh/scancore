import QtQuick
import Scancore

// The parts of a title's page: words in a row, the open one lit with a line
// under it, the plate where the remote is. More than fit slide along.
//   names: [{ key, label }]
Item {
    id: bar
    property var names: []
    property string open
    signal arrived(int index)
    signal picked(string key)
    readonly property int count: names.length
    function stop(i) { return stops.itemAt(i) }

    readonly property int pad: 26
    // The one to keep in sight.
    property int at: 0
    readonly property real shift: {
        const s = stops.itemAt(at)
        if (!s || row.width <= width + 2 * pad) return 0
        return Math.max(0, Math.min(row.width - width - pad, s.x - width / 2 + s.width / 2))
    }
    implicitHeight: 60
    implicitWidth: row.width - 2 * pad

    Item {
        // (Room for the plate of the first and the last.)
        x: -bar.pad
        width: Math.min(row.width, bar.width + 2 * bar.pad)
        height: parent.height
        clip: row.width > width
        Row {
            id: row
            x: -bar.shift
            Behavior on x { NumberAnimation { duration: Tv.move; easing.type: Easing.OutCubic } }
            Repeater {
                id: stops
                model: bar.names.length
                TvControl {
                    id: tab
                    required property int index
                    readonly property var modelData: bar.names[index] || ({})
                    readonly property bool on: bar.open === modelData.key
                    width: word.implicitWidth + 2 * bar.pad
                    height: 60
                    Accessible.role: Accessible.PageTab
                    Accessible.name: word.text
                    Accessible.selected: on
                    onActiveFocusChanged: if (activeFocus) { bar.at = index; bar.arrived(index) }
                    onActivated: bar.picked(modelData.key)
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: Tv.focus
                        opacity: tab.focused ? 1 : 0
                        scale: tab.pressedNow ? 0.96 : 1
                        Behavior on opacity { NumberAnimation { duration: Tv.quick } }
                        Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
                    }
                    Text {
                        id: word
                        anchors.centerIn: parent
                        text: tab.modelData.label || ""
                        color: tab.focused ? Tv.focusInk : tab.on ? Tv.text : Tv.textMuted
                        font.family: Tv.sans
                        font.pixelSize: 26
                        font.weight: Font.DemiBold
                        font.variableAxes: ({ "wght": 600 })
                        Behavior on color { ColorAnimation { duration: Tv.quick } }
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 53
                        width: 30
                        height: 4
                        radius: 2
                        color: Tv.text
                        opacity: tab.on && !tab.focused && bar.names.length > 1 ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Tv.quick } }
                    }
                }
            }
        }
    }
}
