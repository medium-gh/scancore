import QtQuick
import QtTest
import Scancore

Item {
    width: 480
    height: 640
    TorBoxPairing { id: pairing }
    SignalSpy { id: linked; target: pairing; signalName: "linked" }
    TestCase {
        name: "TorBoxPairing"
        when: windowShown
        function test_cancelAndRetry() {
            pairing.open()
            tryCompare(pairing, "opened", true)
            const first = pairing.task
            first.progressed({ code: "012345", seconds: 600, url: "https://torbox.app/" })
            compare(pairing.code, "012345")
            pairing.close()
            tryCompare(pairing, "visible", false)
            verify(first.cancelled)
            compare(pairing.url, "")
            pairing.open()
            tryCompare(pairing, "opened", true)
            first.succeed(true)
            compare(linked.count, 0)
            pairing.task.fail("Expired")
            compare(pairing.problem, "Expired")
            pairing.start()
            compare(pairing.problem, "")
            pairing.task.succeed(true)
            tryCompare(pairing, "visible", false)
            compare(linked.count, 1)
        }
    }
}
