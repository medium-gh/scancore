pragma Singleton
import QtQuick
import Scancore

// Which video plays first (Settings → Anime): the picture height and the
// audio (the original or a dub) asked for. WatchPage ranks a source's
// videos with them; SCANCORE's player picks the stream variant and audio
// track inside one video with them.
QtObject {
    // A film saved or watched: one video, no episodes to count.
    function isFilm(it) {
        const extra = (it && it.extra) || {}
        return extra.mediaKind === "movie" || extra.single === true || (!!it && it.film == 1)
    }

    // What a show's card says under its title: the episode, or for a film
    // the time left.
    function unitLine(it) {
        if (!isFilm(it)) return qsTr("Episode ") + (it.unitNumber || it.unitKey || "")
        if (it.completed) return qsTr("Watched")
        const at = it.position || {}
        const left = at.duration > 0 ? at.duration - (at.seconds || 0) : 0
        if (left < 60) return qsTr("Film")
        const hours = Math.floor(left / 3600)
        const minutes = Math.round((left % 3600) / 60)
        return hours > 0 ? qsTr("%1 h %2 min left").arg(hours).arg(minutes) : qsTr("%1 min left").arg(minutes)
    }

    // The player's buttons, in their usual places (left and right under the
    // seek bar, and at the top) and as the user has them.
    readonly property var usualButtons: ({ left: ["back", "ahead", "prev", "next", "lock", "volume"],
        right: ["speed", "subtitles", "episodes", "settings", "pip", "turn", "full"], top: ["download", "party", "comments", "cast"] })
    readonly property var ownButtons: App.settings.playerButtons || ({})
    readonly property bool buttonsChanged: Object.keys(ownButtons).some(k => Array.from(ownButtons[k] || []).length > 0)
    function buttons(place) {
        const usual = usualButtons[place], out = Array.from(ownButtons[place] || []).filter((k, i, all) => usual.indexOf(k) >= 0 && all.indexOf(k) === i)
        if (!out.length) return usual
        // One that came with an update: after the one it usually follows.
        usual.forEach((k, i) => { if (out.indexOf(k) < 0) out.splice(i ? out.indexOf(usual[i - 1]) + 1 : 0, 0, k) })
        return out
    }
    function hasButton(key) { return Array.from(ownButtons.off || []).indexOf(key) < 0 }
    function setButton(key, on) {
        const off = Array.from(ownButtons.off || []).filter(k => k !== key)
        App.setSetting("playerButtons", Object.assign({}, ownButtons, { off: on ? off : off.concat([key]) }))
    }
    // To the place of another one, which makes room.
    function moveButton(place, key, other) {
        const list = buttons(place).slice(), to = list.indexOf(other)
        if (to < 0) return
        list.splice(list.indexOf(key), 1)
        list.splice(to, 0, key)
        App.setSetting("playerButtons", Object.assign({}, ownButtons, { [place]: list.join() === usualButtons[place].join() ? [] : list }))
    }

    // A source's episodes once each: some list every episode twice, subbed
    // and dubbed. The kind the audio setting asks for (a dub, or else the
    // original with subtitles), the other only where that one is missing.
    function oneAudio(episodes) {
        const list = Array.from(episodes || [])
        const kinds = new Set(list.map(e => e.language).filter(l => l === "Subbed" || l === "Dubbed"))
        if (kinds.size < 2) return list
        const want = audio && audio !== "ja" ? "Dubbed" : "Subbed"
        const place = e => e.episode !== undefined ? (e.season || 0) + ":" + e.episode : String(e.number)
        const have = new Set(list.filter(e => e.language === want).map(place))
        return list.filter(e => e.language === want || !have.has(place(e)))
    }

    // Audio choices: mpv's language list for a stream's own tracks, and the
    // words a source's video names use for that language.
    readonly property var languages: [
        { value: "", label: qsTr("As the source plays it"), alang: "", words: [] },
        { value: "ja", label: qsTr("Japanese (original)"), alang: "jpn,ja,jp", words: ["japanese", "jap", "jpn"] },
        { value: "en", label: qsTr("English dub"), alang: "eng,en", words: ["english", "eng"] },
        { value: "es", label: qsTr("Spanish dub"), alang: "spa,es", words: ["spanish", "español", "espanol", "latino", "castellano", "esp"] },
        { value: "pt", label: qsTr("Portuguese dub"), alang: "por,pt", words: ["portuguese", "português", "portugues", "dublado", "ptbr"] },
        { value: "fr", label: qsTr("French dub"), alang: "fre,fra,fr", words: ["french", "français", "francais", "vf"] },
        { value: "de", label: qsTr("German dub"), alang: "ger,deu,de", words: ["german", "deutsch", "ger"] },
        { value: "it", label: qsTr("Italian dub"), alang: "ita,it", words: ["italian", "italiano", "ita"] },
        { value: "hi", label: qsTr("Hindi dub"), alang: "hin,hi", words: ["hindi"] }]
    readonly property var heights: [{ value: 0, label: qsTr("Best available") }, { value: 1080, label: "1080p" },
        { value: 720, label: "720p" }, { value: 480, label: "480p" }, { value: 360, label: "360p" }]

    // Subtitle files chosen in the player, by the episode they are for.
    property var ownSubtitles: ({})
    readonly property string audio: App.settings.animeAudio || ""
    readonly property int height: Number(App.settings.animeQuality) || 0
    // Words in a video's name that pick it (the first listed counts most)
    // or keep it last, comma separated.
    readonly property var preferWords: wordList(App.settings.streamPrefer)
    readonly property var avoidWords: wordList(App.settings.streamAvoid)
    // Seconds to wait for more servers before one plays; 0 picks nothing.
    readonly property int waitSeconds: App.settings.streamWait === undefined ? 4 : Number(App.settings.streamWait)
    // What Shows.logo() knows a show or film by; null for one it cannot.
    // What a picture is asked for with: the source's own page for its own
    // pictures, nothing for those of AniList and the like.
    function refererOf(url, own) {
        return own && !/^https?:\/\/([^/]+\.)?(anilist\.co|tmdb\.org|thetvdb\.com|ani\.zip)\//.test(url || "") ? own : ""
    }
    function logoOf(e) {
        if (!e) return null
        // (match: what a source's show was found to be.)
        const extra = e.extra || {}, title = e.title || "", match = e.match || {}
        const anilist = e.anilistId || extra.anilistId || match.anilistId || 0
        if (anilist) return { anilistId: anilist, title: title }
        const ids = e.externalIds || extra.externalIds || {}
        const kind = (e.kind || e.mediaKind || extra.mediaKind) === "movie" ? "movie" : "tv"
        if (e.tmdbId || match.tmdbId) return { kind: kind, tmdbId: e.tmdbId || match.tmdbId, title: title }
        return ids.tmdb || ids.imdb ? { kind: kind, title: title, season: e.season || extra.season || 0, externalIds: ids } : null
    }
    readonly property bool pickMyself: App.settings.streamPickMyself === true
    function wordList(text) { return String(text || "").toLowerCase().split(",").map(w => w.trim()).filter(Boolean) }
    function wordScore(text) {
        const t = String(text || "").toLowerCase()
        if (avoidWords.some(w => t.includes(w))) return -5000
        const i = preferWords.findIndex(w => t.includes(w))
        return i < 0 ? 0 : Math.max(100, 350 - i * 50)
    }
    readonly property var language: languages.find(l => l.value === audio) || languages[0]
    readonly property string audioLanguages: language.alang

    function words(text) { return String(text || "").toLowerCase().split(/[\s\-_.,·:;()\[\]{}\/|+]+/).filter(w => w.length > 0) }

    // Not the film or episode itself, or filmed off a cinema's screen: last,
    // though never left out (a film can be called "Trailer").
    readonly property var poorWords: ["cam", "camrip", "hdcam", "hdts", "telesync", "hdtc", "telecine", "predvd", "predvdrip", "trailer", "teaser", "sample"]
    function poor(text, size) { return size > 0 && size < 20e6 || words(text).some(w => poorWords.indexOf(w) >= 0) }

    // The picture height a video's name gives ("1080p", "720P", "4K",
    // "1920x1080"), or 0.
    function heightOf(text) {
        const t = String(text || "")
        let m = t.match(/(\d{3,4})\s*[pP]\b/)
        if (m) return Number(m[1])
        m = t.match(/\b\d{3,4}\s*[xX×]\s*(\d{3,4})\b/)
        if (m) return Number(m[1])
        if (/\b4k\b/i.test(t)) return 2160
        if (/\bfhd\b/i.test(t)) return 1080
        return 0
    }

    // How a video's name fits the audio asked for: 1 it does, -1 it is the
    // other kind (a dub when the original was asked for, or a subbed one
    // when a dub was), 0 it does not say.
    function audioFit(text) {
        if (!audio) return 0
        const w = words(text)
        const dub = w.some(x => ["dub", "dubs", "dubbed", "dublado", "doblado", "doblaje", "vf"].indexOf(x) >= 0)
        const sub = w.some(x => ["sub", "subs", "subbed", "softsub", "hardsub", "raw", "vostfr", "legendado", "subtitulado"].indexOf(x) >= 0)
        if (audio === "ja") return dub ? -1 : sub ? 1 : 0
        if (language.words.some(x => w.indexOf(x) >= 0)) return 1
        if (dub) return audio === "en" ? 1 : 0
        return sub ? -1 : 0
    }

    // Ranks a video by its name: the audio first, then the height (the
    // tallest at or under the one asked for, else the closest above; with
    // no height asked, the tallest).
    function score(text, preferred) {
        let s = audioFit(text) * 1000
        const h = heightOf(text)
        if (h > 0)
            s += height > 0 ? (h <= height ? 500 - (height - h) / 10 : 400 - (h - height) / 10) : h / 10
        return s + wordScore(text) + (preferred ? 5 : 0)
    }

    function rankVideos(state, failedIds, carryScore) {
        const wanted = App.settings.animeHoster || ""
        let top = null
        let topScore = -Infinity
        for (const h of (state ? state.hosters : [])) {
            if (h.state !== "ready") continue
            for (const v of (h.videos || [])) {
                if (v.localServer || v.id === undefined || v.id === null || v.id === "" || failedIds[v.id]) continue
                const s = score((h.name || "") + " " + (v.title || "") + " " + (v.filename || ""), v.preferred) + (wanted && h.name === wanted ? 300 : 0)
                    - (poor((v.title || "") + " " + (v.filename || ""), v.size || 0) ? 4000 : 0)
                    + (carryScore ? carryScore(h, v) : 0)
                if (!top || s > topScore) {
                    top = { id: String(v.id), url: v.url, type: "video", video: v, hoster: h.name || "" }
                    topScore = s
                }
            }
        }
        return top
    }

    function confirmedSample(advanced, status, resume, seconds, manual) {
        return manual || (advanced && status !== "Paused" && status !== "Ended" && seconds >= resume - 3)
    }
}
