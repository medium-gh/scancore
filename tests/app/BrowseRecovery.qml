import QtQuick
import Scancore

// A slow listing must not erase cached titles, advance pagination, or
// overwrite the results of a newer search.
Item {
    id: test
    property var failures: []
    function check(condition, label) {
        if (!condition) failures.push(label)
    }
    Component {
        id: request
        QtObject {
            property bool loading: true
            property bool ok: false
            property int status: 0
            property var partial: null
            property string error: ""
            property string verifyUrl: ""
            signal finished(var result)
            function cancel() { loading = false }
            function succeed(title) {
                loading = false
                ok = true
                finished({items: [{id: title, title: title}], hasNextPage: false})
            }
        }
    }
    QtObject {
        id: fixture
        function sources() {
            return [{key: "cloudstream:test", label: "Test", enabled: true, canBrowse: true},
                    {key: "cloudstream:working", label: "Working source", enabled: true, canBrowse: true},
                    {key: "cloudstream:disabled", enabled: false, canBrowse: true}]
        }
        function filters(key) { return request.createObject(test) }
        function browse(key, listing, next, query, filters) { return request.createObject(test) }
    }
    SourcePage {
        id: page
        width: 412
        height: 870
        sourceKey: "cloudstream:test"
        service: fixture
    }
    Component.onCompleted: Qt.callLater(() => {
        page.filtersTask.finished([{type: "select", name: "Section", state: 0, values: ["One", "Two"]}])
        const slow = page.task
        slow.partial = {items: [{id: "saved", title: "Saved"}]}
        test.check(page.cached && page.shownItems[0]?.id === "saved", "no stale listing")
        slow.status = 504
        slow.error = "Timed out"
        slow.loading = false
        test.check(page.timedOut && page.canChooseSection && page.cached && !page.pageNumber, "timeout recovery")
        test.check(page.alternativeSources.length === 1 && page.alternativeSources[0].value === "cloudstream:working",
                   "alternate source selection")
        page.more(true)
        page.task.succeed("fresh")
        test.check(page.pageNumber === 1 && page.shownItems.length === 1 && page.shownItems[0]?.id === "fresh", "retry")
        page.reload()
        const old = page.task
        page.search("new")
        old.succeed("late")
        page.task.succeed("new")
        test.check(!old.loading && page.items.length === 1 && page.items[0]?.id === "new", "late response")
        console.warn("BROWSE RECOVERY", failures.length ? failures.join(", ") : "passed")
        Qt.exit(failures.length ? 1 : 0)
    })
}
