import QtQuick
import QtTest
import Scancore

// Own videos: what is not sure comes first, and is settled with one press.
Item {
    id: root
    width: 420
    height: 760
    readonly property var rows: [
        { seriesId: "a", title: "Lamp Harbour", season: 1, files: 12, episodes: "1–12", state: "found", match: { anilistId: 5, title: "Lamp Harbour" }, missing: "5–7" },
        { seriesId: "a", title: "Lamp Harbour", season: 2, files: 3, episodes: "1–3", state: "open", maybe: [] },
        { seriesId: "b", title: "Two Tides", season: 0, files: 2, episodes: "1, 2", state: "open", maybe: [{ anilistId: 9, title: "Two Tides!", year: 2011, episodes: 2 }] },
        { seriesId: "c", title: "Birthday", season: 0, files: 1, episodes: "", state: "off" }]
    VideoMatches { id: page; anchors.fill: parent }
    TestCase {
        name: "VideoMatches"
        when: windowShown
        function answer(rows) { OwnVideos.asks[OwnVideos.asks.length - 1].succeed(rows) }
        function find(item, test) {
            if (!item) return null
            if (test(item)) return item
            for (const c of item.children || []) { const f = find(c, test); if (f) return f }
            return null
        }
        function test_openFirst() {
            verify(OwnVideos.looks > 0)
            answer(root.rows)
            compare(page.part, "open")
            compare(page.parts.open.length, 2)
            compare(page.parts.found.length, 1)
            compare(page.named(root.rows[1]), "Lamp Harbour · Season 2")
            // (A season of several is not what the whole folder may be.)
            compare(page.likeliest(root.rows[1]), null)
            compare(page.likeliest(root.rows[2]).anilistId, 9)
            tryVerify(() => !!find(page, i => i.text === "Take it" && i.visible))
            const yes = find(page, i => i.text === "Take it" && i.visible)
            mouseClick(yes)
            compare(OwnVideos.chosen.length, 1)
            compare(OwnVideos.chosen[0].seriesId, "b")
            compare(OwnVideos.chosen[0].match.anilistId, 9)
            // All settled: what was found is shown.
            const asked = OwnVideos.asks.length
            OwnVideos.found()
            tryVerify(() => OwnVideos.asks.length > asked)
            answer(root.rows.map(r => r.state === "open" ? Object.assign({}, r, { state: "found", match: { anilistId: 1, title: r.title } }) : r))
            compare(page.part, "found")
            tryVerify(() => !!find(page, i => i.text === "Not in the folder: 5–7" && i.visible))
        }
    }
}
