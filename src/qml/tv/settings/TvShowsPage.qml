import QtQuick
import Scancore

// Settings → Shows on the TV: playback, servers, subtitles and the picture.
TvPage {
    id: page
    readonly property var extensions: { App.dependOn(Extensions.revision); return Anime.sources().filter(s => s.enabled) }
    readonly property bool player: Anime.nativePlayerAvailable
    function words(key, label, icon, placeholder) {
        return { kind: "text", label: label, icon: icon, value: App.settings[key] || "", placeholder: placeholder,
                 hints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText, set: (t) => App.setSetting(key, t.trim()) }
    }
    function button(key, label, icon) { return { kind: "toggle", label: label, icon: icon, on: VideoPrefs.hasButton(key), set: (v) => VideoPrefs.setButton(key, v) } }
    readonly property bool subsFirst: { const all = VideoPrefs.buttons("right"); return all.indexOf("settings") < all.indexOf("episodes") }
    groups: [
        { label: qsTr("Playback"), rows: [
            page.toggle(qsTr("Next episode"), "skip-forward", "autoNext", true),
            page.segmented(qsTr("Countdown"), "clock", "nextCountdown", [3, 8, 15].map(s => ({ value: s, label: qsTr("%1s").arg(s) })),
                           Number(App.settings.nextCountdown) || 8, { off: App.settings.autoNext === false }),
            page.toggle(qsTr("Skip intros"), "rotate-cw", "autoSkip", false),
            page.toggle(qsTr("Skip endings"), "skip-forward", "autoSkipEndings", false),
            page.toggle(qsTr("Skip fillers"), "funnel", "skipFiller", false),
            page.toggle(qsTr("Ask for a score"), "star", "playerAskScore", true),
            page.choice(qsTr("Quality"), "tv-minimal", "animeQuality", VideoPrefs.heights, Number(App.settings.animeQuality) || 0),
            page.choice(qsTr("Audio"), "languages", "animeAudio", VideoPrefs.languages, App.settings.animeAudio || ""),
            page.toggle(qsTr("On the TV's home screen"), "house", "tvHomeRow", true)] },
        { label: qsTranslate("PlayerButtonsSheet", "Player buttons"), shown: page.player, rows: [
            page.button("episodes", qsTranslate("NativePlayer", "Episodes"), "list"),
            page.button("back", qsTranslate("NativePlayer", "Back 10 seconds"), "rotate-ccw"),
            page.button("ahead", qsTranslate("NativePlayer", "Forward 10 seconds"), "rotate-cw"),
            page.button("next", qsTr("Next episode"), "skip-forward"),
            { kind: "segmented", label: qsTr("First button"), icon: "captions", off: !VideoPrefs.hasButton("episodes"),
              labels: [qsTranslate("NativePlayer", "Episodes"), qsTranslate("NativePlayer", "Subtitles")], at: page.subsFirst ? 1 : 0,
              set: (i) => { if ((i === 1) !== page.subsFirst) VideoPrefs.moveButton("right", "settings", "episodes") } }] },
        { label: qsTr("Servers"), rows: [
            { kind: "toggle", label: qsTr("Pick a server myself"), icon: "hand", on: VideoPrefs.pickMyself, set: (v) => App.setSetting("streamPickMyself", v) },
            page.segmented(qsTr("Wait for more servers"), "clock", "streamWait", [2, 4, 10, 30].map(s => ({ value: s, label: qsTr("%1s").arg(s) })), VideoPrefs.waitSeconds),
            page.words("streamPrefer", qsTr("Prefer"), "star", "hevc, web-dl"),
            page.words("streamAvoid", qsTr("Avoid"), "eye-off", "cam, hdcam")] },
        { label: qsTr("Subtitles"), shown: page.player, rows: [
            page.choice(qsTr("Size"), "type", "subtitleScale", [{ value: 0.8, label: qsTr("Small"), sample: 20 }, { value: 1, label: qsTr("Normal"), sample: 26 },
                { value: 1.25, label: qsTr("Large"), sample: 32 }, { value: 1.5, label: qsTr("Huge"), sample: 38 }], Number(App.settings.subtitleScale) || 1, { preview: "size" }),
            page.choice(qsTr("Colour"), "palette", "subtitleColor", [{ value: "#ffffff", label: qsTr("White") }, { value: "#ffe14d", label: qsTr("Yellow") },
                { value: "#b8f5ff", label: qsTr("Light blue") }], App.settings.subtitleColor || "#ffffff", { preview: "colour" }),
            page.segmented(qsTr("Outline"), "captions", "subtitleOutline", [{ value: 1.5, label: qsTr("Thin") }, { value: 3, label: qsTr("Normal") }, { value: 5, label: qsTr("Thick") }],
                           Number(App.settings.subtitleOutline), { off: App.settings.subtitleBox === true }),
            page.toggle(qsTr("Dark box behind the lines"), "square", "subtitleBox", false),
            Object.assign(page.toggle(qsTr("Translate subtitles"), "languages", "subtitleTranslate", false), { shown: Translator.textReady })] },
        { label: qsTr("Picture"), shown: page.player, rows: [
            page.choice(qsTr("Fit"), "crop", "playerFit", [{ value: "fit", label: qsTr("Fit") }, { value: "crop", label: qsTr("Crop to fill") },
                { value: "stretch", label: qsTr("Stretch") }, { value: "original", label: qsTr("Original size") }], App.settings.playerFit || "fit"),
            page.segmented(qsTr("Sharpen"), "sparkles", "animeSharpen", [{ value: "off", label: qsTr("Off") }, { value: "fast", label: qsTr("Fast") }],
                           (App.settings.animeSharpen || "off") === "off" ? "off" : "fast"),
            page.choice(qsTr("Video decoding"), "gauge", "playerHwdec", [{ value: "auto", label: qsTr("Automatic") }, { value: "copy", label: qsTr("Hardware (steady)") }, { value: "direct", label: qsTr("Hardware, direct") },
                { value: "off", label: qsTr("Software") }], App.settings.playerHwdec || "auto"),
            // (Many TVs show one rate only: nothing to match.)
            Object.assign(page.toggle(qsTr("Match the TV to the video"), "tv-minimal", "tvMatchRefresh", false), { shown: App.screenHasRates() }),
            page.toggle(qsTr("Sound straight to the receiver"), "volume-2", "tvPassthrough", false)] },
        { label: qsTr("Anime from AniList and MyAnimeList"), rows: [
            page.segmented(qsTr("Play from"), "server", "animeTrackerPlayer", [{ value: "extensions", label: qsTr("Extensions") }, { value: "ask", label: qsTr("Ask") }],
                           App.settings.animeTrackerPlayer === "ask" ? "ask" : "extensions"),
            { kind: "several", label: qsTr("Extensions to look in"), icon: "puzzle", shown: page.extensions.length > 1, none: qsTr("All"),
              options: page.extensions.map(s => ({ value: s.key, label: s.label })), picked: Array.from(App.settings.animeMatchSources || []),
              set: (v) => App.setSetting("animeMatchSources", v) }] },
        { label: qsTr("Shows from extensions"), rows: [
            page.segmented(qsTr("Episode names and pictures"), "type", "sourceEpisodeNames", [{ value: "anilist", label: "AniList" }, { value: "source", label: qsTr("The extension") }],
                           App.settings.sourceEpisodeNames === "source" ? "source" : "anilist")] }
    ]
}
