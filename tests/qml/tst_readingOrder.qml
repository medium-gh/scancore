import QtQuick
import QtTest
import Scancore

// The order to read a comic or a novel in: the watch order's parts, with
// chapters for episodes and the reader's own library.
Item {
    width: 400
    height: 800
    Component { id: orders; BookOrder { soon: 10; later: 40 } }
    Component { id: lists; WatchOrderList { width: 400 } }

    TestCase {
        name: "ReadingOrder"
        when: windowShown

        function title(id, more) {
            return Object.assign({ anilistId: id, id: "anilist:" + id, media: "comic", title: "Title " + id, format: "Manga", chapters: 100, year: 2000 + id,
                                   rawStatus: "FINISHED", kind: "", entry: { title: "Title " + id, media: "comic", ids: { anilist: id } } }, more || {})
        }
        function answer(rows, story, known) {
            Anime.orders[Anime.orders.length - 1].task.succeed({ rows: rows, story: story || [], whole: true })
            Story.looks[Story.looks.length - 1].task.succeed(known || {})
        }
        function made(props) { return createTemporaryObject(orders, this, Object.assign({ anilistId: 1, wanted: true }, props || {})) }
        function nextOf(order) { const n = order.rows.find(r => r.next); return n ? n.anilistId : 0 }
        function init() {
            Anime.orders = []; Anime.looks = []; Story.looks = []; Story.places = []
            App.setSetting("watchOrder", "release")
            Router.opened = []
        }

        // Its page asks what is known of it; its order is asked for once it is
        // looked at, for the kind it is.
        function test_foundThenAsked() {
            const order = made({ anilistId: 0, wanted: false, media: "novel" })
            order.find("novel:x:1", { title: "One", extra: { anilist: 7 } })
            compare(Story.places[0].id, "novel:x:1")
            compare(Story.places[0].series.extra.anilist, 7)
            verify(!order.there)
            verify(!Story.places[0].ask)
            Story.places[0].task.succeed({ anilistId: 7, likely: true, unsure: false })
            verify(order.there)
            compare(order.name, "Reading Order")
            compare(Anime.orders.length, 0)
            order.wanted = true
            compare(Anime.orders.length, 1)
            compare(Anime.orders[0].id, 7)
            compare(Anime.orders[0].media, "novel")
            answer([title(7), title(8)])
            compare(order.rows.length, 2)
            compare(Anime.looks.length, 0)
            // Known, and by itself.
            order.find("novel:x:2", {})
            Story.places[1].task.succeed({ anilistId: 9, likely: false, unsure: false })
            verify(!order.there)
            wait(60)
            compare(Story.places.length, 2)
        }
        // Nothing here says so: AniList is asked, once the page is ready, and
        // again when it does not answer.
        function test_unsaid() {
            const order = made({ anilistId: 0, wanted: false, asks: false })
            order.find("comic:x:1", { title: "One" })
            compare(Story.places[0].series.title, "One")
            compare(Story.places[0].series.media, "comic")
            Story.places[0].task.succeed({ anilistId: 0, likely: false, unsure: true })
            wait(40)
            compare(Story.places.length, 1)
            order.asks = true
            tryVerify(() => Story.places.length === 2)
            verify(Story.places[1].ask)
            // The page looks again meanwhile: it is not asked for twice.
            order.find("comic:x:1", { title: "One" })
            verify(!Story.places[2].ask)
            Story.places[2].task.succeed({ anilistId: 7, likely: false, unsure: true })
            wait(60)
            compare(Story.places.length, 3)
            Story.places[1].task.fail("busy")
            verify(!order.there)
            tryVerify(() => Story.places.length === 4)
            verify(Story.places[3].ask)
            Story.places[3].task.succeed({ anilistId: 7, likely: true, unsure: false })
            verify(order.there)
            // What was here a moment ago does not take it away.
            order.find("comic:x:1", { title: "One" })
            Story.places[4].task.succeed({ anilistId: 7, likely: false, unsure: true })
            verify(order.there)
            wait(60)
            compare(Story.places.length, 5)
            compare(Anime.orders.length, 0)
        }
        function test_notForEver() {
            const order = made({ anilistId: 0, wanted: false, later: 5 })
            order.find("comic:x:1", { title: "One" })
            Story.places[0].task.succeed({ anilistId: 7, likely: false, unsure: true })
            for (let i = 1; i <= 5; ++i) {
                tryVerify(() => Story.places.length === i + 1)
                Story.places[i].task.fail("busy")
            }
            wait(60)
            compare(Story.places.length, 6)
            // Another book is.
            order.find("comic:x:2", { title: "Two" })
            Story.places[6].task.succeed({ anilistId: 0, likely: false, unsure: true })
            tryVerify(() => Story.places.length === 8)
            compare(Story.places[7].id, "comic:x:2")
        }
        // Asked for, and AniList did not answer: that is said, and Retry asks.
        function test_busy() {
            const order = made({ likely: true })
            Anime.orders[0].task.fail("AniList is busy.")
            verify(order.there)
            compare(order.error, "AniList is busy.")
            order.ask()
            answer([title(1), title(2)])
            compare(order.error, "")
            compare(order.rows.length, 2)
        }
        function test_oneAlone() {
            const order = made({ likely: true })
            answer([title(1)])
            verify(!order.there)
        }
        function test_next_data() {
            return [
                { tag: "nothing read", known: {}, next: 1 },
                { tag: "in the middle of one", known: { 1: { id: "a", done: 100 }, 2: { id: "b", done: 5, latest: 80 } }, next: 2 },
                { tag: "one read", known: { 1: { id: "a", done: 100 } }, next: 2 },
                { tag: "side stories are not next", known: { 1: { id: "a", done: 100 }, 2: { id: "b", category: "completed" } }, next: 4 },
                { tag: "its source has fewer chapters", known: { 1: { id: "a", done: 97, latest: 97 } }, next: 2 },
                { tag: "all of it", known: { 1: { id: "a", done: 100 }, 2: { id: "b", done: 100 }, 4: { id: "c", done: 60, latest: 60 } }, next: 0 }
            ]
        }
        function test_next(data) {
            const order = made()
            answer([title(1), title(2), title(3, { kind: "side story" }), title(4, { chapters: 0, rawStatus: "RELEASING" }), title(5, { chapters: 0, rawStatus: "NOT_YET_RELEASED" })], [], data.known)
            compare(nextOf(order), data.next)
        }
        // One that goes on is read as far as it goes, not done.
        function test_goingOn() {
            const order = made()
            const rows = [title(1), title(2, { chapters: 0, rawStatus: "RELEASING" })]
            answer(rows, [], { 1: { id: "a", done: 100 }, 2: { id: "b", done: 60, latest: 60 } })
            compare(nextOf(order), 0)
            verify(order.rows[0].done)
            verify(!order.rows[1].done)
            order.revision++
            Story.looks[Story.looks.length - 1].task.succeed({ 1: { id: "a", done: 100 }, 2: { id: "b", done: 60, latest: 61 } })
            compare(nextOf(order), 2)
            // How many there are is not known: begun is not done.
            order.revision++
            Story.looks[Story.looks.length - 1].task.succeed({ 1: { id: "a", done: 100 }, 2: { id: "b", done: 3 } })
            compare(nextOf(order), 2)
            verify(!order.rows[1].done)
        }
        function test_facts() {
            const order = made()
            compare(order.facts(title(1, { all: 100 })), "2001 · 100 chapters")
            compare(order.facts(title(1, { at: 3, all: 100 })), "2001 · 3 of 100")
            compare(order.facts(title(1, { all: 0 })), "2001")
            compare(order.facts(title(3, { all: 5, kind: "side story" })), "2003 · 5 chapters · Side story")
        }
        function test_open() {
            const order = made(), list = createTemporaryObject(lists, this, { order: order })
            answer([title(1), title(2), title(3)], [], { 3: { id: "comic:alpha:3", source: "alpha", done: 1, saved: false } })
            const rows = []
            for (const c of list.children) if (c.it) rows.push(c)
            compare(rows.length, 3)
            here.target = list
            here.clear()
            wants.target = order
            wants.clear()
            rows[0].clicked()
            compare(here.count, 1)
            // Not here yet: looked for on the sources.
            rows[1].clicked()
            compare(wants.count, 1)
            compare(wants.signalArguments[0][0].ids.anilist, 2)
            compare(Router.opened.length, 0)
            // Read before, kept or not: where it was read.
            rows[2].clicked()
            compare(wants.count, 1)
            compare(Router.opened[0].id, "comic:alpha:3")
            // (Before the order it shows, as on a page.)
            list.destroy()
            wait(0)
        }
        SignalSpy { id: here; signalName: "here" }
        SignalSpy { id: wants; signalName: "wants" }
    }
}
