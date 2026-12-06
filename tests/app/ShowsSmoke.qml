import QtQuick
import Scancore

// SCANCORE_START accepts this probe, a fixture repository URL, and a
// "warm" flag for its second run in the same test profile.
Item {
    id: probe
    property var task
    property string step: "startup"
    readonly property var start: App.startAction
    readonly property string sourceUrl: start.repository || ""

    function expect(condition, message) {
        if (!condition) throw new Error(message)
    }
    function stop(message) {
        console.warn("SHOWS SMOKE FAILED", step, message)
        Qt.exit(1)
    }
    function run(name, work, next) {
        step = name
        task = work
        task.failed.connect(() => stop("request failed, status " + task.status))
        task.finished.connect(result => {
            try { next(result) }
            catch (error) { stop(error.message) }
        })
    }
    function refreshTwice() {
        run("refresh repository", Extensions.refreshRepositories(), () => {
            run("refresh repository again", Extensions.refreshRepositories(), () => {
                catalogueDelay.start()
            })
        })
    }
    function catalogue() {
        const source = Anime.sources().find(s => s.key.startsWith("cloudstream:") && s.enabled)
        expect(!!source, "fixture source unavailable")
        run("browse", Anime.browse(source.key, "popular", 1, "", []), listing => {
            const show = listing.items.find(it => it.mediaKind === "series")
            expect(!!show, "series missing")
            run("series details", Anime.sourceAnime(show.url, show), episodes => {
                expect(episodes.episodes.some(e => e.season === 1) && episodes.episodes.some(e => e.season === 2), "two seasons missing")
                checkProgress(episodes.series, episodes.episodes.find(e => e.season === 2))
                run("site filters", Anime.filters(source.key), filters => {
                    const picked = filters.map((filter, index) => index === 0 ? Object.assign({}, filter, { state: 1 }) : filter)
                    run("search films", Anime.browse(source.key, "search", 1, "film", picked), search => {
                        const film = search.items.find(it => it.mediaKind === "movie")
                        expect(!!film, "film missing")
                        run("film details", Anime.sourceAnime(film.url, film), details => {
                            expect(details.episodes.length === 1 && details.series.single && details.seasons.length === 0, "unexpected film units")
                            checkProgress(details.series, details.episodes[0])
                            Router.openSeries(film)
                            settle.start()
                        })
                    })
                })
            })
        })
    }
    function checkProgress(series, unit) {
        if (!start.warm)
            Library.recordProgress(series, unit, { type: "video", seconds: 12, duration: 60 }, 0.2, false)
        const saved = Library.lastProgress(series.id)
        expect(saved.unitKey === unit.key && Math.abs(saved.percent - 0.2) < 0.001, "resume identity or position changed")
    }
    Timer {
        id: catalogueDelay
        interval: 500
        onTriggered: {
            try { probe.catalogue() }
            catch (error) { probe.stop(error.message) }
        }
    }
    Timer {
        id: settle
        interval: 1600
        onTriggered: {
            if (probe.start.out)
                App.saveWindowImage(probe.Window.window, probe.start.out)
            console.warn("SHOWS SMOKE PASS", probe.start.warm ? "warm" : "clean")
            Qt.exit(0)
        }
    }
    Timer {
        interval: 1000
        running: true
        onTriggered: {
            try {
                expect(Extensions.runtimeInstalled, "runtime unavailable")
                expect(App.settings.videoSection === (probe.start.warm ? "shows" : "anime"), "unexpected profile preference")
                Router.go("anime")
                App.setSetting("videoSection", "shows")
                App.setSetting("videoSection", "anime")
                App.setSetting("videoSection", "shows")
                if (probe.start.warm) {
                    expect(Extensions.installed("cloudstream").length === 1, "fixture not retained")
                    refreshTwice()
                } else {
                    run("add fixture repository", Extensions.addRepository(probe.sourceUrl, false), () => {
                        const rows = Extensions.availableRows({ query: "TestCloudStream" })
                        expect(rows.length === 1 && rows[0].pkg === "TestCloudStream", "package ID search did not find fixture")
                        run("install fixture", Extensions.install("cloudstream", "TestCloudStream"), () => refreshTwice())
                    })
                }
            } catch (error) {
                stop(error.message)
            }
        }
    }
    Timer { interval: 60000; running: true; onTriggered: stop("timed out") }
    Component.onCompleted: {
        App.setSetting("onboarded", true)
        App.setSetting("reducedMotion", true)
        if (start.look) App.setSetting("uiMode", start.look)
    }
}
