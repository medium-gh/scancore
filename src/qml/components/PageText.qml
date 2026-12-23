import QtQuick
import Scancore

// The text on a comic's pages, to copy, look up or translate (the page's
// menu, "Text on this page"). What the page reader finds is marked on the
// pages in view, and on the next ones as they come; a tap on a piece puts its
// words on a card along the bottom edge (the top one when the piece is down
// there), where a tap picks a word and a drag several. The marks lie on the
// pages themselves: they scroll and zoom with them.
Item {
    id: root
    anchors.fill: parent
    z: 1000
    visible: shown > 0

    // The language the pages' source is in, what a language model is told
    // (Translator.texts), and the room the system's bars take.
    property string from
    property var context: ({})
    property real insetTop: 0
    property real insetBottom: 0
    // The pages in view, asked for as they go by: {pages: [{url, referer,
    // item (its PanelImage)}], waiting (one is still loading)}.
    property var here: () => ({ pages: [], waiting: false })
    signal closed()

    property bool opened: false
    // The marks of each page in view.
    property var sheets: []
    // The piece picked: its page's marks (null once that page has gone) and
    // which it is, -1 for none; its words stay on the card while it goes.
    property var sheet: null
    property int picked: -1
    property string words
    // The card along the top edge.
    property bool atTop: false
    // Where the page's menu was opened, {item, x, y}: the text there is
    // picked once read.
    property var wanted: null
    // Each piece picked is translated too, until switched off.
    property bool translated: false
    property var translation: null

    property real shown: opened ? 1 : 0
    Behavior on shown { NumberAnimation { duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate } }
    onShownChanged: if (shown === 0 && !opened) forget()

    // `at`: {item, x, y}, a point of a page's picture it was opened from.
    function open(at) {
        forget()
        wanted = at || null
        opened = true
        follow()
        forceActiveFocus()
    }
    function close() {
        if (!opened) return
        opened = false
        closed()
    }
    function forget() {
        for (const s of sheets) if (s) s.destroy()
        sheets = []
        sheet = null
        picked = -1
        wanted = null
        translation = null
        atTop = false
    }

    // Scrolled or turned: the pages it comes to rest on.
    function moved() { if (opened) settle.restart() }
    function turned() {
        if (picked >= 0) pick(null, -1)
        moved()
    }
    Timer { id: settle; interval: 180; onTriggered: root.follow() }
    function follow() {
        if (!opened) return
        const seen = here()
        const kept = []
        for (const s of sheets) {
            if (!s) continue
            if (!s.stale && seen.pages.some(p => p.item === s.parent && p.url === s.page.url)) { kept.push(s); continue }
            if (s === sheet) sheet = null
            s.destroy()
        }
        for (const p of seen.pages)
            if (!kept.some(s => s.parent === p.item)) kept.push(marks.createObject(p.item, { page: p }))
        sheets = kept
        if (seen.waiting) settle.restart()
    }
    function again() { for (const s of sheets) if (s && s.task && !s.task.loading && !s.task.ok) s.read() }

    // What there is on the pages in view.
    readonly property var pieces: {
        const all = []
        for (const s of sheets) if (s) for (const b of s.blocks) all.push(b.text)
        return all
    }
    readonly property bool reading: sheets.some(s => s && !!s.task && s.task.loading)
    readonly property string failure: {
        for (const s of sheets) if (s && s.task && !s.task.loading && !s.task.ok) return s.task.error || qsTr("The page's text could not be read.")
        return ""
    }

    // A tap: the text there, a finger's slack around it; beside any, the
    // card closes, then the marks.
    function tap(sceneX, sceneY) {
        let best = null, which = -1, nearest = 14
        for (const s of sheets) {
            if (!s) continue
            const p = s.mapFromItem(null, sceneX, sceneY)
            for (let i = 0; i < s.blocks.length; i++) {
                const far = s.distance(i, p.x, p.y) * s.zoom
                if (far < nearest) { best = s; which = i; nearest = far }
            }
        }
        if (!best && picked < 0) close()
        else pick(best, which)
    }
    function pick(from, i) {
        sheet = from
        picked = from ? i : -1
        translation = null
        if (picked < 0) return
        words = from.blocks[i].text
        written.deselect()
        writing.contentY = 0
        if (translated) translate()
        Qt.callLater(place)
    }
    // A page was read: the text its menu was opened on.
    function arrived(s) {
        if (!wanted || wanted.item !== s.parent) return
        const at = wanted
        wanted = null
        for (let i = 0; i < s.blocks.length && picked < 0; i++)
            if (s.distance(i, at.x, at.y) * s.zoom < 14) pick(s, i)
    }
    // Out of the way of the piece picked, when one of the edges is.
    function place() {
        if (picked < 0 || !sheet) return
        const b = sheet.blocks[picked]
        if (!b) return
        const top = sheet.mapToItem(root, 0, b.y * sheet.height).y
        const bottom = sheet.mapToItem(root, 0, (b.y + b.h) * sheet.height).y
        const below = bottom > root.height - insetBottom - card.goal - 24
        const above = top < insetTop + card.goal + 24
        if (below !== above) atTop = below
    }
    function translate() { translation = Translator.texts([words], from, context) }

    readonly property string chosen: written.selectedText.trim()
    // A dictionary on a computer wants a word or a few; phones hand the
    // text to an app, which takes a whole sentence too.
    readonly property bool canLookUp: chosen.length > 0 || App.mobile || !/\s/.test(words.trim())
    function lookUp() { App.lookUp(chosen || words) }
    function copy(text) {
        App.copy(text)
        copied.restart()
    }
    Timer { id: copied; interval: 1400 }

    // (Escape is the reader's: handleBack.)
    Shortcut { sequences: [StandardKey.Copy]; enabled: root.opened && root.picked >= 0; onActivated: root.copy(root.chosen || root.words) }
    Shortcut { sequences: [StandardKey.SelectAll]; enabled: root.opened && root.picked >= 0; onActivated: written.selectAll() }

    // One page's marks, made on its picture (and gone with it).
    Component {
        id: marks
        Item {
            id: marked
            property var page
            property var task: null
            function read() { task = Translator.read(page.url, page.referer, root.from) }
            Component.onCompleted: read()
            anchors.fill: parent
            readonly property real zoom: parent ? Math.max(0.25, parent.zoom) : 1
            // Another page is in its place now.
            property bool stale: false
            visible: !stale
            opacity: root.shown
            Connections {
                target: marked.parent
                function onSourceChanged() {
                    marked.stale = true
                    if (root.sheet === marked) root.pick(null, -1)
                    root.moved()
                }
            }

            // The pieces of text on the part of the page that is shown (its
            // borders may be cropped, or half of it shown), in shares of it.
            readonly property var blocks: {
                const all = task && task.ok ? Array.from(task.result.blocks) : []
                const part = parent ? parent.shownRect : Qt.rect(0, 0, 1, 1)
                if (!(part.width > 0 && part.height > 0)) return []
                return all.map(b => ({ x: (b.x - part.x) / part.width, y: (b.y - part.y) / part.height, w: b.w / part.width, h: b.h / part.height, text: b.text }))
                          .filter(b => b.x + b.w / 2 > 0 && b.x + b.w / 2 < 1 && b.y + b.h / 2 > 0 && b.y + b.h / 2 < 1)
            }
            onBlocksChanged: if (blocks.length) root.arrived(marked)
            // How far (x, y) is from a piece.
            function distance(i, x, y) {
                const b = blocks[i]
                return Math.hypot(Math.max(b.x * width - x, x - (b.x + b.w) * width, 0), Math.max(b.y * height - y, y - (b.y + b.h) * height, 0))
            }

            Repeater {
                model: marked.blocks
                Rectangle {
                    id: mark
                    required property int index
                    required property var modelData
                    readonly property bool chosen: root.sheet === marked && index === root.picked
                    readonly property real pad: 4 / marked.zoom
                    x: modelData.x * marked.width - pad
                    y: modelData.y * marked.height - pad
                    width: modelData.w * marked.width + 2 * pad
                    height: modelData.h * marked.height + 2 * pad
                    radius: Math.min(8 / marked.zoom, width / 2, height / 2)
                    // (The same on every page: black on white, white on black.)
                    color: chosen ? "#523b82f6" : "#243b82f6"
                    border.width: Math.max(1, Math.round((chosen ? 2.4 : 1.6) / marked.zoom))
                    border.color: chosen ? "#3b82f6" : "#c43b82f6"
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    // One after another, from the top.
                    opacity: 0
                    scale: 0.94
                    SequentialAnimation {
                        running: true
                        PauseAnimation { duration: Motion.reduced ? 0 : Math.min(mark.index, 12) * 18 }
                        ParallelAnimation {
                            NumberAnimation { target: mark; property: "opacity"; to: 1; duration: Motion.fast }
                            NumberAnimation { target: mark; property: "scale"; to: 1; duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
                        }
                    }
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                }
            }
        }
    }

    Rectangle {
        id: card
        // Its height once it has settled.
        readonly property real goal: (root.picked >= 0 ? text.implicitHeight : status.implicitHeight) + 24
        // From the bottom edge (0) to the top one (1).
        property real side: root.atTop ? 1 : 0
        Behavior on side { NumberAnimation { duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
        readonly property real low: root.height - root.insetBottom - 16 - height
        readonly property real high: root.insetTop + 16
        x: (root.width - width) / 2
        y: low + (high - low) * side + (1 - root.shown) * 28 * (root.atTop ? -1 : 1)
        width: Math.min(root.width - 24, 560)
        height: goal
        Behavior on height { enabled: root.shown === 1; NumberAnimation { duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate } }
        opacity: root.shown
        radius: Theme.radiusXl
        // (Over a page: never see-through, dark as the reader's bars are.)
        color: "#f5161618"
        border.width: 1
        border.color: "#2effffff"

        // The card's own: nothing under it hears its taps.
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (wheel) => wheel.accepted = true }

        // What there is to do, while nothing is picked.
        Item {
            id: status
            readonly property bool some: root.pieces.length > 0
            readonly property bool failed: !some && !root.reading && root.failure !== ""
            x: 12; y: 12
            width: parent.width - 24
            implicitHeight: Math.max(36, said.implicitHeight)
            opacity: root.picked < 0 ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            Spinner { id: turning; x: 4; anchors.verticalCenter: parent.verticalCenter; size: 18; visible: root.reading; color: "#c9c9cf" }
            Text {
                id: said
                anchors.verticalCenter: parent.verticalCenter
                x: root.reading ? 34 : 6
                width: buttons.x - x - 8
                text: status.some ? qsTr("Tap some text")
                    : root.reading ? qsTr("Reading the page…")
                    : status.failed ? root.failure : qsTr("No text found on this page.")
                color: "#ececee"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                wrapMode: Text.Wrap
            }
            Row {
                id: buttons
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                ScButton {
                    anchors.verticalCenter: parent.verticalCenter
                    compact: true
                    visible: status.some
                    text: qsTr("Copy all")
                    onClicked: {
                        root.copy(root.pieces.join("\n"))
                        root.close()
                        Router.toast(qsTr("Copied"), "success")
                    }
                }
                ScButton {
                    anchors.verticalCenter: parent.verticalCenter
                    compact: true
                    visible: status.failed
                    text: qsTr("Try again")
                    onClicked: root.again()
                }
                IconButton { diameter: 36; iconName: "x"; iconColor: "white"; tip: qsTr("Close"); onClicked: root.close() }
            }
        }

        // The words picked.
        Column {
            id: text
            x: 12; y: 12
            width: parent.width - 24
            spacing: 10
            opacity: root.picked >= 0 ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }

            Flickable {
                id: writing
                x: 6
                width: parent.width - 12
                height: Math.min(contentHeight, root.height * 0.32)
                contentHeight: inside.height
                interactive: contentHeight > height + 1
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                Column {
                    id: inside
                    width: writing.width
                    spacing: 10
                    TextEdit {
                        id: written
                        width: parent.width
                        readOnly: true
                        activeFocusOnPress: false
                        persistentSelection: true
                        text: root.words
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        color: "#f7f7f8"
                        selectionColor: "#3b82f6"
                        selectedTextColor: "white"
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textLg + 1
                        MouseArea {
                            id: finger
                            anchors.fill: parent
                            cursorShape: Qt.IBeamCursor
                            property int start: 0
                            property bool dragged: false
                            property point down
                            onPressed: (mouse) => {
                                down = Qt.point(mouse.x, mouse.y)
                                start = written.positionAt(mouse.x, mouse.y)
                                dragged = false
                            }
                            onPositionChanged: (mouse) => {
                                if (!dragged && Math.hypot(mouse.x - down.x, mouse.y - down.y) < (App.mobile ? 10 : 4)) return
                                dragged = true
                                written.select(start, written.positionAt(mouse.x, mouse.y))
                            }
                            onClicked: (mouse) => {
                                if (dragged) return
                                const at = written.positionAt(mouse.x, mouse.y)
                                // Again on what is picked: nothing is.
                                const again = written.selectedText && at >= written.selectionStart && at <= written.selectionEnd
                                written.deselect()
                                if (again) return
                                written.cursorPosition = at
                                written.selectWord()
                                // (A comma, a bracket or a space is no word.)
                                if (/^[\s!-\/:-@\[-`{-~\u00a1-\u00bf\u2010-\u206f\u3000-\u303f\uff01-\uff0f\uff1a-\uff20\uff3b-\uff40\uff5b-\uff65]*$/.test(written.selectedText)) written.deselect()
                            }
                        }
                    }
                    Rectangle { visible: into.visible || waiting.visible; width: parent.width; height: 1; color: "#26ffffff" }
                    Spinner { id: waiting; size: 18; visible: !!root.translation && root.translation.loading; color: "#c9c9cf" }
                    Text {
                        id: into
                        width: parent.width
                        visible: !!root.translation && !root.translation.loading
                        text: !root.translation ? "" : root.translation.ok ? String(root.translation.result[0] || "") : root.translation.error || ""
                        color: root.translation && root.translation.ok ? "#c4c4ca" : "#9a9aa2"
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textLg
                        wrapMode: Text.Wrap
                    }
                }
            }
            Item {
                width: parent.width
                height: Math.max(36, actions.height)
                Flow {
                    id: actions
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 44
                    spacing: 6
                    ScButton {
                        property real held: 0
                        compact: true
                        // A tick in its place for a moment, as wide as it was.
                        width: copied.running ? held : implicitWidth
                        text: copied.running ? "" : qsTr("Copy")
                        iconName: copied.running ? "check" : ""
                        onClicked: {
                            if (!copied.running) held = width
                            root.copy(root.chosen || root.words)
                        }
                    }
                    ScButton { compact: true; text: qsTr("Look up"); enabled: root.canLookUp; onClicked: root.lookUp() }
                    ScButton {
                        compact: true
                        visible: Translator.textReady
                        variant: root.translated ? "primary" : "secondary"
                        text: qsTr("Translate")
                        onClicked: {
                            root.translated = !root.translated
                            if (root.translated) root.translate()
                            else root.translation = null
                        }
                    }
                }
                IconButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    diameter: 36
                    iconName: "x"
                    iconColor: "white"
                    tip: qsTr("Close")
                    onClicked: root.close()
                }
            }
        }
    }
}
