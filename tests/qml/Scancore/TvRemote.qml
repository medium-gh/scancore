pragma Singleton
import QtQml

// A paired TV that is there: what the sheet sends is written down.
QtObject {
    property bool offered: true
    property var others: []
    property string name: "Living room TV"
    property string state: "ready"
    property int tries: 0
    property bool expired: false
    property bool on: true
    property int volume: 10
    property bool muted: false
    property bool canType: true
    property bool field: false
    property string text: ""
    property string hint: ""
    property bool secret: false
    property bool keyboard: false
    property bool scancore: false
    property var sent: []
    signal wrongCode()

    function use(device) {}
    function leave() {}
    function again() {}
    function forget() {}
    function enterCode(code) {}
    function press(key) { sent = sent.concat([key]) }
    function hold(key) {}
    function release(key) {}
    function startTyping() {}
    function type(text) { sent = sent.concat(["=" + text]) }
    function enter() {}
    function open(link) {}
}
