import QtQuick
import Scancore

// Covers for the welcome: Comick's most followed series rated safe and
// AniList's trending anime, asked for as the welcome opens. Two dozen of
// each at the size a wall seat needs (AniList's large, not its extra
// large), so the wall fills in seconds, not as eighty big images trickle in. The last ones
// that came are kept (setting "welcomeCovers"), so the welcome has covers
// at once the next time, even offline; a list that fails is asked again,
// three times, waiting longer each time. Until any come, the welcome draws
// its own (WelcomeArt).
Item {
    id: source
    property bool active: true
    property var comicTask: null
    property var animeTask: null
    property int comicTries: 0
    property int animeTries: 0

    function askComics() { comicTask = Comics.catalog("", { sort: "user_follow_count", content: { safe: 1 } }) }
    function askAnime() { animeTask = Anime.home() }
    onActiveChanged: if (active) start()
    Component.onCompleted: if (active) start()
    function start() {
        if (!comicTask || (!comicTask.loading && !comicTask.ok)) askComics()
        if (!animeTask || (!animeTask.loading && !animeTask.ok)) askAnime()
    }
    Connections {
        target: source.comicTask
        function onFailed() { if (source.comicTries < 3) comicRetry.restart() }
    }
    Connections {
        target: source.animeTask
        function onFailed() { if (source.animeTries < 3) animeRetry.restart() }
    }
    Timer { id: comicRetry; interval: 3000 * (source.comicTries + 1); onTriggered: { source.comicTries++; if (source.active) source.askComics() } }
    Timer { id: animeRetry; interval: 3000 * (source.animeTries + 1); onTriggered: { source.animeTries++; if (source.active) source.askAnime() } }

    readonly property var kept: App.settings.welcomeCovers || ({})
    readonly property var freshComics: {
        if (!comicTask || !comicTask.ok) return []
        const out = []
        for (const it of comicTask.result.comics || [])
            if (it.cover && !it.adult) out.push(it.cover)
        return out.slice(0, 24)
    }
    readonly property var freshAnime: {
        if (!animeTask || !animeTask.ok) return []
        const out = [], seen = new Set()
        for (const key of ["trending", "popular", "top"])
            for (const it of animeTask.result[key] || [])
                if (it && it.cover && !it.isAdult && !seen.has(it.cover)) { seen.add(it.cover); out.push(it.coverSmall || it.cover) }
        return out.slice(0, 24)
    }
    readonly property var comics: freshComics.length ? freshComics : (kept.comics || [])
    readonly property var anime: freshAnime.length ? freshAnime : (kept.anime || [])
    // New lists are kept for next time.
    onFreshComicsChanged: keep()
    onFreshAnimeChanged: keep()
    function keep() {
        if (!freshComics.length && !freshAnime.length) return
        App.setSetting("welcomeCovers", { comics: freshComics.length ? freshComics : (kept.comics || []),
                                          anime: freshAnime.length ? freshAnime : (kept.anime || []) })
    }
    // Comics and anime in turn.
    readonly property var all: {
        const out = [], seen = new Set()
        const n = Math.max(comics.length, anime.length)
        for (let i = 0; i < n; ++i)
            for (const c of [comics[i], anime[i]])
                if (c && !seen.has(c)) { seen.add(c); out.push(c) }
        return out
    }

    // The cover for a seat in a wall or a picture; "" while none came.
    function pick(seed, from) {
        const list = from === "comic" ? comics : from === "anime" ? anime : all
        return list.length ? list[Math.abs(seed * 7 + 3) % list.length] : ""
    }
}
