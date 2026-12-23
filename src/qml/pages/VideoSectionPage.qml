import QtQuick
import Scancore

// The Shows section: ShowsPage about the anime catalogue, or about films and
// series too (its place menu, and Settings → Shows). Another choice is
// another page, which comes up in the place of the last.
Item {
    id: page
    readonly property string kind: App.settings.videoSection === "shows" ? App.settings.showsKind || "all" : "anime"
    function pick(kind) {
        if (kind !== "anime") App.setSetting("showsKind", kind)
        App.setSetting("videoSection", kind === "anime" ? "anime" : "shows")
    }
    function search(text) { view.item?.search(text) }
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: view.item?.inUse ?? true
    readonly property Flickable scroller: view.item?.scroller ?? null
    readonly property bool overTop: view.item?.overTop ?? true
    // What the page inside keeps, as one value.
    property var inner: null
    function gather() { return view.item ? Array.from(view.item.keeps || []).map(name => [name, view.item[name]]) : null }
    onInnerChanged: if (inner && view.item) for (const [name, value] of inner) view.item[name] = value
    onKindChanged: if (view.item) { build(); if (!Motion.reduced) come.restart() }
    Component.onCompleted: build()
    function build() { view.setSource("ShowsPage.qml", { kind: kind }) }
    Loader {
        id: view
        anchors.fill: parent
    }
    Connections {
        target: view.item
        function onPicked(kind) { Qt.callLater(page.pick, kind) }
    }
    NumberAnimation { id: come; target: view; property: "opacity"; from: 0; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
}
