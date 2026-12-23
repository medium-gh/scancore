import QtQuick
import Scancore

// What is left of a page, from where this starts down to the bar at the
// bottom, for what has the page to itself: put in its middle (and `lean`
// lower, as the room kept free under a page's end is page too), it stands in
// the middle of what is empty, not up under the header.
Item {
    id: root
    // The list or the flickable the page scrolls in. Without one this is as
    // high as `least`.
    property Flickable within: null
    property real least: 0
    // What the page adds after its content, on top of its bottom margin.
    property real end: 0

    readonly property real start: {
        if (!within) return 0
        const head = (within as ListView)?.headerItem ?? null
        let y = within.topMargin
        for (let at = root; at && at !== head && at !== within.contentItem && at !== within; at = at.parent) y += at.y
        return y
    }
    readonly property real rest: within ? within.height - start - within.bottomMargin - end : 0
    readonly property real lean: rest > least ? Math.max(0, within.bottomMargin + end - GlassScene.clearance) / 2 : 0

    implicitHeight: Math.max(least, rest)
}
