import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Where something is written: a line until it is pressed, then as tall as
// its text, with who it is from and the way to send it.
Column {
    id: box
    property var look
    property string hint: ""
    property string action: qsTr("Post")
    property bool busy: false
    // It opens ready to type (a reply), and can be put away.
    property bool ready: false
    property bool closes: false
    // One's own, being changed: who it is from stays.
    property var existing: null
    property int least: 1
    property alias text: area.text
    readonly property bool active: ready || area.activeFocus || area.text.length > 0
    readonly property bool anonymous: existing?.anonymous === true || (choice ?? (existing ? false : App.settings.anonymousPosts === true))
    property var choice: null
    signal sent(string body, bool anonymous)
    signal closed()
    function clear() { area.clear(); choice = null; area.focus = false }
    function begin() { area.forceActiveFocus(); area.cursorPosition = area.length; if (Theme.touch) Qt.inputMethod.show() }
    function send() { if (can && !busy) sent(area.text, anonymous) }
    readonly property bool can: area.text.trim().length >= least
    spacing: 0
    Component.onCompleted: if (ready) Qt.callLater(begin)

    ScTextArea {
        id: area
        width: parent.width
        height: Math.max(44, contentHeight + topPadding + bottomPadding)
        topPadding: 12
        bottomPadding: 12
        leftPadding: 14
        rightPadding: 14
        wrapMode: TextEdit.Wrap
        placeholderText: box.hint
        placeholderTextColor: box.look.faint
        color: box.look.ink
        selectionColor: Theme.alpha(box.look.ink, 0.3)
        selectedTextColor: box.look.ink
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        selectByMouse: true
        background: Rectangle {
            radius: Theme.roundness > 0 ? 12 : 0
            color: box.look.field
            border.width: area.activeFocus || Theme.eink ? 1 : 0
            border.color: Theme.alpha(box.look.ink, 0.34)
        }
        Keys.onPressed: (event) => {
            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & (Qt.ControlModifier | Qt.MetaModifier))) {
                box.send()
                event.accepted = true
            } else if (event.key === Qt.Key_Escape && box.closes) {
                box.closed()
                event.accepted = true
            }
        }
    }
    Reveal {
        open: box.active
        gap: 4
        Item {
            width: parent.width
            height: 40
            // Who it is from: pressed, nobody.
            TalkWord {
                id: who
                x: -8
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, parent.width - tools.width - 4)
                look: box.look
                enabled: !box.existing
                iconName: box.anonymous ? "eye-off" : "user-round"
                text: box.anonymous ? qsTr("Anonymous") : Account.user?.username || ""
                Accessible.name: box.anonymous ? qsTr("Post as Anonymous") : qsTr("Post as %1").arg(text)
                onClicked: box.choice = !box.anonymous
            }
            Row {
                id: tools
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                TalkWord {
                    anchors.verticalCenter: parent.verticalCenter
                    look: box.look
                    text: qsTr("Spoiler")
                    // Round what is chosen, or where the text goes on.
                    onClicked: {
                        const from = area.selectionStart, to = area.selectionEnd, chosen = area.selectedText
                        area.remove(from, to)
                        area.insert(from, "||" + chosen + "||")
                        area.cursorPosition = from + 2 + chosen.length + (chosen ? 2 : 0)
                        area.forceActiveFocus()
                    }
                }
                TalkWord {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: box.closes
                    look: box.look
                    text: qsTr("Cancel")
                    onClicked: box.closed()
                }
                AbstractButton {
                    id: post
                    anchors.verticalCenter: parent.verticalCenter
                    height: 34
                    width: label.implicitWidth + 30
                    enabled: box.can && !box.busy
                    hoverEnabled: true
                    Accessible.name: box.action
                    opacity: enabled || box.busy ? 1 : 0.4
                    background: Rectangle {
                        radius: Theme.pill(height)
                        color: box.look.accent
                        opacity: post.pressed ? 0.8 : post.hovered ? 0.9 : 1
                        border.width: post.visualFocus ? 2 : 0
                        border.color: box.look.ink
                    }
                    contentItem: Item {
                        Text {
                            id: label
                            anchors.centerIn: parent
                            opacity: box.busy ? 0 : 1
                            text: box.action
                            color: box.look.accentInk
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            font.weight: Font.DemiBold
                        }
                        Spinner { anchors.centerIn: parent; visible: box.busy; size: 16; color: box.look.accentInk }
                    }
                    onClicked: box.send()
                }
            }
        }
        Text {
            visible: box.anonymous
            width: parent.width
            text: qsTr("Your account stays linked privately.")
            wrapMode: Text.Wrap
            color: box.look.faint
            font.family: Theme.fontSans
            font.pixelSize: Math.round(12 * Theme.textScale)
        }
    }
}
