import QtQuick
import QtTest
import Scancore

Item {
    id: scene
    width: 960
    height: 540
    QtObject {
        id: service
        property var found: ({})
        property int reads: 0
        property string dismissed: ""
        property var applied: []
        function setupOffer() { ++reads; return found }
        function dismissSetupOffer(offer) { dismissed = offer.key }
        function applySetup(repos, packages) { applied = [repos, packages]; return job }
    }
    QtObject {
        id: job
        property bool loading: false
        signal finished(var result)
        signal failed(string message)
    }
    SpatialFocus { id: remote; scope: scene }
    TvExtensionSetup { id: prompt; service: service }
    TestCase {
        name: "TvSetup"
        when: windowShown
        function cleanup() {
            App.tv = false
            Tv.unit = 1
        }
        function test_remote() {
            App.tv = true
            Tv.unit = 0.5
            service.found = { key: "a", devices: ["Phone"], repos: ["r1"], packages: ["p1"] }
            prompt.schedule()
            prompt.available = true
            wait(100)
            prompt.available = false
            service.found = { key: "b", devices: ["Phone", "Laptop"], repos: ["r1", "r2"], packages: ["p1", "p2"] }
            prompt.schedule()
            wait(950)
            compare(service.reads, 0)
            prompt.available = true
            tryCompare(prompt, "opened", true, 3000)
            compare(service.reads, 1)
            const cancel = findChild(prompt.contentItem, "dismissSetup")
            const accept = findChild(prompt.contentItem, "installSetup")
            tryCompare(cancel, "activeFocus", true)
            const corner = prompt.contentItem.mapToItem(null, 0, 0)
            verify(Math.abs(corner.x + prompt.width / 2 - prompt.parent.width / 2) <= 1)
            verify(Math.abs(corner.y + prompt.height / 2 - prompt.parent.height / 2) <= 1)
            verify(remote.windowKey(Qt.Key_Right))
            tryCompare(accept, "activeFocus", true)
            verify(remote.windowKey(Qt.Key_Return))
            compare(service.applied, [["r1", "r2"], ["p1", "p2"]])
            job.finished({ queued: 0, repos: 0 })
            tryCompare(prompt, "visible", false)
            prompt.schedule()
            tryCompare(service, "reads", 2, 3000)
            compare(prompt.visible, false)
            service.found = { key: "c", devices: ["Phone"], repos: ["r3"], packages: ["p3"] }
            prompt.schedule()
            tryCompare(prompt, "opened", true, 3000)
            keyClick(Qt.Key_Back)
            tryCompare(prompt, "visible", false)
            compare(service.dismissed, "c")
        }
    }
}
