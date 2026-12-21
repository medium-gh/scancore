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
    function test_markers() {
        const intro = {start: 0, end: 90, type: "op"}
        const ending = {start: 800, end: 900, type: "ed"}
        verify(ReadingTools.segments([intro,ending],900).every(s => s.safe))
        compare(ReadingTools.segments([null,ending,{start:-1,end:5,type:"op"},{}],500).length,0)
        verify(!ReadingTools.segments([intro,intro],900)[0].safe)
        verify(!ReadingTools.segments([intro,{start:60,end:100,type:"recap"}],900)[0].safe)
        verify(!ReadingTools.segments([{start:60,end:100,type:"mixed-op"}],900)[0].safe)
    }
}
