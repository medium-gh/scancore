import QtQuick

// The dark the controls rest on: from nothing, slowly, so no edge shows
// where it begins.
Rectangle {
    id: shade
    property bool upper: false
    property real depth: 0.82
    readonly property var stops: [0, 0.07, 0.24, 0.5, 0.78, 1]
    function at(i) { return Qt.rgba(0, 0, 0, stops[upper ? 5 - i : i] * depth) }
    gradient: Gradient {
        GradientStop { position: 0.0; color: shade.at(0) }
        GradientStop { position: 0.2; color: shade.at(1) }
        GradientStop { position: 0.4; color: shade.at(2) }
        GradientStop { position: 0.6; color: shade.at(3) }
        GradientStop { position: 0.8; color: shade.at(4) }
        GradientStop { position: 1.0; color: shade.at(5) }
    }
}
