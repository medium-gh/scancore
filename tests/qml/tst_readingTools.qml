import QtQuick
import QtTest
import Scancore

TestCase {
    name: "ReadingTools"
    function test_batch() {
        const units = Array.from({length: 10}, (_, i) => ({ key: String(i + 1) }))
        const states = { 2: { status: "done" }, 3: { status: "queued" },
            4: { status: "failed", id: 81 }, 5: { status: "running" } }
        const batch = ReadingTools.batch(units, states, { 1: { completed: true } })
        compare(batch.unread.map(u => u.key), ["6","7","8","9","10"])
        compare(batch.failed, [81])
        compare(batch.missing[0].key, "1")
        states[4].status = "queued"
        compare(ReadingTools.batch(units, states, {}).failed.length, 0)
    }
    function gap(seq) { return ReadingTools.firstGap(seq.map(number => ({number})), "", []) }
    // The viewer's own marks, with those that were found.
    function test_ownMarks() {
        const found = [{ type: "op", start: 60, end: 150 }], marks = { unit: "a", op: [10, 100], ed: 90 }
        const here = ReadingTools.withMarks(found, marks, "a", 1400)
        compare(here.length, 2)
        compare([here[0].start, here[0].end, here[0].own], [10, 100, false])
        compare([here[1].type, here[1].start, here[1].end], ["ed", 1310, 1400])
        // In another episode what was found there counts for more.
        const next = ReadingTools.withMarks(found, marks, "b", 1500)
        compare([next[0].start, next[1].start, next[1].own], [60, 1410, true])
        compare(ReadingTools.withMarks(found, null, "a", 1400), found)
        compare(ReadingTools.withMarks([], { unit: "a", op: [50, 50] }, "a", 1400), [])
        compare(ReadingTools.withMarks([], marks, "a", 0), [])
    }
    function test_nextUnits() {
        const units = Array.from({length: 8}, (_, i) => ({ key: "u" + i, url: "x" + i }))
        units[3].removed = true
        compare(ReadingTools.nextUnits(units, 0, 3, { u1: { status: "done" } }, { u2: { completed: true } }).map(u => u.key), ["u4", "u5"])
        compare(ReadingTools.nextUnits(units, 7, 3, {}, {}), [])
        compare(ReadingTools.nextUnits(units, 0, 0, {}, {}), [])
    }
    function test_elsewhere() {
        const it = ReadingTools.elsewhere({ title: "One", extra: { titles: ["Uno"], catalogTitle: "The One", anilist: 5, catalog: "comick", catalogId: "x" } }, "novel")
        compare(it.titles, ["One", "The One", "Uno"])
        compare([it.media, it.ids.anilist, it.catalog, it.catalogId, it.hid], ["novel", 5, "comick", "x", ""])
    }
    function test_identity() {
        const key = ReadingTools.chapterIdentity
        compare(key({number:"10.5 bonus"}), "")
        compare(key({number:"IV"}), "")
        compare(key({number:12}), key({number:"12.0"}))
        verify(key({number:1,volume:1}) !== key({number:1,volume:2}))
        verify(key({number:1,lang:"en"}) !== key({number:1,lang:"es"}))
    }
    function test_gaps() {
        compare(gap([9,10,10.5,12,12]).to, 12)
        compare(ReadingTools.firstGap([{number:1,volume:1},{number:4,volume:2}], "", []), null)
        compare(gap([1,2,4,1]), null)
        compare(gap([1,2,2,3,"Extra"]), null)
        compare(gap([0,4,51]), null)
        compare(ReadingTools.firstGap([{number:1,scanlator:"a"},{number:3,scanlator:"b"}],"a",[]), null)
    }
    function test_sourceGaps() {
        const list = [63,64,64.5,65,66,66,70].map(number => ({number}))
        const parts = list.map(() => "chapter")
        parts[3] = "extra"
        const gaps = ReadingTools.sourceGaps(list, parts)
        compare(gaps[4], { from:65, to:65, count:1 })
        compare(gaps[6], { from:67, to:69, count:3 })
        compare(Object.keys(gaps).length, 2)
        parts[3] = "chapter"
        verify(!ReadingTools.sourceGaps(list, parts)[4])
        list[3].removed = true
        verify(!!ReadingTools.sourceGaps(list, parts)[4])
        list[6].volume = 2
        verify(!ReadingTools.sourceGaps(list, parts)[6])
        compare(ReadingTools.sourceGaps([{number:3},{number:1}],parts), {})
    }
    function test_comicKind() {
        compare(ReadingTools.comicKind({ type: "Manhwa" }), "strip")
        compare(ReadingTools.comicKind({ type: "Manga" }), "rtl")
        compare(ReadingTools.comicKind({ type: "Manga", genres: ["Long Strip"] }), "strip")
        compare(ReadingTools.comicKind({ genres: ["Action", "Webtoon"] }), "strip")
        compare(ReadingTools.comicKind({ genres: ["Manga"] }), "rtl")
        compare(ReadingTools.comicKind({ genres: ["Action"] }), "")
        compare(ReadingTools.comicKind({}), "")
        compare(ReadingTools.shapeKind([1.42, 1.42, 1.4], 20), "paged")
        compare(ReadingTools.shapeKind([1.4, 6, 5], 20), "strip")
        compare(ReadingTools.shapeKind([1.4, 1.4, 1.4], 140), "strip")
        compare(ReadingTools.shapeKind([0, 0], 20), "")
    }
    function test_markers() {
        const intro = {start: 0, end: 90, type: "op"}
        const ending = {start: 800, end: 900, type: "ed"}
        verify(ReadingTools.segments([intro,ending],900).every(s => s.safe))
        compare(ReadingTools.segments([null,ending,{start:-1,end:5,type:"op"},{}],500).length,0)
        verify(!ReadingTools.segments([intro,intro],900)[0].safe)
        verify(!ReadingTools.segments([intro,{start:60,end:100,type:"recap"}],900)[0].safe)
        verify(!ReadingTools.segments([{start:60,end:100,type:"mixed-op"}],900)[0].safe)
    }
    function test_chapterSkips() {
        const named = (...titles) => titles.map((title, i) => ({ title: title, start: i * 90 }))
        const kinds = (chapters, duration) => ReadingTools.chapterSkips(chapters, duration).map(s => s.type + s.start + "-" + s.end).join(" ")
        compare(kinds(named("Prologue", "Opening", "Part A", "Part B", "Ending", "Preview"), 500), "op90-180 ed360-450")
        compare(kinds(named("OP", "Episode", "NCED2"), 270), "op0-90 ed180-270")
        compare(kinds(named("Recap", "Intro", "Chapter 3", "End Credits"), 350), "recap0-90 op90-180 ed270-350")
        // A part of the story by a name that only begins like one, and one too long to be the song.
        compare(kinds(named("Open water", "Edwin", "Operation", "Endless"), 400), "")
        compare(kinds([{ title: "Opening", start: 0 }], 1400), "")
        compare(kinds(undefined, 100), "")
    }
}
