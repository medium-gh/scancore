import QtQuick
import QtTest
import Scancore

TestCase {
    name: "Seasons"
    function show(id, more) { return Object.assign({ id: id, media: "anime", title: id, source: "anilist", episodes: 12, category: "reading" }, more || {}) }
    function test_gather() {
        const list = [show("b", { setId: "s", setAt: 1, newUnits: 2 }), show("x"), show("a", { setId: "s", setAt: 0, cover: "one.jpg", newUnits: 1 })]
        const out = Seasons.gather(list)
        compare(out.map(e => e.id), ["set:s", "x"])
        compare(out[0].members.map(e => e.id), ["a", "b"])
        compare(out[0].title, "a")
        compare(out[0].cover, "one.jpg")
        compare(out[0].newUnits, 3)
        // One of a set alone in a list is itself.
        const alone = [list[0], list[1]]
        compare(Seasons.gather(alone), alone)
        compare(Seasons.gather([show("a", { setId: "s", setName: "Both" }), show("b", { setId: "s", setAt: 1 })])[0].title, "Both")
    }
    function test_reached() {
        const seen = show("a", { unitKey: "12", unitNumber: "12", percent: 1, completed: 1, progressAt: 5 })
        const half = show("b", { unitKey: "6", unitNumber: "6", percent: 1, completed: 1, progressAt: 9 }), fresh = show("c")
        const both = Seasons.gather([seen, half, fresh].map((e, i) => Object.assign(e, { setId: "s", setAt: i })))[0]
        compare(Seasons.reached(both).at, 18)
        compare(Seasons.reached(both).of, 36)
        fuzzyCompare(Seasons.share(both), 0.5, 0.001)
        compare(Seasons.share(Seasons.tile("t", [show("a"), show("b")])), -1)
    }
    function test_current() {
        const seen = show("a", { unitKey: "12", unitNumber: "12", percent: 1, completed: 1, progressAt: 5 }), next = show("b"), last = show("c")
        compare(Seasons.current([seen, next, last]).id, "b")
        compare(Seasons.current([next, last]).id, "b")
        const half = show("c", { unitKey: "6", unitNumber: "6", percent: 0.3, progressAt: 9 })
        compare(Seasons.current([seen, next, half]).id, "c")
    }
    function test_alike() {
        const list = ["Zebra", "Maid Sama! Special", "Another", "Maid Sama! OVA"].map(t => show(t))
        compare(Seasons.alike(show("Maid Sama!"), list).map(e => e.id), ["Maid Sama! OVA", "Maid Sama! Special", "Another", "Zebra"])
    }
}
