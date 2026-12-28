import QtQuick
import QtTest
import Scancore

// The player's "Find subtitles": what is asked, how it is listed, what a
// press takes, and the panel's page for it.
Item {
    width: 800
    height: 900
    SubtitleFinder {
        id: finder
        property var files: []
        property int told: 0
        onKept: (file) => files = files.concat(file)
        onChanged: { told++; panel.sections = [subtitles, section()] }
    }
    readonly property var subtitles: ({ key: "subtitles", icon: "captions", label: "Subtitles", value: "None", choices: [] })
    PlayerPanel { id: panel; form: "sheet" }
    TvSheet { id: tvList; property int picked: -1 }
    TestCase {
        name: "SubtitleFinder"
        when: windowShown
        readonly property var found: [
            { url: "a", lang: "eng", code: "en", place: 0, from: "Finder" }, { url: "b", lang: "English (forced)", code: "en", place: 0, from: "Beta" },
            { url: "c", lang: "spa", code: "es", place: 99, from: "Finder" }, { url: "d", lang: "ara", code: "ar", place: 99, from: "Finder" }, { url: "e", lang: "", code: "", place: 99, from: "Site" }]
        function init() {
            finder.what = { title: "Dark", film: false, season: 1, episode: 3, anilistId: 0 }
            finder.files = []
            finder.drop()
            finder.query = ""
            finder.found = []
            panel.sections = [subtitles, finder.section()]
            Anime.subtitleAsks = []
        }
        function cleanup() { panel.close(); tryCompare(panel, "visible", false) }
        // More comes in while one walks down the TV's list: the same row stays.
        function test_tvListKeepsItsPlace() {
            const row = (id, i) => ({ id: id, label: id, value: i, detail: "Finder", last: true })
            const list = (ids) => ({ title: "Find subtitles", options: ids.map(row), onPick: (v) => tvList.picked = v })
            tvList.show(list(["a", "b", "c"]))
            tvList.move(1); tvList.move(1)
            compare(tvList.options[tvList.current].id, "c")
            tvList.refill(list(["x", "a", "b", "y", "c", "d"]))
            compare(tvList.options[tvList.current].id, "c")
            wait(30)
            compare(tvList.current, 4)
            tvList.choose(tvList.current)
            compare(tvList.picked, 4)
            compare(tvList.open, false)
            // On the first row it stays the first: the best is there.
            tvList.show(list(["b"]))
            tvList.refill(list(["a", "b"]))
            compare(tvList.current, 0)
            // Gone from the list: about where one was.
            tvList.move(1)
            tvList.refill(list(["a"]))
            compare(tvList.current, 0)
            tvList.close()
        }
        function test_asksOnceWhenItsPageOpens() {
            compare(finder.own, "Dark S1 E3")
            panel.open("subtitles")
            compare(Anime.subtitleAsks.length, 0)
            panel.turnTo("findSubtitles", 1)
            compare(Anime.subtitleAsks.length, 1)
            compare(Anime.subtitleAsks[0].query, "Dark S1 E3")
            verify(panel.current.busy)
            Anime.subtitleTask.progressed(found.slice(0, 2))
            compare(panel.current.groups.map(g => g.label + ":" + g.choices.length).join(), "English:2")
            Anime.subtitleTask.succeed(found)
            verify(!panel.current.busy)
            // Its own language first, the others under one name.
            compare(panel.current.groups.map(g => g.label + ":" + g.choices.map(c => c.label).join("/")).join(), "English:English/English (forced),Other languages:Arabic/Spanish/Other")
            // Back and in again: nothing is asked twice.
            panel.up()
            panel.turnTo("findSubtitles", 1)
            compare(Anime.subtitleAsks.length, 1)
        }
        function test_takesOne() {
            panel.open("findSubtitles")
            Anime.subtitleTask.succeed(found)
            panel.choose(panel.current, panel.current.groups[0].choices[1])
            compare(Anime.subtitleKept.name, "English (forced) · Beta")
            compare(Anime.subtitleKept.track.url, "b")
            Anime.keepTask.succeed("/cache/b.srt")
            compare(finder.files.join(), "/cache/b.srt")
            verify(!panel.opened)
        }
        function test_typesAnother() {
            panel.open("findSubtitles")
            Anime.subtitleTask.succeed(found)
            const field = findChild(panel, "panelSearch")
            compare(field.text, "Dark S1 E3")
            field.forceActiveFocus()
            field.text = "Dune 2021"
            keyClick(Qt.Key_Return)
            compare(Anime.subtitleAsks.length, 2)
            compare(Anime.subtitleAsks[1].query, "Dune 2021")
            Anime.subtitleTask.succeed([])
            compare(panel.current.groups.length, 0)
            verify(panel.current.empty.length > 0)
            compare(field.text, "Dune 2021")
        }
        // The next episode: what was found is not its own.
        function test_nextEpisodeStartsOver() {
            finder.begin()
            Anime.subtitleTask.succeed(found)
            compare(finder.found.length, 5)
            finder.take(found[0], "English")
            finder.what = Object.assign({}, finder.what, { episode: 4 })
            Anime.keepTask.succeed("/cache/late.srt")
            compare(finder.files.length, 0)
            compare(finder.found.length, 0)
            compare(finder.own, "Dark S1 E4")
            finder.begin()
            compare(Anime.subtitleAsks[1].query, "Dark S1 E4")
            finder.what = { title: "Dune", film: true, year: 2021 }
            compare(finder.own, "Dune 2021")
            finder.what = { title: "Frieren", anilistId: 5, episode: 12 }
            compare(finder.own, "Frieren E12")
        }
    }
}
