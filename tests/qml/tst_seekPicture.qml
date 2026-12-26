import QtQuick
import QtTest
import Scancore

// The pictures of a video while somebody seeks (Anime's stand-in answers
// when the test says so).
Item {
    width: 400
    height: 300
    Component { id: made; SeekPicture { sourceKey: "aniyomi:server-a"; videoId: "v1" } }

    TestCase {
        name: "SeekPicture"
        when: windowShown
        readonly property var ten: Array.from({ length: 10 }, (_, i) => ({ ms: i * 1000, url: "sheet", x: i * 10, y: 0, w: 10, h: 10 }))

        function init() { Anime.lists = []; Anime.tiles = [] }

        function test_askedWithTheFirstLook() {
            const p = createTemporaryObject(made, this)
            p.at = 3
            wait(150)
            compare(Anime.lists.length, 0)
            p.on = true
            tryVerify(() => Anime.lists.length === 1)
            compare(Anime.lists[0].id, "v1")
            Anime.lists[0].task.succeed(ten)
            tryVerify(() => Anime.tiles.length === 1)
            compare(Anime.tiles[0].tile.ms, 3000)
            compare(p.picture, "")
            Anime.tiles[0].task.succeed("three")
            compare(p.picture, "three")
        }
        // A finger is never still: they come all the same, one at a time, and
        // the last is where it stopped.
        function test_underAMovingFinger() {
            const p = createTemporaryObject(made, this, { on: true })
            tryVerify(() => Anime.lists.length === 1)
            Anime.lists[0].task.succeed(ten)
            for (let i = 0; i < 40; ++i) {
                p.at = i * 0.2
                wait(10)
                const last = Anime.tiles[Anime.tiles.length - 1]
                if (last && last.task.loading) last.task.succeed("at " + last.tile.ms)
            }
            verify(Anime.tiles.length >= 3, "only " + Anime.tiles.length)
            verify(p.picture.startsWith("at "))
            p.at = 9.5
            tryVerify(() => Anime.tiles[Anime.tiles.length - 1].tile.ms === 9000)
            const last = Anime.tiles[Anime.tiles.length - 1]
            // Not another while this one is on its way.
            const n = Anime.tiles.length
            p.at = 2.5
            wait(150)
            compare(Anime.tiles.length, n)
            last.task.succeed("nine")
            tryVerify(() => Anime.tiles.length === n + 1)
            compare(Anime.tiles[n].tile.ms, 2000)
        }
        function test_without() {
            const p = createTemporaryObject(made, this, { on: true, at: 4 })
            tryVerify(() => Anime.lists.length === 1)
            Anime.lists[0].task.fail("none")
            wait(150)
            p.at = 6
            wait(150)
            compare(Anime.tiles.length, 0)
            compare(Anime.lists.length, 1)
            // Others than these have none.
            const q = createTemporaryObject(made, this, { sourceKey: "other:a", on: true, at: 4 })
            wait(150)
            compare(q.handle, "")
            compare(Anime.lists.length, 1)
        }
        // One that does not come leaves no old one up; the next is tried.
        function test_oneMissing() {
            const p = createTemporaryObject(made, this, { on: true, at: 1 })
            tryVerify(() => Anime.lists.length === 1)
            Anime.lists[0].task.succeed(ten)
            tryVerify(() => Anime.tiles.length === 1)
            Anime.tiles[0].task.succeed("one")
            p.at = 2
            tryVerify(() => Anime.tiles.length === 2)
            compare(p.picture, "one")
            Anime.tiles[1].task.fail("gone")
            compare(p.picture, "")
            p.at = 3
            tryVerify(() => Anime.tiles.length === 3)
        }
        function test_anotherVideo() {
            const p = createTemporaryObject(made, this, { on: true, at: 1 })
            tryVerify(() => Anime.lists.length === 1)
            Anime.lists[0].task.succeed(ten)
            tryVerify(() => Anime.tiles.length === 1)
            Anime.tiles[0].task.succeed("one")
            p.videoId = "v2"
            compare(p.picture, "")
            tryVerify(() => Anime.lists.length === 2)
            compare(Anime.lists[1].id, "v2")
            // Let go and taken again: not the picture from before.
            Anime.lists[1].task.succeed(ten)
            tryVerify(() => Anime.tiles.length === 2)
            Anime.tiles[1].task.succeed("another")
            p.on = false
            compare(p.picture, "another")
            p.on = true
            compare(p.picture, "")
            tryVerify(() => Anime.tiles.length === 3)
            compare(Anime.lists.length, 2)
        }
    }
}
