import QtQuick
import QtTest
import Scancore

// The top of a comic's page in its four looks: nothing over anything else,
// and its place in the page known before a picture is there.
Item {
    id: root
    width: 420
    height: 900
    readonly property var wordy: ({ title: "That Time I Got Reincarnated as a Slime and Went to the Far Harbour", author: "Fuse" })
    // (Two lines of the largest letters, with what it is about: the tallest.)
    readonly property var tall: ({ title: "Harbour Watch | Sleepless Dreams", author: "Ann Bo",
                                   description: "A lamp keeper counts the ships that never come back. ".repeat(12) })
    readonly property var brief: ({ title: "Lamp Harbour", author: "Ann Bo" })
    BookHead { id: head; facts: ["2016", "Ongoing"]; library: ({ id: "comic:x:1", media: "comic" }); inset: 30; barHeight: 82 }
    BookBanner { id: broad; visible: false; width: 1040; facts: ["2016", "Ongoing"]; library: ({ id: "comic:x:1", media: "comic" }); primaryText: "Continue" }
    TestCase {
        name: "BookHead"
        when: windowShown
        function part(item, test) {
            for (const c of item.children || []) {
                if (test(c)) return c
                const f = part(c, test)
                if (f) return f
            }
            return null
        }
        function test_looks_data() {
            const out = []
            for (const look of ["corner", "depth", "middle", "cover"]) for (const which of ["brief", "wordy"]) out.push({ tag: look + ", " + which, look, series: root[which] })
            return out
        }
        function test_looks(data) {
            head.look = data.look
            head.series = data.series
            tryCompare(head, "shown", 1)
            wait(80) // (Laid out as the next picture is drawn.)
            const name = part(head, i => i.text === data.series.title && i.visible && i.font && i.font.weight === Font.Bold)
            const acts = part(head, i => i.quick !== undefined && i.diameter === 44)
            const at = name.mapToItem(head, 0, 0), below = acts.mapToItem(head, 0, 0), cover = head.coverItem
            verify(!name.truncated, "all of the name")
            verify(at.y + name.height <= below.y, "the name above the buttons")
            verify(cover.y + (data.look === "cover" ? 0 : cover.height) <= below.y, "the cover above the buttons")
            verify(below.y + acts.height <= head.height)
            if (data.look === "corner" || data.look === "depth") verify(at.x + name.width <= cover.x, "the name beside the cover")
            if (data.look === "middle") {
                verify(at.y >= cover.y + cover.height, "the name under the cover")
                fuzzyCompare(cover.x + cover.width / 2, head.width / 2, 1)
            }
            if (data.look === "depth" || data.look === "middle") verify(cover.y >= head.inset, "the cover clear of the status bar")
            // The bar has its ground before the name is under it, and none at rest.
            compare(head.ground, 0)
            compare(head.named, 0)
            head.scrolled = head.height
            compare(head.ground, 1)
            compare(head.named, 1)
            head.scrolled = 0
        }
        function test_wide() {
            broad.visible = true
            for (const series of [root.brief, root.wordy, root.tall]) {
                broad.series = series
                tryCompare(broad, "shown", 1)
                wait(80) // (Laid out as the next picture is drawn.)
                verify(broad.height >= broad.coverItem.y + broad.coverItem.height)
                verify(broad.height <= 460, broad.height)
                compare(broad.ground, 0, "no ground at rest: " + broad.groundAt)
            }
            broad.visible = false
        }
    }
}
