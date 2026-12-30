import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Pill search input with icon, clear button and focus glow.
ScTextField {
    id: field
    property bool large: false
    // As the heads of the tabs have it: a quiet capsule, no line round it.
    property bool roomy: false
    signal submitted(string text)

    implicitHeight: roomy ? 44 : large ? 52 : 40
    leftPadding: roomy ? 45 : large ? 48 : 40
    rightPadding: clearButton.visible ? (roomy ? 46 : 40) : 16
    font.family: Theme.fontSans
    font.pixelSize: large ? Theme.textLg : Theme.textMd
    color: Theme.text
    placeholderTextColor: Theme.glass || roomy ? Theme.textMuted : Theme.textFaint
    selectionColor: Theme.alpha(Theme.accent, 0.35)
    selectedTextColor: Theme.text
    selectByMouse: true
    verticalAlignment: TextInput.AlignVCenter

    // Android keyboards otherwise show "Next", which moves focus to the
    // clear button instead of searching.
    EnterKey.type: Qt.EnterKeySearch
    onAccepted: {
        submitted(text.trim())
        if (Theme.touch) Qt.inputMethod.hide()
    }
    // A tap asks for the keyboard itself: some phones (a Galaxy A33) kept
    // it closed when the field took focus inside a scrolling page.
    onPressed: {
        if (Theme.touch && !readOnly) {
            forceActiveFocus(Qt.MouseFocusReason)
            Qt.inputMethod.show()
        }
    }
    onReleased: if (Theme.touch && activeFocus && !readOnly && !App.keyboardVisible) Qt.inputMethod.show()
    Keys.onEscapePressed: {
        if (text.length > 0) clear()
        else focus = false
    }

    background: Rectangle {
        radius: Theme.pill(height)
        // Glass: the field is a glass capsule.
        GlassControl { radius: parent.radius; pressed: false; hovered: field.hovered || field.activeFocus }
        color: Theme.glass ? "transparent" : field.roomy ? (field.hovered && !field.activeFocus ? Theme.surface3 : Theme.surface2) : field.activeFocus ? Theme.surface : Theme.surface2
        border.width: (Theme.glass || field.roomy) && !field.activeFocus ? 0 : 1
        border.color: field.activeFocus ? Theme.alpha(Theme.accent, 0.55) : (field.hovered ? Theme.borderStrong : Theme.border)
        Behavior on color { ColorAnimation { duration: Motion.fast } }
        Behavior on border.color { ColorAnimation { duration: Motion.fast } }

        Rectangle {
            anchors.fill: parent
            anchors.margins: -4
            radius: Theme.pill(height)
            color: "transparent"
            border.width: 4
            border.color: Theme.alpha(Theme.accent, 0.12)
            opacity: field.activeFocus ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.normal } }
        }

        Icon {
            anchors.left: parent.left
            anchors.leftMargin: field.roomy ? 16 : field.large ? 18 : 14
            anchors.verticalCenter: parent.verticalCenter
            name: "search"
            size: field.large || field.roomy ? 18 : 16
            color: field.activeFocus ? Theme.text : field.roomy ? Theme.textMuted : Theme.textFaint
        }
    }

    IconButton {
        id: clearButton
        anchors.right: parent.right
        anchors.rightMargin: field.roomy ? 5 : 4
        anchors.verticalCenter: parent.verticalCenter
        diameter: field.roomy ? 36 : 30
        iconSize: field.roomy ? 16 : 14
        iconName: "x"
        visible: field.text.length > 0
        onClicked: {
            field.clear()
            field.forceActiveFocus()
        }
    }
}
