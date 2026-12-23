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

    function findControl(parent, name) {
        if (parent.objectName === name) return parent
        for (const item of parent.children) {
            const child = findControl(item, name)
            if (child) return child
        }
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
                // Run synchronously before the dummy file can fail to open.
                player.offline = true
                player.currentUrl = "file:///rotation-test.mp4"
                const lock = findControl(player, "lockPlayer")
                const unlock = findControl(player, "unlockPlayer")
                const touch = findControl(player, "playerGestures")
                const center = findControl(player, "playerPause")
                check(touch && center && !touch.holdSeek, "default instant seek")
                App.setSetting("playerHoldSeek", true)
                check(touch.holdSeek, "hold to seek setting")
                lock.clicked()
                check(!touch.enabled && !center.visible, "lock disables gesture and transport")
                check(player.controlsLocked && !player.chromeShown && unlock.visible, "phone lock")
                check(player.handleBack() && player.controlsLocked && player.immersed, "locked Back")
                unlock.clicked()
                check(!player.controlsLocked && player.chromeShown && !unlock.visible, "unlock")
                lock.clicked()
                player.currentUrl = ""
                check(!player.controlsLocked, "unlock on stream loss")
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
                win.showNormal()
                win.width = 360
                win.height = 760
                break
            case 5:
                // An upright video fills the screen as it is held.
                player.tallFull = true
                check(player.immersed && !player.landscape && player.height === win.height, "upright fullscreen")
                check(player.handleBack() && !player.immersed && !player.tallFull, "Back leaves it")
                Router.shell.back()
                break
            case 6:
                win.width = 820
                win.height = 400
                break
            case 7:
                check(!win.immersiveOpen && section.width > originalWidth && !Theme.compact, "restored")
                Qt.exit(failed ? 1 : 0)
            }
        }
    }
}
