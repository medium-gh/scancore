import QtQuick
import QtTest
import Scancore

// The row of favourite characters on a profile.
Item {
    width: 900
    height: 400

    CharacterCard {
        id: card
        width: 380
        people: Array.from({ length: 13 }, (_, i) => ({ title: "Person " + i, from: "Series", note: i === 2 ? "Says something." : "", born: i === 0 ? "12-07" : "" }))
    }

    TestCase {
        name: "Characters"
        when: windowShown

        function portraits() {
            const out = []
            const walk = (i) => { if (i.who !== undefined && i.on !== undefined) out.push(i); for (const c of i.children) walk(c) }
            walk(card)
            return out.sort((a, b) => a.index - b.index)
        }
        function test_fill_the_row_data() {
            return [{ tag: "phone", width: 380, wide: false }, { tag: "small phone", width: 300, wide: false }, { tag: "computer", width: 880, wide: true }]
        }
        function test_fill_the_row(data) {
            card.width = data.width
            compare(card.wide, data.wide)
            const all = portraits()
            compare(all.length, card.slots + 1)
            verify(card.more)
            fuzzyCompare(all.reduce((sum, p) => sum + p.width, 0) + card.slots * card.gap, data.width, 0.5)
        }
        function test_one_opens() {
            card.width = 380
            const all = portraits()
            compare(card.one.title, "Person 0")
            verify(card.birthday.length > 0)
            // (The row is laid out with the next picture.)
            tryVerify(() => all[2].x > all[1].x && all[1].x > 0)
            mouseClick(all[2])
            compare(card.at, 2)
            compare(card.one.note, "Says something.")
            compare(card.birthday, "")
            tryVerify(() => !card.turning && Math.abs(all[2].width - card.openWide) < 0.5 && Math.abs(all[0].width - card.slim) < 0.5)
            card.at = 0
        }
        function test_few_keep_their_shape() {
            const many = card.people
            card.width = 880
            card.people = many.slice(0, 2)
            const all = portraits()
            compare(all.length, 2)
            verify(!card.more)
            compare(all[1].width, card.face)
            card.people = many
        }
    }
}
