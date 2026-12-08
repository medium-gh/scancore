import QtQuick
import Scancore

// Read the same diagnostic snapshot offered by Settings. Only synthetic
// credentials are written so a failed regression test is safe to inspect.
Item {
    RecentSearches { id: searches; key: "recentComicSearches" }
    property var health
    Component.onCompleted: {
        const marker = "fixture" + "PrivateValue"
        for (const line of [
                "Authorization: Bearer " + marker,
                "Set-Cookie: sid=" + marker + "; Secure",
                '{"refresh_token":"' + marker + '"}',
                "https://user:" + marker + "@example.invalid/path?opaque=" + marker,
                "Basic " + marker,
                marker + "@example.invalid",
                "/home/" + marker + "/reader"
            ]) console.warn(line)
        console.warn("fixture public diagnostic")
        const report = App.diagnostics()
        const passed = !report.includes(marker) && report.includes("fixture public diagnostic")
            && report.includes("[redacted]") && report.includes("example.invalid/path")
        const exported = App.sanitizeDiagnostics("Set-Cookie: sid=" + marker + "\nfixture public diagnostic")
        searches.remember("fixture public search")
        App.setSetting("incognito", true)
        searches.remember(marker)
        const hidden = !searches.items.length
        App.setSetting("incognito", false)
        const privateHistory = hidden && searches.items.includes("fixture public search") && !searches.items.includes(marker)
        health = Extensions.diagnostics()
        health.finished.connect(value => {
            const ok = passed && privateHistory && !exported.includes(marker) && exported.includes("fixture public diagnostic")
                && value.database === "ok" && value.schema >= 14 && value.cacheWritable && value.cacheFreeMiB >= 0
            console.warn("DIAGNOSTICS", ok ? "passed" : "health or privacy check failed")
            Qt.exit(ok ? 0 : 1)
        })
        health.failed.connect(() => Qt.exit(1))
    }
}
