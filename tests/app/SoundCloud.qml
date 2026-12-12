import QtQuick
import Scancore

// Run on a disposable test profile with a dummy development token.
// The fake search result keeps this check independent of API availability.
Item {
    id: probe
    property var page
    property var track: ({ source: ":soundcloud", id: "soundcloud:tracks:123", title: "Fixture",
                           label: "SoundCloud", artists: ["Artist"], permalink: "https://soundcloud.com/artist/test" })
    function fail(reason) {
        console.warn("SoundCloud test failed", reason)
        Qt.exit(1)
    }
    Component.onCompleted: {
        App.setSetting("onboarded", true)
        App.setSetting("musicFrom", "files")
        const component = Qt.createComponent("qrc:/qt/qml/Scancore/qml/pages/SoundCloudHub.qml")
        if (component.status !== Component.Ready) return fail(component.errorString())
        page = component.createObject(probe, {width: 390, height: 780})
        if (!page || !page.access || page.task || !page.tiles.length) return fail("initial discovery")
        Qt.callLater(check)
    }
    function check() {
        if (Music.soundCloudLoginAvailable()) {
            const first = Music.startSoundCloudLogin()
            if (!/^https:\/\/[^/]+\/connect\?challenge=[A-Za-z0-9_-]{43}$/.test(first)
                || first === Music.startSoundCloudLogin()) return fail("PKCE challenge")
            Music.disconnectSoundCloud()
        }
        page.pin("Fixture")
        if (!page.pins.includes("Fixture")) return fail("pin")
        page.pin("Fixture")
        if (page.pins.includes("Fixture")) return fail("unpin")
        page.go("library")
        if (page.tiles.length || !page.handleBack() || !page.browsing) return fail("library navigation")
        page.editing = true
        if (!page.handleBack() || page.editing) return fail("customization back")
        if (new Set(page.tiles.map(name => page.coverFor(name))).size < 16) return fail("category artwork")
        page.go("search")
        page.query = "Fixture"
        page.task = {loading: false, ok: true, result: [track], error: ""}
        if (!page.hero || page.shown.length !== 1 || page.shown[0].title !== "Fixture") return fail("native results")
        if (!MusicQueue.addCloudList("Road trip") || MusicQueue.addCloudList("road trip")) return fail("playlist")
        MusicQueue.toggleCloudTrack(1,track)
        page.go("lists")
        page.playlist = 1
        if (page.shown[0]?.title !== "Fixture") return fail("playlist items")
        MusicQueue.toggleCloudTrack(1,track)
        if (page.shown.length) return fail("remove from playlist")
        MusicQueue.songs = [track]
        MusicQueue.index = 0
        MusicQueue.shuffleOrder()
        if (MusicQueue.compatible({local: true}) || !MusicQueue.compatible(track)) return fail("queue isolation")
        Music.setSaved(track, true)
        if (Music.isSaved(track.id)) return fail("unexpected save")
        page.drill("track",track)
        if (page.heading !== track.title || !page.handleBack() || page.tab !== "lists") return fail("track return")
        const second = Object.assign({},track,{id:"2"}), third = Object.assign({},track,{id:"3"})
        MusicQueue.addToQueue(second)
        MusicQueue.addToQueue(third)
        MusicQueue.moveUpcoming(2,-1)
        if (MusicQueue.songs[1].id !== "3") return fail("reorder")
        MusicQueue.shuffle = true
        MusicQueue.playNext(second)
        if (MusicQueue.order[1] !== 3) return fail("play next while shuffled")
        MusicQueue.clearUpcoming()
        if (MusicQueue.songs.length !== 1 || MusicQueue.current.id !== track.id) return fail("clear upcoming")
        MusicQueue.shuffle = false
        page.signOut()
        if (MusicQueue.active || MusicQueue.cloudLists.length !== 1 || page.tab !== "discover") return fail("sign-out")
        console.warn("SoundCloud native UI passed")
        Qt.exit(0)
    }
}
