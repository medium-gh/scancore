import QtQuick
import Scancore

// A show's or film's own logo, where its title goes. The page keeps its
// title as text under this and lets it go as the logo comes
// (`titleShown`), so a title without one reads as it always did. The same
// logo on the next screen travels there (LogoLayer); the player's fills up
// as the video loads (`filling`).
Item {
    id: logo
    // VideoPrefs.logoOf(); null: none.
    property var of: null
    // Its screen is the one shown, not one under it.
    property bool here: visible
    property real mostWidth: 640
    property real mostHeight: 180
    // Every logo takes about this much room, whatever its shape: one long
    // line is wide and low, two short ones narrow and tall.
    property real area: 82000
    // ms before looking (the remote moving along a row), and ms the title
    // waits unseen for it. A logo that takes longer is for the next visit:
    // a name once read is never swapped before the reader's eyes.
    property int settle: 0
    property int patience: 600
    // No title in its place: it comes whenever it is there.
    property bool alone: false
    // A video loading: dim, and lit from the left as far as this.
    property bool filling: false
    property real fill: 1

    property var found: ({})
    // The same, and what came too late for the name: its pictures ({wide, tall}).
    property var about: ({})
    // Still being looked for.
    readonly property bool looking: later.running || !!(task && !task.done)
    property bool waiting: false
    property bool named: false
    property Task task: null
    readonly property string key: of ? JSON.stringify(of) : ""
    // On a light page a light one would not be seen.
    property bool overLight: false
    readonly property string url: named || overLight && found.light > 0.68 ? "" : found.url || ""
    // The room it takes, or may be about to.
    readonly property bool wanted: waiting || url.length > 0
    readonly property bool ready: url.length > 0 && art.status === Image.Ready
    // What the title adds to its series' logo ("Season 2").
    readonly property string rest: ready ? found.rest || "" : ""
    // Between screens: LogoLayer draws it.
    property bool travelling: false

    property real shown: ready ? 1 : 0
    // (There from the start when the last screen had it.)
    property bool begun: false
    // One known before its page opened is there as the page comes in.
    property bool prompt: false
    Timer { running: logo.prompt; interval: 400; onTriggered: logo.prompt = false }
    Behavior on shown { enabled: logo.begun && !logo.prompt; NumberAnimation { duration: Motion.ms(300) } }
    // (With its logo there the name does not come at all.)
    property real held: waiting || ready ? 0 : 1
    Behavior on held { enabled: logo.held < 1; NumberAnimation { duration: Motion.ms(300); easing.type: Easing.OutCubic } }
    // One and then the other, never both at once.
    readonly property real titleShown: Math.max(0, 1 - shown * 2.5) * held
    readonly property real drawn: travelling ? 0 : Math.max(0, (shown - 0.35) / 0.65)

    readonly property real shape: url ? found.across / found.down : 3
    readonly property real wide: Math.min(mostWidth, Math.sqrt(area * shape), mostHeight * shape)
    width: Math.round(wide)
    height: Math.round(wide / shape)

    onKeyChanged: look()
    Component.onCompleted: { look(); prompt = !!found.url; begun = true; tell() }
    Component.onDestruction: if (Router.logos) Router.logos.gone(logo)
    // (Out of sight, the name can make way.)
    onHereChanged: { if (!here && named) { named = false; look() } tell() }
    onReadyChanged: { if (ready) waiting = false; tell() }
    function tell() {
        if (!Router.logos) return
        if (here && ready) Router.logos.arrive(logo)
        else if (!here) Router.logos.leave(logo)
    }
    // (The same show under a better name keeps the logo it has meanwhile.)
    property string ids: ""
    function giveUp() {
        waiting = false
        if (here && !alone && key.length > 0 && !ready) named = true
    }
    function look() {
        task = null
        later.stop()
        const known = key ? Shows.knownLogo(of) : ({ none: true })
        const now = key ? JSON.stringify(Object.assign({}, of, { title: "" })) : ""
        if (now !== ids) named = false
        if (now !== ids || known.url || known.none) found = known
        ids = now
        about = known
        // (A known one is only read from the disk.)
        waiting = key.length > 0 && !named && !found.none && !ready && (patience > 0 || !!found.url)
        enough.interval = found.url ? Math.max(400, patience) : patience
        if (waiting) enough.restart()
        // (None, last anyone looked: one found now is for the next visit.)
        else if (!found.none || known.old) giveUp()
        if (known.old || !known.none && !known.url) later.restart()
    }
    Timer { id: later; interval: logo.settle; onTriggered: logo.task = Shows.logo(logo.of) }
    Timer { id: enough; onTriggered: logo.giveUp() }
    Connections {
        target: logo.task
        function onFinished(result) {
            if (result) logo.about = result
            if (logo.named || logo.ready) return
            logo.found = result || ({})
            if (!logo.found.url) logo.giveUp()
            // (Its picture is on the disk by now.)
            else if (logo.waiting) { enough.interval = 400; enough.restart() }
        }
        function onFailed() { logo.giveUp() }
    }

    property real dim: filling && !travelling ? 0.26 : 1
    Behavior on dim { NumberAnimation { duration: Motion.ms(520); easing.type: Easing.OutCubic } }
    opacity: drawn
    LogoArt { id: art; found: logo.url ? logo.found : ({}); across: logo.width; opacity: logo.dim }
    Item {
        width: parent.width * logo.fill
        height: parent.height
        clip: true
        visible: logo.dim < 1
        LogoArt { found: parent.visible && logo.url ? logo.found : ({}); across: logo.width }
    }
}
