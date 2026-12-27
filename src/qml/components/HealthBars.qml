import QtQuick
import Scancore

// A source's last requests as bars, the newest on the right: tall ones it
// answered, short red ones it failed.
Row {
    id: bars
    property var recent: []
    property int count: 20
    property real unit: 3
    readonly property int worked: recent.filter(Boolean).length
    spacing: unit * 0.7
    height: unit * 5.5
    Accessible.role: Accessible.StaticText
    Accessible.name: qsTr("%1 of the last %2 worked").arg(worked).arg(recent.length)
    Repeater {
        model: bars.count
        Rectangle {
            required property int index
            readonly property int at: bars.recent.length - bars.count + index
            readonly property bool known: at >= 0
            readonly property bool good: known && bars.recent[at] === true
            width: bars.unit
            height: bars.height * (known && !good ? 0.55 : 1)
            y: bars.height - height
            radius: width / 2
            color: !known ? Theme.alpha(Theme.text, 0.1) : good ? Theme.alpha(Theme.text, 0.55) : Theme.danger
        }
    }
}
