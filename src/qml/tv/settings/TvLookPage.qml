import QtQuick
import Scancore

// Settings → Look on the TV. The rest of the app's look is not drawn
// there: the TV has one dark palette and its own sizes.
TvPage {
    id: page
    readonly property var names: Theme.accentNames.concat(Theme.hexOr(App.settings.customAccent, "") !== "" ? ["custom"] : [])
    readonly property var fonts: ["DM Sans", "Space Grotesk", App.bundledFont("Literata"), App.bundledFont("Selawik")]
    readonly property var speeds: [{ value: "relaxed", label: qsTr("Relaxed") }, { value: "default", label: qsTr("Default") }, { value: "snappy", label: qsTr("Snappy") }]
    readonly property var media: { const s = Array.from(App.settings.shownMedia || []); return s.length ? s : ["comic", "novel", "anime"] }
    function part(key, label, icon) {
        const on = media.indexOf(key) >= 0
        return { kind: "toggle", label: label, icon: icon, on: on, off: on && media.length === 1,
                 set: (v) => Router.setShownMedia(v ? page.media.concat([key]) : page.media.filter(m => m !== key)) }
    }
    groups: [
        { rows: [
            { kind: "swatches", label: qsTr("Accent"), icon: "palette",
              colors: page.names.map(n => n === "custom" ? App.settings.customAccent : Theme.accents[n].dark),
              at: Math.max(0, page.names.indexOf(App.settings.accent || "mono")), set: (i) => App.setSetting("accent", page.names[i]) },
            page.choice(qsTr("Font"), "type", "uiFont", [{ value: "", label: qsTr("Default") }]
                .concat(page.fonts.map(f => ({ value: f, label: f, font: f })))
                .concat(Theme.uiFont && page.fonts.indexOf(Theme.uiFont) < 0 ? [{ value: Theme.uiFont, label: Theme.uiFont, font: Theme.uiFont }] : []), Theme.uiFont || ""),
            { kind: "choice", label: qsTr("Language"), icon: "languages", options: [{ value: "system", label: qsTr("System") }].concat(Customize.languages),
              at: Customize.language, set: (v) => Customize.setLanguage(v) }] },
        { label: qsTr("Motion"), rows: [
            page.toggle(qsTr("Reduce motion"), "sliders-horizontal", "reducedMotion", false),
            page.segmented(qsTr("Animation speed"), "gauge", "motionSpeed", page.speeds, App.settings.motionSpeed || "default", { off: App.settings.reducedMotion === true })] },
        { label: qsTr("Sections"), rows: [
            page.part("comic", qsTr("Comics"), "book-open"),
            page.part("novel", qsTr("Novels"), "book-text"),
            page.part("anime", qsTranslate("ShowsPage", "Shows"), "tv"),
            { kind: "toggle", label: qsTr("Music"), icon: "music", on: Router.sectionShown("music"), set: (v) => Router.setMusicShown(v) }] }
    ]
}
