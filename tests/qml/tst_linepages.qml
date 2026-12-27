import QtQuick
import QtTest
import Scancore

// LinePages: over the pages of a list every line is whole exactly once, and
// turning back shows the pages that were there.
Item {
    id: scene
    width: 400
    height: 700
    property real tail: 0
    property int size: 19
    // The app's own font: its lines are 37.5 high here, others' 33.
    FontLoader { id: own; source: "../../resources/fonts/DMSans.ttf" }
    property string family: ""
    function words(n) { let s = ""; for (let i = 0; i < n; ++i) s += "word" + i + " "; return s }
    ListView {
        id: list
        anchors.fill: parent
        currentIndex: -1
        spacing: 17
        cacheBuffer: 1600
        boundsBehavior: Flickable.StopAtBounds
        WheelScroll { id: wheel }
        model: 40
        footer: Item { width: list.width; height: scene.tail }
        delegate: Item {
            required property int index
            readonly property Item passage: text.visible ? text : null
            width: list.width
            // One is a picture, taller than the rest.
            height: index === 7 ? 420 : text.implicitHeight
            TextEdit {
                id: text
                visible: index !== 7
                x: 20
                width: parent.width - 40
                textFormat: TextEdit.RichText
                wrapMode: TextEdit.Wrap
                font.family: scene.family || Qt.application.font.family
                font.pixelSize: scene.size
                text: '<p style="margin:0;line-height:150%">' + scene.words(8 + index * 7 % 60) + '</p>'
            }
        }
    }
    LinePages { id: pages; anchors.fill: list; list: list; wheel: wheel; above: 14; below: 22; covers: true; laidFor: list.width + " " + scene.size }
    TestCase {
        name: "LinePages"
        when: windowShown
        function init_data() { return [{ tag: "any font", family: "" }, { tag: "the app's", family: own.name }] }
        function init() { scene.tail = 0; scene.size = 19; scene.width = 400 }
        function start(data) {
            scene.family = data.family
            waitForRendering(list)
            list.positionViewAtBeginning()
            pages.forget()
        }
        // Every line, by its place in the list, whole on the screen now.
        function whole() {
            const out = [], from = list.contentY + pages.above - 1, to = list.contentY + list.height - pages.below + 1
            for (let i = 0; i < list.count; ++i) {
                const row = list.itemAtIndex(i)
                if (!row) continue
                if (!row.passage) { if (row.y >= from && row.y + row.height <= to) out.push(i + ":picture"); continue }
                let last = -1
                for (let c = 0; c <= row.passage.length; ++c) {
                    const box = row.passage.positionToRectangle(c)
                    if (box.y === last) continue
                    last = box.y
                    if (row.y + box.y >= from && row.y + box.y + box.height <= to) out.push(i + ":" + Math.round(box.y))
                }
            }
            return out
        }
        // Every line of text there is, [top, bottom] on the screen.
        function lines() {
            const out = []
            for (let i = 0; i < list.count; ++i) {
                const row = list.itemAtIndex(i)
                let last = -1
                for (let c = 0; row && row.passage && c <= row.passage.length; ++c) {
                    const box = row.passage.positionToRectangle(c)
                    if (box.y === last) continue
                    last = box.y
                    out.push([row.y + box.y - list.contentY, row.y + box.y + box.height - list.contentY])
                }
            }
            return out
        }
        // The ends of those that show above the page's first line, and its top.
        function above() { return lines().filter(l => l[1] > 0 && l[0] < pages.above - 1).map(l => l[1]) }
        function firstTop() { return Math.min(...lines().filter(l => l[0] >= pages.above - 1).map(l => l[0])) }
        function test_everyLineOnce(data) {
            start(data)
            tryVerify(() => list.count === 40 && list.itemAtIndex(0) !== null)
            const seen = [], pagesSeen = [whole()], places = [list.contentY]
            seen.push(...whole())
            let turns = 0, begunInside = 0
            while (pages.turn(1, false) && ++turns < 200) {
                waitForRendering(list)
                const now = whole()
                verify(now.length > 0, "a page without a whole line")
                places.push(list.contentY)
                pagesSeen.push(now)
                // (The last page is as far as the list goes: it shows some again. Rows made
                // since it was turned to can have moved the end a little, either way.)
                const last = pages.trail[pages.trail.length - 1].end || list.contentY >= wheel.maxY - 2
                if (!last) for (const l of now) verify(seen.indexOf(l) < 0, "seen twice: " + l)
                for (const l of now) if (seen.indexOf(l) < 0) seen.push(l)
                if (!last) verify(pages.cutAt > 0 || !pages.lineAt(list.contentY + list.height - pages.below)[2])
                // What is left of the lines before is hidden, a line of this page never.
                const rest = above()
                if (rest.length) { verify(pages.headTo >= Math.max(...rest) - 0.01, "a line's end shows"); ++begunInside }
                verify(pages.headTo <= firstTop() + 0.51, "covered " + pages.headTo + " of " + firstTop())
            }
            verify(turns > 5 && turns < 200, "turns " + turns)
            verify(begunInside > 0, "no page began inside a paragraph")
            // None left out.
            for (let i = 0; i < 40; ++i) verify(seen.some(l => l.indexOf(i + ":") === 0), "paragraph " + i + " never whole")
            // And back, the same pages at the same places.
            for (let i = places.length - 2; i >= 0; --i) {
                verify(pages.turn(-1, false))
                compare(whole(), pagesSeen[i])
                compare(list.contentY, places[i])
            }
            compare(pages.turn(-1, false), false)
        }
        // The letter the page's first whole line begins with, by paragraph.
        function firstLetters() {
            return lines2().find(l => l[2] >= pages.above - 1)
        }
        function lines2() {
            const out = []
            for (let i = 0; i < list.count; ++i) {
                const row = list.itemAtIndex(i)
                let last = -1
                for (let c = 0; row && row.passage && c <= row.passage.length; ++c) {
                    const box = row.passage.positionToRectangle(c)
                    if (box.y !== last) out.push([i, c, row.y + box.y - list.contentY])
                    last = box.y
                }
            }
            return out
        }
        // Come to rest, and the line at the top noted. (By a timer that runs
        // with the pictures: on a slow Mac 260 ms were not enough for its 200.)
        function held() {
            wait(20)
            tryVerify(() => pages.held !== null && pages.held.y === list.contentY)
        }
        // The screen turned, and other letters: the line read stays at the top.
        function test_turned(data) {
            start(data)
            for (let i = 0; i < 6; ++i) { pages.turn(1, false); waitForRendering(list) }
            held()
            const was = firstLetters(), at = list.contentY
            for (let round = 0; round < 3; ++round) {
                scene.width = 720
                waitForRendering(list)
                wait(260)
                const wide = lines2(), top = wide.findIndex(l => l[2] >= pages.above - 1)
                verify(wide[top][0] === was[0] && wide[top][1] <= was[1], "began at " + wide[top] + ", was " + was)
                verify(wide[top + 1][0] > was[0] || wide[top + 1][1] > was[1], "one line further up")
                verify(pages.cutAt > 0)
                scene.width = 400
                waitForRendering(list)
                wait(260)
                compare(firstLetters()[0], was[0])
                compare(firstLetters()[1], was[1])
            }
            scene.size = 26
            waitForRendering(list)
            wait(260)
            scene.size = 19
            waitForRendering(list)
            wait(260)
            compare(firstLetters()[1], was[1])
            // And at the beginning it stays the beginning.
            list.positionViewAtBeginning()
            tryVerify(() => pages.held !== null && pages.held.start === true)
            scene.width = 720
            waitForRendering(list)
            wait(60)
            compare(list.contentY, list.originY)
        }
        // Turned faster than the rows beyond the screen are made: the list's
        // length is a guess until then, and its end moves once they are.
        function test_quickly(data) {
            start(data)
            scene.tail = 90
            const seen = [whole()]
            while (pages.turn(1, false) && seen.length < 200) seen.push(whole())
            verify(seen.length > 5 && seen.length < 200, "pages " + seen.length)
            const end = list.contentY
            scene.tail = 0
            tryVerify(() => Math.abs(list.contentY - wheel.maxY) < 1 && list.contentY < end - 80)
            // (Pages the shorter list no longer reaches cannot come again.)
            const place = line => Number(line.split(":")[0]) * 10000 + Number(line.split(":")[1]), first = place(whole()[0])
            let last = seen.length - 1
            while (place(seen[last][0]) >= first) --last
            verify(last > 5)
            for (let i = last; i >= 0; --i) {
                verify(pages.turn(-1, false))
                compare(whole(), seen[i], "page " + i + " of " + seen.length)
            }
            compare(pages.turn(-1, false), false)
        }
        // Without having come from there: the page before ends where this one begins.
        function test_backFromAnywhere(data) {
            start(data)
            list.positionViewAtIndex(20, ListView.Beginning)
            waitForRendering(list)
            pages.forget()
            const first = whole()[0]
            verify(pages.turn(-1, false))
            waitForRendering(list)
            const now = whole(), at = now.indexOf(first)
            verify(at < 0 || at >= now.length - 2, "lines read again: " + (now.length - at))
            verify(now[0] !== undefined)
        }
    }
}
