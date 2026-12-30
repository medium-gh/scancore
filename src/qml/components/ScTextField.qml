import QtQuick
import QtQuick.Controls.Basic

// Leave the context event unhandled so Qt's iOS input overlay presents
// UIKit's standard editing menu. Read the deferred menu before clearing it.
TextField {
    Component.onCompleted: {
        if (Qt.platform.os === "ios" && ContextMenu.menu)
            ContextMenu.menu = null
    }
}
