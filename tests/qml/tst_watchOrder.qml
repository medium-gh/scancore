import QtQuick
import QtTest
import Scancore

// The Watch Order part of a show's page: ticks, what comes next, both orders.
Item {
    width: 400
    height: 800
    Component { id: orders; WatchOrder {} }
    Component { id: lists; WatchOrderList { width: 400 } }

    TestCase {
        name: "WatchOrder"
        when: windowShown

        function title(id, more) {
            return Object.assign({ anilistId: id, id: "anime:anilist:" + id, title: "Title " + id, format: "TV", episodes: 12, year: 2000 + id, rawStatus: "FINISHED", kind: "" }, more || {})
        }
        function answer(order, rows, story, known) {
            Anime.orders[Anime.orders.length - 1].task.succeed({ rows: rows, story: story || [], whole: true })
            Anime.looks[Anime.looks.length - 1].task.succeed(known || {})
        }
        function made(props) { return createTemporaryObject(orders, this, Object.assign({ anilistId: 1, wanted: true }, props || {})) }
        function nextOf(order) { const n = order.rows.find(r => r.next); return n ? n.anilistId : 0 }

        function init() { Anime.orders = []; Anime.looks = []; App.setSetting("watchOrder", "release"); Router.opened = [] }

        function test_askedOnlyWhenWanted() {
            const order = made({ wanted: false, likely: true })
            compare(Anime.orders.length, 0)
            verify(order.there)
            order.wanted = true
            compare(Anime.orders.length, 1)
            compare(Anime.orders[0].id, 1)
            // No ticks a moment later: nothing shows before they are known.
            Anime.orders[0].task.succeed({ rows: [title(1), title(2)], story: [], whole: true })
            compare(order.rows.length, 0)
            Anime.looks[0].task.succeed({})
            compare(order.rows.length, 2)
        }
        function test_oneAlone() {
            const order = made({ likely: true })
            answer(order, [title(1)])
            verify(!order.there)
            verify(!made({ likely: false, wanted: false }).there)
            verify(!made({ anilistId: 0, likely: true }).there)
        }
        function test_unsure() {
            // AniList did not answer: asked for the order itself, until it does.
            const order = made({ wanted: false, unsure: true, rest: 20 })
            compare(Anime.orders.length, 1)
            verify(!order.there)
            Anime.orders[0].task.fail("busy")
            verify(!order.there)
            tryVerify(() => Anime.orders.length === 2)
            answer(order, [title(1), title(2)])
            verify(order.there)
            // Known now: opening the tab asks nobody again.
            order.wanted = true
            compare(Anime.orders.length, 2)
            compare(order.rows.length, 2)
            // Not for ever, and not once the page knows better.
            const silent = made({ anilistId: 5, wanted: false, unsure: true, rest: 5 })
            const before = Anime.orders.length
            for (let i = 1; i <= 4; ++i) { Anime.orders[Anime.orders.length - 1].task.fail("busy"); tryVerify(() => Anime.orders.length === before + i) }
            Anime.orders[Anime.orders.length - 1].task.fail("busy")
            wait(100)
            compare(Anime.orders.length, before + 4)
            verify(!silent.there)
            silent.likely = true
            verify(silent.there)
        }
        function test_next_data() {
            return [
                { tag: "nothing watched", known: {}, next: 1 },
                { tag: "in the middle of one", known: { 1: { done: 12 }, 2: { done: 5 } }, next: 2 },
                { tag: "one done", known: { 1: { done: 12 } }, next: 2 },
                { tag: "side stories are not next", known: { 1: { done: 12 }, 2: { done: 12 } }, next: 4 },
                { tag: "one left out before", known: { 2: { category: "completed" }, 4: { done: 12 } }, next: 1 },
                { tag: "all of the story", known: { 1: { done: 12 }, 2: { done: 12 }, 4: { done: 12 } }, next: 0 }
            ]
        }
        function test_next(data) {
            const order = made()
            answer(order, [title(1), title(2), title(3, { kind: "side story", format: "MOVIE", episodes: 1 }), title(4), title(5, { rawStatus: "NOT_YET_RELEASED", episodes: 0 })], [], data.known)
            compare(nextOf(order), data.next)
        }
        function test_share() {
            const order = made()
            answer(order, [title(1), title(2, { kind: "side story", format: "MOVIE", episodes: 1 }), title(3, { year: 0 })])
            order.share("Title 1")
            const lines = App.sentOn.split("\n")
            compare(lines[0], "Title 1 · Watch Order")
            compare(lines[2], "1. Title 1 (2001) · 12 episodes")
            compare(lines[3], "2. Title 2 (2002) · Side story")
            compare(lines[4], "3. Title 3 · 12 episodes")
            compare(lines[6], "SCANCORE · scancore.onl")
            compare(lines.length, 7)
        }
        function test_airing() {
            const order = made()
            // Eight are out: watched up to there, there is nothing to go on with.
            const rows = [title(1), title(2, { nextEpisode: 9, rawStatus: "RELEASING" })]
            answer(order, rows, [], { 1: { done: 12 }, 2: { done: 8 } })
            compare(nextOf(order), 0)
            verify(!order.rows[1].done)
            order.revision++
            Anime.looks[Anime.looks.length - 1].task.succeed({ 1: { done: 12 }, 2: { done: 7 } })
            compare(nextOf(order), 2)
        }
        function test_ownEpisodes() {
            // A source with both in one list: the page counts them.
            const order = made({ own: { 1: 12, 2: 3 } })
            answer(order, [title(1), title(2)])
            verify(order.rows[0].done)
            compare(order.rows[1].at, 3)
            compare(nextOf(order), 2)
        }
        function test_bothOrders() {
            const order = made({ anilistId: 2 })
            answer(order, [title(1), title(2), title(3)], [3, 1, 2])
            verify(order.choice)
            compare(order.rows.map(r => r.anilistId), [1, 2, 3])
            order.choose("story")
            compare(order.rows.map(r => r.anilistId), [3, 1, 2])
            compare(order.rows.map(r => r.place), [1, 2, 3])
            verify(order.rows[2].open)
            // Only where the two differ.
            const same = made()
            answer(same, [title(1), title(2)])
            verify(!same.choice)
            compare(same.rows.map(r => r.anilistId), [1, 2])
        }
        function test_keptOneFirst() {
            const order = made()
            Anime.orders[0].task.progressed({ rows: [title(1), title(2)], story: [], whole: true })
            Anime.looks[0].task.succeed({})
            const was = order.answer
            compare(order.rows.length, 2)
            Anime.orders[0].task.succeed({ rows: [title(1), title(2)], story: [], whole: true })
            compare(order.answer, was)
        }
        function test_facts() {
            const order = made()
            compare(order.facts(title(1, { all: 12 })), "TV · 2001 · 12 episodes")
            compare(order.facts(title(1, { at: 3, all: 12 })), "TV · 2001 · 3 of 12")
            compare(order.facts(title(4, { format: "Movie", all: 1, kind: "summary" })), "Movie · 2004 · Recap")
        }
        function test_open() {
            const order = made(), list = createTemporaryObject(lists, this, { order: order })
            answer(order, [title(1), title(2), title(3)], [], { 3: { id: "anime:aniyomi:9:x", source: "aniyomi:9", sourceUrl: "aniyomi:9:/x", title: "There", saved: true, done: 1 } })
            const rows = []
            for (const c of list.children) if (c.it) rows.push(c)
            compare(rows.length, 3)
            spy.target = list
            spy.clear()
            rows[0].clicked()
            compare(spy.count, 1)
            compare(Router.opened.length, 0)
            rows[1].clicked()
            compare(Router.opened[0].anilistId, 2)
            // The library's own, on the source it is watched on.
            rows[2].clicked()
            compare(Router.opened[1].sourceUrl, "aniyomi:9:/x")
            // (Gone before the order it shows.)
            spy.target = null
            list.destroy()
            wait(1)
        }
        SignalSpy { id: spy; signalName: "here" }
    }
}
