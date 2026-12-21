import QtQuick
import Scancore

// Load every screen from the deployed module, including routes that normally
// require an account, a device or a particular provider. This checks imports
// and type registration. PagesShown exercises navigation separately.
Item {
    property var list: App.startAction.screens
    property int index: 0
    property int failures: 0
    Timer {
        running: true
        repeat: true
        interval: 10
        onTriggered: {
            if (index >= list.length) {
                console.warn("SMOKE screen types", index, "failures", failures)
                stop()
                Qt.exit(failures || !index ? 1 : 0)
                return
            }
            const path = list[index++]
            const component = Qt.createComponent("qrc:/qt/qml/Scancore/qml/" + path, Component.PreferSynchronous)
            if (component.status !== Component.Ready) {
                failures++
                console.warn("SMOKE cannot load", path, component.errorString())
            }
        }
    }
}
