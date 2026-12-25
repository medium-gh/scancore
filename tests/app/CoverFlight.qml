import QtQuick
import Scancore

// Use the real source grid and details stack without depending on a live
// catalogue. Exercise a back gesture, then a slow details image.
Item {
    id: test
    readonly property var stack: Router.shell?.stackFor("home")
    property var card
    property var flight
    property var destination
    property var sourcePage
    property bool interrupted: false
    property bool returning: false
    property bool released: false
    property bool hidden: false
    property int frames: 0
    property int decodeWidth: 0

    Component.onCompleted: {
        PageLayout.save("home", {hidden: {comics: true, novels: true, anime: true, wtr: true}})
        App.setSetting("onboarded", true)
    }
    function fail(reason) {
        console.warn("Error in cover flight:", reason)
        Qt.exit(1)
    }
    function find(node, matches) {
        if (!node) return null
        if (matches(node)) return node
        for (const child of node.children) {
            const result = find(child, matches)
            if (result) return result
        }
        return null
    }
    QtObject {
        id: service
        function sources() { return [{key: "fixture", label: "Fixture"}] }
        function filters(key) { return null }
        function browse() { fill.restart(); return task }
    }
    QtObject {
        id: task
        property bool loading: true
        property bool ok: true
        property bool done: !loading
        property string error: ""
        property int status: 200
        signal finished(var result)
        function cancel() {}
    }
    Timer {
        id: fill
        interval: 50
        onTriggered: {
            task.loading = false
            const items = Array.from({length: 20}, (_, i) => ({
                id: "mock" + i, title: "Fixture " + i, media: "comic",
                sourceUrl: "file:///test/comic" + i, cover: "qrc:/branding/shadow.png"
            }))
            task.finished({items, hasNextPage: false})
        }
    }
    Timer { interval: 12000; running: true; onTriggered: test.fail("timed out") }
    Timer {
        id: open
        interval: 100
        running: true
        repeat: true
        onTriggered: {
            if (!test.stack?.currentItem || test.stack.busy) return
            if (test.stack.depth === 1) {
                Router.shell.push("pages/SourcePage.qml", {sourceKey: "fixture", service: service})
                return
            }
            test.sourcePage = test.stack.currentItem
            test.card = test.find(test.sourcePage, i => i.coverItem?.painted && i.opened !== undefined && i.item?.title)
            test.flight = test.find(test.Window.window.contentItem, i => i.launch !== undefined && i.land !== undefined)
            if (!test.card || !test.flight) return
            stop()
            test.card.opened(test.card.item, test.card.coverItem)
            observe.running = true
        }
    }
    FrameAnimation {
        id: observe
        onTriggered: {
            const hero = test.flight
            // Back in the middle of it: the cover flies to its card again,
            // and is that card's own picture at the end.
            if (test.returning) {
                if (hero.active) {
                    if (test.card.coverItem.opacity) return test.fail("two covers on the way back")
                    return
                }
                running = false
                test.returning = false
                if (!test.card.coverItem.opacity) return test.fail("no cover after going back")
                open.restart()
                return
            }
            if (!hero.active) {
                running = false
                if (!test.released || !test.destination?.painted || !test.destination.opacity
                        || !test.card.coverItem.opacity)
                    return test.fail("cover missing at handoff")
                console.warn("FRAMES cover flight", test.frames, "with delayed image and back navigation")
                Qt.callLater(() => Qt.exit(0))
                return
            }
            const proxy = hero.children[0]
            // (Landed on a shaded picture, it goes out over the page's own.)
            const melting = hero.landed && test.released
            if (!proxy?.borrowed || test.card.coverItem.opacity || (hero.target?.opacity && !melting))
                return test.fail("missing or duplicate cover")
            if (!hero.target) return
            if (!test.interrupted) {
                test.interrupted = true
                Router.shell.back()
                test.returning = true
                return
            }
            test.frames++
            if (!test.sourcePage.visible || test.sourcePage.opacity < 0.01) test.hidden = true
            else if (test.hidden) return test.fail("source page reappeared")
            if (!test.destination) {
                test.destination = hero.target
                test.destination.source = ""
                test.decodeWidth = proxy.borrowedImage.sourceSize.width
            }
            if (test.decodeWidth !== proxy.borrowedImage.sourceSize.width)
                return test.fail("decode size changed during animation")
            if (hero.landed && !test.released) {
                test.released = true
                test.destination.source = test.card.item.cover
            }
        }
    }
}
