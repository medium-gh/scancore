import QtQuick
import Scancore

// The words a page can show one of (All, Comics, Novels…), under its head;
// Retro has them as its pivot headers. `arrive` brings what comes in from the
// side it was on.
Item {
    id: words
    property var options: []
    property string value
    property int size: Math.round(20 * Theme.textScale)
    property Arrive arrive: null
    // What all of them take, side by side.
    readonly property real wide: Theme.retro ? pivot.implicitWidth : names.implicitWidth
    signal picked(string value)
    x: Theme.gutter
    width: parent ? parent.width - 2 * x : 400
    implicitHeight: Theme.retro ? pivot.implicitHeight : Math.round(44 * Math.max(1, Theme.textScale))
    height: implicitHeight
    function pick(next) {
        if (next === value) return
        const order = options.map(o => o.value)
        if (arrive) arrive.side(order.indexOf(next) > order.indexOf(value) ? 1 : -1)
        picked(next)
    }
    TitleWords {
        id: names
        visible: !Theme.retro
        anchors.fill: parent
        size: words.size
        options: words.options
        value: words.value
        onPicked: value => words.pick(value)
    }
    PivotHeaders {
        id: pivot
        visible: Theme.retro
        width: parent.width
        options: words.options
        value: words.value
        onPicked: value => words.pick(value)
    }
}
