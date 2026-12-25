import QtQuick
import Scancore

// For series whose extension is not on this device: installs it from the
// repository that lists it, so they stay where they are. Shown only when one
// does.
ScButton {
    id: button
    property string sourceKey: ""
    readonly property var offer: { App.dependOn(Extensions.revision); return /^[a-z]+:./.test(sourceKey) ? Extensions.offering(sourceKey) : ({}) }
    property var task: null
    // Its sources are listed.
    signal installed()

    visible: !!offer.pkg && !offer.installed && !!offer.ready
    iconName: "download"
    loading: Extensions.installing.indexOf(offer.kind + ":" + offer.pkg) >= 0
    text: qsTranslate("ExtensionsPage", "Install")
    onClicked: {
        if (loading) return
        task = Extensions.install(offer.kind, offer.pkg)
        task.finished.connect((r) => { if (!r.trusted) Router.toast(r.name + qsTranslate("AnimeDetails", " installed. Trust it under Installed to use it."), "success") })
        task.failed.connect((e) => Router.toast(e, "error"))
    }
    Connections {
        target: Extensions
        enabled: !!button.task && button.task.ok
        function onExtensionsChanged() { button.task = null; button.installed() }
    }
}
