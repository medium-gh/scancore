pragma Singleton
import QtQuick
QtObject {
    property string settingsJump: ""
    property var rowPlaces: ({})
    property var animeStatus: ({})
    property var wordPlaces: ({})
    function dayText(day, shape) { return Qt.formatDate(day, "d MMMM") }
    function birthdayText(born) { return born ? "Birthday " + born : "" }
    function sectionShown(section) { return true }
    function shelfWord(key) { return key }
    function keepTask(old, task) { return task.result }
    readonly property bool showAnimeStatus: true
    property int menus: 0
    function seriesMenu(item, anchor, x, y) { menus++ }
    property var opened: []
    property var shell: null
    property var toasts: []
    function toast(message, kind, action) { toasts = toasts.concat([{ message, kind }]) }
    function refererOf(item) { return "" }
    function unitText(title) { return String(title || "") }
    function keep(old, result) { return result }
    function takeRepositoryLink(text) { return false }
    function extensionAnime(source) { return /^aniyomi:/.test(source || "") }
    function word(text) { return String(text || "").replace(/^side story$/, "Side story") }
    function openSeries(item, cover) {
        opened = opened.concat([item])
        if (shell) shell.push("pages/ComicDetails.qml", { summary: item })
    }
    property var unsourced: []
    function openUnsourced(entry, note) { unsourced = unsourced.concat([{ entry, note }]) }
    property int backs: 0
    function back() { backs++ }
    function openSource() { throw new Error("Source selection must stay inline") }
    function shelfTitle(key) { return key }
    function unitDetail(entry) {
        const unit = String(entry.unitTitle || "").trim()
        const title = String(entry.title || "").trim()
        if (!title || !unit.toLowerCase().startsWith(title.toLowerCase())) return unit
        return unit.slice(title.length).replace(/^[\s:\-|]+/, "").trim()
    }
    function seenToEnd(item, watch) {
        if (!watch) return false
        const episodes = Number(item.episodes || (item.extra && item.extra.episodes) || watch.episodes || 0)
        return watch.category === "completed" || (!!watch.completed && episodes > 0 && Number(watch.episode) >= episodes)
            || (episodes > 0 && Number(watch.known || 0) >= episodes && Number(watch.unwatched) === 0)
    }
}
