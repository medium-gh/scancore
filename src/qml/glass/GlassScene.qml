pragma Singleton
import QtQuick
import Scancore

// The Glass mode's shared state: what the glass shows (the backdrop, a
// layer of the window's pages and wallpaper, set by Main), the room the
// floating bar takes along the bottom of a phone (lists scroll clear of it),
// and whether that bar is drawn in while the page scrolls down.
QtObject {
    id: scene

    // Glass, or a phone in the Classic look: both have a floating bar (the
    // folding below and `clearance` are for either).
    readonly property bool on: Theme.glass || (Theme.compact && !Theme.retro)
    // An Item with layer.enabled: every piece of glass samples its texture.
    property Item backdrop: null
    // The wallpaper alone (a layer): glass inside a page shows it, since
    // that glass is part of the backdrop above and cannot show itself.
    property Item wallpaper: null
    // The custom theme's picture, behind everything in the main window.
    property Item picture: null
    // The backdrop well blurred (a layer), for menus, sheets and dialogs:
    // their glass is frosted so lines of text on it stay easy to read. Made
    // only while one is open (frostUsers counts them).
    property Item frosted: null
    // A reader or player over the window: its own picture (glassBackdrop),
    // for the panels opened on it.
    property Item over: null
    property int frostUsers: 0

    // What glass inside a page shows: the page's own backdrop when it has
    // one (Now Playing's blurred cover, a reader's pages: those sit above
    // the wallpaper), else the wallpaper. A page offers one as a
    // `glassBackdrop` property. Read in a binding, it follows that property.
    function backdropFor(item) {
        for (let p = item ? item.parent : null; p; p = p.parent)
            if (p.glassBackdrop !== undefined) return p.glassBackdrop || wallpaper
        return wallpaper
    }

    // Phones: the floating bar's height plus its margins (and the accessory
    // when one shows). Lists and pages add it below their content.
    property real clearance: 0

    // Scrolling down draws the bar in (the current tab only); scrolling up,
    // or reaching the top, brings it back. A little travel either way first,
    // so a jitter does not toggle it.
    property bool barMinimized: false
    property real travel: 0
    function scrolled(delta, atTop) {
        if (!on) return
        if (atTop) { travel = 0; barMinimized = false; return }
        travel = (travel > 0) === (delta > 0) ? travel + delta : delta
        if (travel > 28) barMinimized = true
        else if (travel < -16) barMinimized = false
    }
    // A page that comes up at its top (opened, or gone back to) has the
    // whole bar: one too short to scroll could not bring it back.
    function shown(flick) {
        const w = flick.Window.window
        if (!on || !barMinimized || !w || !flick.visible || flick.contentY > flick.originY + 4 || flick.height < w.height * 0.7) return
        travel = 0
        barMinimized = false
    }
    // A list that is not a SmoothFlickable (which reports itself) folds
    // the bar too: call this once with it.
    function track(flick) {
        let lastY = flick.contentY
        flick.visibleChanged.connect(() => shown(flick))
        flick.contentYChanged.connect(() => {
            if (on && flick.visible && flick.moving)
                scrolled(flick.contentY - lastY, flick.contentY <= flick.originY + 4)
            lastY = flick.contentY
        })
    }
}
