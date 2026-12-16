import QtQuick
import Scancore

// Throwaway profile. An optional loopback fixture exercises login and posts.
Item {
    id: test
    property int step: 0
    property var work
    property var errors: []
    readonly property string server: App.startAction.fixture || ""
    function check(value, label) {
        if (!value) errors.push(label)
    }
    function toggles(item) {
        let result = []
        for (const child of item.children) {
            if (child instanceof Toggle) result.push(child)
            else result = result.concat(toggles(child))
        }
        return result
    }
    AccountPrivacy { id: settings; width: 340 }
    PostIdentity { id: identity; width: 340 }
    Discussion { id: comments; active: false; width: 340 }
    Reviews { id: reviews; active: false; width: 340 }
    Component.onCompleted: App.setSetting("onboarded", true)
    Timer {
        interval: 250
        repeat: true
        running: true
        onTriggered: {
            if (work?.loading) return
            switch (step++) {
            case 0:
                if (App.startAction.restart) {
                    check(Account.localOnly && Account.signedIn && identity.anonymous, "restart")
                    step = 8
                    return
                }
                check(!Account.localOnly && !identity.anonymous, "initial settings")
                const switches = test.toggles(settings)
                switches[0].click()
                switches[1].click()
                break
            case 1:
                check(Account.localOnly && identity.anonymous, "defaults")
                test.toggles(identity)[0].click()
                check(!identity.anonymous && App.settings.anonymousPosts, "per post")
                identity.reset()
                identity.existing = { anonymous: false }
                check(!identity.anonymous, "named review")
                identity.existing = { anonymous: true }
                identity.choice = false
                check(identity.anonymous, "anonymous edit")
                work = Sync.useFolder("")
                break
            case 2:
                check(!work.ok && work.error.includes("local-only"), "folder")
                work = Sync.useWebDav("", "", "")
                break
            case 3:
                check(!work.ok && work.error.includes("local-only"), "webdav")
                if (!server) { step = 8; return }
                check(!Account.setSite(server), "server")
                work = Account.signIn("reader@example.invalid", "test-only")
                break
            case 4:
                check(Account.signedIn && !Account.syncing, "signed in")
                check(comments.mine({mine: true, user: {username: "Anonymous"}}), "owns")
                check(!comments.mine({mine: false, user: Account.user}), "other")
                work = Account.sync()
                break
            case 5:
                check(!work.ok && !Account.syncing, "manual sync")
                comments.thread = {seriesName: "Sample", mediaType: "COMIC", chapterName: "First"}
                work = comments.post("Private comment", "", true)
                break
            case 6:
                check(work.ok, "comment")
                reviews.thread = comments.thread
                reviews.save("Private review")
                work = reviews.saveTask
                break
            case 7:
                check(work.ok, "review")
                break
            case 8:
                if (!server || App.startAction.restart) {
                    if (Account.signedIn) Account.signOut(true)
                    Account.setLocalOnly(false)
                    check(!Account.localOnly, "restore")
                }
                console.warn("PRIVACY", errors.length ? errors.join(", ") : "passed")
                Qt.exit(errors.length ? 1 : 0)
            }
        }
    }
}
