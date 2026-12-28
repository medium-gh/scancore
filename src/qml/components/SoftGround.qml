import QtQuick
import QtQuick.Effects
import Scancore

// A cover again, large and soft, behind the top of its own page: gone into
// the page along its foot, and over a wallpaper faded out itself.
Item {
    id: ground
    property string source: ""
    property string referer: ""
    // Where it starts to go, as a share of its height.
    property real from: 0.34
    // How much of the page's colour is over it, for what is written there.
    property real dim: Theme.dark ? 0.4 : 0.56
    readonly property bool bare: Theme.layered || Theme.glass

    Item {
        id: frame
        anchors.fill: parent
        clip: true
        layer.enabled: ground.bare
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: fades
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
        Cover {
            x: -Math.round(parent.width * 0.1)
            y: -Math.round(parent.height * 0.1)
            width: parent.width - 2 * x
            height: parent.height - 2 * y
            radius: 0
            soft: true
            keepWhileLoading: true
            source: ground.source
            referer: ground.referer
        }
        Rectangle { anchors.fill: parent; color: Theme.alpha(Theme.base, ground.dim) }
        Rectangle {
            visible: !ground.bare
            y: Math.floor(parent.height * ground.from)
            width: parent.width
            // (A pixel more than the picture: no line of it is left.)
            height: parent.height - y + 1
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(Theme.base, 0) }
                GradientStop { position: 0.6; color: Theme.alpha(Theme.base, 0.72) }
                GradientStop { position: 1; color: Theme.base }
            }
        }
    }
    Item {
        id: fades
        anchors.fill: parent
        visible: false
        layer.enabled: ground.bare
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "white" }
                GradientStop { position: ground.from; color: "white" }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }
}
