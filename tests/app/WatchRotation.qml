import QtQuick
import Scancore

// Run on a landscape screen wider than 720 with SCANCORE_LOOK_AS=android
// and SCANCORE_START pointing to this probe at 360x760. No stream needed.
Item {
    id: probe
    readonly property var win: probe.Window.window
    property var section
    property var player
    property real originalWidth
    property int step: 0
    property bool failed: false

    Component.onCompleted: App.setSetting("onboarded", true)

    function currentPlayer() {
        for (const child of win.contentItem.parent.children)
            if (child.edgeToEdge !== undefined && child.depth !== undefined) return child.currentItem
        return null
    }

    function check(ok, label) {
        console.warn("ROTATION", label, ok ? "ok" : "FAILED", win.width, win.height, section.width, Theme.compact)
        if (!ok) failed = true
    }

    Timer {
        interval: 600
        running: true
        repeat: true
        onTriggered: {
            switch (step++) {
            case 0:
                section = Router.shell.stackFor("home")
                originalWidth = section.width
                win.minimumHeight = 1
                Router.shell.openImmersive("pages/WatchPage.qml", {
                    media: {id: "rotation", title: "Rotation", mediaKind: "movie", single: true},
                    episodes: [{key: "1", number: 1, title: "Rotation"}], asked: true
                })
                break
            case 1:
                player = currentPlayer()
                check(player && player.phone && !player.landscape && Theme.compact && originalWidth > 0, "portrait")
                win.width = 820
                win.height = 400
                break
            case 2:
                check(player && currentPlayer() === player && player.immersed && player.fullScreen
                    && player.width === win.width && player.height === win.height, "fullscreen")
                check(win.width > 720 && section.width === originalWidth && Theme.compact, "hidden tabs")
                // A desktop window manager restores its pre-fullscreen bounds.
                win.showNormal()
                win.width = 360
                win.height = 760
                break
            case 3:
                check(player && currentPlayer() === player && !player.landscape && !player.fullScreen, "portrait again")
                win.width = 820
                win.height = 400
                break
            case 4:
                check(player && player.fullScreen && Theme.compact, "fullscreen again")
                Router.shell.back()
                break
            case 5:
                check(!win.immersiveOpen && section.width > originalWidth && !Theme.compact, "restored")
                Qt.exit(failed ? 1 : 0)
            }
        }
    }
}
