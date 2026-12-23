import QtQuick
import Scancore

// What keeps a page's picture out of the way of what is written on it: dark
// (or light) along its top, for the clock and the buttons there, and gone
// into the page along its foot, or on its left with `aside`.
Item {
    id: shade
    // Where it starts to go, as a share of its height.
    property real from: 0.42
    property bool aside: false
    // Over a wallpaper the page has no colour to go into: the picture is
    // faded out itself, and only the top is drawn here.
    readonly property bool bare: Theme.layered || Theme.glass
    readonly property color ground: Theme.base

    Rectangle {
        visible: !shade.aside
        width: parent.width
        height: Math.round(parent.height * 0.24)
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.alpha(shade.ground, Theme.dark ? 0.42 : 0.6) }
            GradientStop { position: 1; color: Theme.alpha(shade.ground, 0) }
        }
    }
    Rectangle {
        visible: !shade.bare
        y: Math.floor(parent.height * shade.from)
        width: parent.width
        // (A pixel more than the picture: no line of it is left.)
        height: parent.height - y + 1
        gradient: shade.aside ? plain : reading
        Gradient {
            id: reading
            GradientStop { position: 0; color: Theme.alpha(shade.ground, 0) }
            GradientStop { position: 0.55; color: Theme.alpha(shade.ground, 0.74) }
            GradientStop { position: 1; color: shade.ground }
        }
        Gradient {
            id: plain
            GradientStop { position: 0; color: Theme.alpha(shade.ground, 0) }
            GradientStop { position: 1; color: shade.ground }
        }
    }
    Rectangle {
        visible: shade.aside && !shade.bare
        width: Math.ceil(parent.width * 0.5)
        height: parent.height
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: shade.ground }
            GradientStop { position: 0.08; color: shade.ground }
            GradientStop { position: 0.5; color: Theme.alpha(shade.ground, 0.6) }
            GradientStop { position: 1; color: Theme.alpha(shade.ground, 0) }
        }
    }
}
