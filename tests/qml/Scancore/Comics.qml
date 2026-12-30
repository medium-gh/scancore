pragma Singleton
import QtQuick
QtObject {
    id: service
    property var calls: []
    property var tasks: []
    property Component factory: Component {
        QtObject {
            property bool loading: true
            readonly property bool done: !loading
            property bool ok: false
            property string error: ""
            property string verifyUrl: ""
            property var result: null
            property var partial: null
            property bool cancelled: false
            signal finished(var result)
            signal failed(string message)
            signal progressed(var partial)
            function cancel() { cancelled = true; loading = false }
            function succeed(value) { result = value; loading = false; ok = true; finished(value) }
            function fail(message, url) { error = message; verifyUrl = url || ""; loading = false; failed(message) }
        }
    }
    function task() { return factory.createObject(service) }
    function filters(source) { const t = task(); t.succeed([]); return t }
    function reset() { calls = [] }
    function browse(source, kind, page) { const t = task(); calls = calls.concat([{source, kind, page, task:t}]); return t }
    function search(query, source) { const t = task(); calls = calls.concat([{query, source, task:t}]); return t }
    function resolve(item, language, scope) { const t = task(); calls = calls.concat([{item, language, scope, task:t}]); return t }
    function series(url, summary) { const t = task(); calls = calls.concat([{url, summary, task:t}]); return t }
    function seriesId(url) { return "comic:alpha:" + url }
    function sourceLabel(key) { return key === "alpha" ? "Alpha" : key }
    function catalog(query, filters, catalogKey) { const t = task(); calls = calls.concat([{query, source:"catalog", catalogKey:catalogKey || "", task:t}]); return t }
    signal forYouChanged()
    function related(series, media) { const t = task(); t.succeed([]); return t }
    function characters(series, media) { const t = task(); t.succeed([]); return t }
    function findCharacters(query) { const t = task(); calls = calls.concat([{query, source:"characters", task:t}]); return t }
    function forYou() { const t = task(); t.succeed([]); return t }
    function latest(limit, refresh, scope, listing) {
        const t = task()
        t.succeed({items:[{id:scope+"-"+listing, title:listing}], more:false})
        return t
    }
    function catalogFeeds() { const t = task(); t.succeed({shelves:[]}); return t }
    function catalogList(key, page, period) { const t = task(); t.succeed({items:[], hasNext:false}); return t }
    function sources() { return [{key:"alpha",label:"Alpha",enabled:true,canBrowse:true},{key:"beta",label:"Beta",enabled:true,canBrowse:true},{key:"search-only",label:"Search only",enabled:true,canBrowse:false},{key:"local",label:"On this device",enabled:true}] }
    function builtinSources() { return sources().filter(s => s.key === "alpha" || s.key === "local") }
    function sourceForUrl(url) { return "" }
    function imageReferer(url) { return "" }
    property bool extensions: false
    function hasExtensions() { return extensions }
    function otherLanguages() { return [] }
}
