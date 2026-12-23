import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Round icon button with hover wash, press squish and an optional tooltip.
AbstractButton {
    id: control
    property string iconName
    property int iconSize: 18
    property color iconColor: active || (Theme.glass && glassOrb) ? Theme.text : (hovered ? Theme.text : Theme.textMuted)
    property bool active: false
    Accessible.name: tip || iconName
    property string tip
    property bool filled: false
    property int diameter: 34
    // Glass: a glass orb (filled buttons, and those in a page header).
    property bool glassOrb: filled
    property bool headerOrb: false   // set by PageHeader
    // The popup this button opens. Tapped while it is up, the press outside
    // closes it and the click must not open it again at once: callers skip
    // opening while `popupWasUp`.
    property var togglesPopup: null
    property bool popupWasUp: false
    property real popupHidAt: 0
    Connections {
        target: control.togglesPopup
        ignoreUnknownSignals: true
        function onAboutToHide() { control.popupHidAt = Date.now() }
    }
    onPressed: popupWasUp = !!togglesPopup && (togglesPopup.visible || Date.now() - popupHidAt < 150)

    implicitWidth: diameter
    implicitHeight: diameter
    containmentMask: Theme.touch ? TouchArea.around(width, height) : null
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    opacity: enabled ? 1 : 0.35

    background: Rectangle {
        radius: control.diameter / 2
        GlassControl { visible: Theme.glass && control.glassOrb; radius: parent.radius; pressed: control.pressed; hovered: control.hovered }
        color: control.glassOrb && Theme.glass ? "transparent" : control.filled ? Theme.surface2
             : control.active ? Theme.alpha(Theme.text, 0.10)
             : control.hovered ? Theme.alpha(Theme.text, 0.07) : "transparent"
        border.width: control.visualFocus ? 2 : 0
        border.color: Theme.accent
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }

    contentItem: Item {
        Icon {
            anchors.centerIn: parent
            name: control.iconName
            size: control.iconSize
            color: control.iconColor
            scale: control.pressed ? 0.86 : 1
            Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutBack } }
        }
    }

    // Made only while a pointer rests on it: the attached ToolTip built a
    // popup for every button, which a chapter list makes by the hundred.
    // On a touch screen, where nothing hovers, a long press shows it (as
    // Android's own icon buttons do) and does not press the button.
    property bool heldTip: false
    Connections {
        target: control
        enabled: App.mobile && control.tip.length > 0
        function onPressAndHold() { control.heldTip = true }
    }
    Loader {
        // Phones: only the long press (a tap leaves a touch "hovering").
        active: control.tip.length > 0 && (App.mobile ? control.heldTip : (control.hovered || control.heldTip))
        sourceComponent: ToolTip {
            parent: control
            visible: true
            delay: control.heldTip ? 0 : 600
            timeout: control.heldTip ? 2000 : -1
            text: control.tip
            onClosed: control.heldTip = false
        }
    }
}
