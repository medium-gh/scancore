import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Window
import Scancore

// Full-window novel reader with adjustable typography, reading themes,
// remembered position and the next chapter loaded ahead. Reads aloud with the
// system's voices (Speech), following the spoken paragraph, and can scroll
// by itself.
Rectangle {
    id: reader
    property var series: ({})
    property var chapters: []
    property int index: 0
    // Where to open the first chapter ({block}), a page bookmark's place,
    // instead of where it was left.
    property var startAt: null

    readonly property var unit: chapters[index] || ({})
    readonly property bool hasPrev: index > 0
    readonly property bool hasNext: index < chapters.length - 1
    property var task: null
    property var previousTask: null
    readonly property bool runsBack: opt("novelContinuous") !== false && !translating && hasPrev && blocks.length > 0
    property var nextTask: null
    property int nextFor: -1
    // Continuous reading (on by default): the next chapter runs on below this
    // one, its title and first paragraphs, and becomes the chapter shown as
    // its title reaches the top, where it is on screen. Not while
    // translating (its text would change as it is translated).
    readonly property bool runsOn: opt("novelContinuous") !== false && !translating && hasNext
    readonly property bool nextReady: runsOn && nextTask !== null && nextFor === index + 1 && nextTask.ok
                                      && (nextTask.result.blocks || []).length > 0
    // Where the chapter's first line sits on screen with the list at its top.
    readonly property real headTop: 110 + (topBar.twoRows ? 46 : 0) + insetTop
    function prefetchNext() {
        if (!hasNext || nextFor === index + 1) return
        nextFor = index + 1
        nextTask = Novels.chapter(chapters[index + 1].url, series.id)
    }
    property bool runningOn: false
    // A small pull past the start of the chapter, also reachable by wheel.
    function runBack() {
        if (runningOn || !runsBack || flick.dragging || flick.originY - flick.contentY < 32) return
        if (!previousTask) previousTask = Novels.chapter(chapters[index - 1].url, series.id)
        if (previousTask.loading) return
        if (!previousTask.ok || !(previousTask.result.blocks || []).length) {
            Router.toast(previousTask.error || qsTr("Could not load the previous chapter."), "error")
            previousTask = null
            flick.contentY = flick.originY
            return
        }
        const shownAt = headTop + flick.originY - flick.contentY
        const velocity = flick.flicking ? flick.verticalVelocity : 0
        const easing = wheel.ease.running ? wheel.target - flick.contentY : null
        runningOn = true
        flick.cancelFlick()
        wheel.ease.stop()
        load(index - 1, false, true)
        flick.forceLayout()
        // The chapter just left is now the footer. Keep its title in place.
        flick.positionViewAtIndex(blocks.length - 1, ListView.End)
        flick.forceLayout()
        flick.contentY = Math.max(flick.originY, flick.footerItem.y + flick.footerItem.startsAt - shownAt)
        if (velocity < 0) flick.flick(0, -velocity)
        else if (easing !== null && easing < 0) wheel.scrollTo(flick.contentY + easing)
        runningOn = false
    }
    Connections {
        target: reader.previousTask
        function onFinished() { Qt.callLater(reader.runBack) }
        function onFailed() { Qt.callLater(reader.runBack) }
    }
    // Carry the next chapter's title and any scroll over the boundary.
    function runOn() {
        if (runningOn || !nextReady || flick.dragging || !flick.footerItem || !flick.footerItem.runOn) return
        const shownAt = flick.footerItem.y + flick.footerItem.startsAt - flick.contentY
        if (shownAt > headTop) return
        runningOn = true
        const velocity = flick.flicking ? flick.verticalVelocity : 0
        const easing = wheel.ease.running ? wheel.target - flick.contentY : null
        flick.cancelFlick()
        wheel.ease.stop()
        finished = true
        load(index + 1, false, true)
        flick.forceLayout()
        flick.contentY = (flick.headerItem ? flick.headerItem.y : flick.originY) + headTop - shownAt
        if (velocity !== 0) flick.flick(0, -velocity)
        else if (easing !== null) wheel.scrollTo(flick.contentY + easing)
        runningOn = false
    }
    readonly property var blocks: task && task.ok ? task.result.blocks : []
    // The chapter translated (Translator), paragraph by paragraph, from the
    // source's language (WTR-LAB's raw Chinese novels, and any other).
    // Remembered per series (Library: translate); with Settings → Reading →
    // Translate novels in other languages, it starts by itself whenever the
    // source's language is not the one translated into (WTR-LAB, in English,
    // for someone reading in Spanish).
    property bool translating: App.startAction.translate === true || startsTranslated()
    function startsTranslated() {
        const own = series.id ? Library.seriesSettings(series.id).translate : undefined
        if (own !== undefined && own !== null) return own === true
        const from = String(translateFrom).split(/[-_]/)[0]
        return App.settings.translateNovelsAuto === true && Translator.textReady && from !== ""
            && from !== String(Translator.target).split(/[-_]/)[0]
    }
    readonly property string translateFrom: {
        const key = series.source || ""
        const found = key ? Novels.sources().find(s => s.key === key) : null
        return found && found.language ? String(found.language) : ""
    }
    property var translateTask: null
    readonly property var translated: translating && translateTask && translateTask.ok ? translateTask.result : []
    function translateChapter() {
        translateTask = translating && blocks.length
            ? Translator.texts(blocks.map(b => b.kind === "break" ? "" : (b.text || "")), translateFrom,
                { work: series.title || "", scope: String(series.id || series.sourceUrl || series.title || ""), chapter: unit.title || "" }) : null
    }
    onBlocksChanged: if (translating) translateChapter()
    onTranslatingChanged: translateChapter()
    readonly property string translateTarget: Translator.target
    onTranslateTargetChanged: if (translating) translateChapter()
    Connections {
        target: reader.translateTask
        function onFailed(error) {
            Router.toast(error, "error")
            reader.translating = false
        }
    }
    function plainHtml(text) { return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    property bool barsShown: true
    property bool byTouch: App.mobile
    // Text offsets belong to a particular chapter and paragraph. Check the
    // original words as well, so edits and translations cannot move a mark.
    property var marks: series.id ? Library.seriesSettings(series.id).highlights || [] : []
    // The words last found (BookFind), marked for a while.
    property var found: null
    Timer { id: foundRest; interval: 12000; onTriggered: reader.found = null }
    function showFound(place) {
        found = { key: (chapters[place.chapter] || {}).key || "", block: place.block, start: place.start, end: place.end, quote: place.quote, found: true }
        foundRest.restart()
        if (speaking) stopSpeaking()
        if (place.chapter === index) goToBlock(place.block)
        else { startAt = { block: place.block }; load(place.chapter) }
    }
    property var selection: null
    readonly property string menuText: selection?.selectedText || ""
    property bool nativeMenu: false
    property bool draggingHandle: false
    function hideReaderMenu() {
        menuDelay.stop()
        if (nativeMenu) App.readerMenu(reader, Qt.rect(0, 0, 0, 0), [])
        nativeMenu = false
    }
    function updateReaderMenu() {
        if (Qt.platform.os !== "ios") return
        hideReaderMenu()
        if (visible && menuText && !draggingHandle) menuDelay.restart()
    }
    onMenuTextChanged: updateReaderMenu()
    onSelectionChanged: updateReaderMenu()
    onDraggingHandleChanged: updateReaderMenu()
    onVisibleChanged: if (selection) updateReaderMenu()
    onWidthChanged: if (selection) updateReaderMenu()
    onHeightChanged: if (selection) updateReaderMenu()
    Timer {
        id: menuDelay
        interval: 120
        onTriggered: {
            const t = reader.selection
            if (!t || !reader.menuText || reader.draggingHandle) return
            const a = t.positionToRectangle(t.selectionStart)
            const b = t.positionToRectangle(t.selectionEnd)
            const pos = t.mapToItem(reader, a.y === b.y ? Math.min(a.x, b.x) : 0, a.y)
            const area = Qt.rect(pos.x, pos.y, a.y === b.y ? Math.max(2, Math.abs(b.x - a.x)) : t.width, b.y + b.height - a.y)
            const mark = App.settings.incognito || !reader.series.id ? "" : t.overlaps ? qsTr("Remove highlight") : qsTr("Highlight")
            reader.nativeMenu = App.readerMenu(reader, area, [qsTr("Copy"), qsTr("Look up"), mark, qsTranslate("ThemeSettings", "Share"),
                                                           qsTranslate("LibraryPage", "Select all")])
        }
    }
    function readerAction(action) {
        if (!selection) return
        if (action === 2) return saveHighlight(selection.overlaps)
        if (action === 4) {
            selection.selectAll()
            updateReaderMenu()
            return
        }
        if (action === 0) App.copy(menuText)
        clearSelection()
    }
    function clearSelection() {
        const old = selection
        selection = null
        if (old) old.deselect()
    }
    function saveHighlight(remove) {
        const t = selection
        if (!t || !t.selectedText || !series.id || !t.chapterKey || App.settings.incognito) return
        const start = t.selectionStart - t.indentSize
        const end = t.selectionEnd - t.indentSize
        if (end <= 0) return
        const kept = marks.filter(m => !t.matches(m) || m.end <= start || m.start >= end)
        if (!remove) kept.push({ key: t.chapterKey, block: t.blockIndex, start: Math.max(0, start), end,
            quote: t.getText(Math.max(t.indentSize, t.selectionStart), t.selectionEnd) })
        clearSelection()
        Library.setSeriesSetting(series.id, "highlights", kept.length ? kept : null)
        marks = kept
    }
    onIndexChanged: {
        clearSelection()
        pager.forget()
    }
    onFontSizeChanged: pager.forget()

    component Passage: TextEdit {
        id: passage
        required property int blockIndex
        required property string chapterKey
        required property var paragraph
        required property string markup
        readonly property int indentSize: reader.indent && paragraph.kind === "paragraph" ? 1 : 0
        objectName: "novelPassage"
        readOnly: true
        // Under a finger the page takes the touches (see the list): a text
        // that selects by mouse keeps every press on it, so taps did nothing
        // and a quick swipe over the words did not scroll.
        enabled: !reader.byTouch
        selectByMouse: true
        persistentSelection: true
        activeFocusOnPress: false
        selectionColor: Theme.accent
        selectedTextColor: Theme.accentInk
        visible: paragraph.kind !== "break" && paragraph.kind !== "image"
        width: parent.width
        leftPadding: paragraph.kind === "quote" ? 22 : 0
        textFormat: TextEdit.RichText
        text: '<p style="margin:0;line-height:' + Math.round(reader.lineHeight * 100) + '%">'
            + (indentSize ? "\u2003" : "") + markup + '</p>'
        onLinkActivated: link => reader.openNote(link)
        color: reader.look.text
        font.family: paragraph.kind === "heading" ? Theme.fontDisplay : reader.fontFamily
        font.pixelSize: paragraph.kind === "heading" ? Math.round(reader.fontSize * 1.2) : reader.fontSize
        font.weight: paragraph.kind === "heading" ? Font.DemiBold : reader.fontWeight
        font.italic: paragraph.kind === "quote"
        wrapMode: TextEdit.Wrap
        horizontalAlignment: reader.justified ? TextEdit.AlignJustify : TextEdit.AlignLeft
        function matches(m) {
            return m.key === chapterKey && m.block === blockIndex && m.start >= 0 && m.end > m.start
                && m.end + indentSize <= length && getText(m.start + indentSize, m.end + indentSize) === m.quote
        }
        readonly property var highlights: {
            App.dependOn(text)
            const own = reader.marks.filter(m => matches(m))
            return reader.found && matches(reader.found) ? own.concat([reader.found]) : own
        }
        readonly property bool overlaps: highlights.some(m => !m.found && m.start + indentSize < selectionEnd && m.end + indentSize > selectionStart)
        onSelectedTextChanged: {
            if (selectedText) {
                if (reader.selection !== passage) reader.clearSelection()
                reader.selection = passage
            } else if (reader.selection === passage) reader.selection = null
        }
        function reset() { if (reader.selection === passage) reader.clearSelection() }
        onBlockIndexChanged: reset()
        onChapterKeyChanged: reset()
        TapHandler {
            onLongPressed: {
                passage.selectAt(point.position)
            }
        }
        function selectAt(at) {
            cursorPosition = positionAt(at.x, at.y)
            selectWord()
            reader.updateReaderMenu()
        }
        // Draw behind the original glyphs. No rewriting HTML around links,
        // emphasis, entities or the sentence currently being read aloud.
        Repeater {
            model: {
                const lines = []
                App.dependOn(passage.width, passage.contentHeight)
                for (const m of passage.highlights) {
                    let line = null
                    for (let i = m.start + passage.indentSize; i < m.end + passage.indentSize; ++i) {
                        const a = passage.positionToRectangle(i)
                        const b = passage.positionToRectangle(i + 1)
                        const x = a.y === b.y ? b.x : a.x
                        if (!line || line.y !== a.y) {
                            line = { left:a.x, right:a.x, y:a.y, height:a.height, found:m.found === true }
                            lines.push(line)
                        }
                        line.left = Math.min(line.left, a.x, x)
                        line.right = Math.max(line.right, a.x, x)
                    }
                }
                return lines
            }
            Rectangle {
                required property var modelData
                z: -1
                x: modelData.left
                y: modelData.y
                height: modelData.height
                width: modelData.right - modelData.left
                color: modelData.found ? reader.sentenceColor : Theme.isDark(reader.look.bg) ? "#806944" : "#ffe291"
                opacity: modelData.found ? 0.45 : 0.75
                radius: 2
            }
        }
        Rectangle {
            visible: passage.paragraph.kind === "quote"
            width: 3
            height: parent.height
            radius: 2
            color: reader.look.muted
            opacity: 0.5
        }
    }

    // Selection handles live above the list so nearby paragraphs cannot
    // steal the drag. The active paragraph can still scroll with the page.
    Repeater {
        model: reader.selection ? 2 : 0
        MouseArea {
            id: grip
            required property int index
            readonly property var field: reader.selection
            readonly property point pos: {
                App.dependOn(flick.contentY)
                if (!field) return Qt.point(0,0)
                const r = field.positionToRectangle(index ? field.selectionEnd : field.selectionStart)
                return field.mapToItem(reader, r.x, index ? r.y + r.height : r.y)
            }
            z: 12
            x: pos.x - 20
            y: pos.y - (index ? 8 : 32)
            width: 40
            height: 40
            preventStealing: true
            onPressedChanged: reader.draggingHandle = pressed
            onPositionChanged: mouse => {
                if (!field || !pressed) return
                const p = mapToItem(field, mouse.x, mouse.y + (index ? -14 : 14))
                const at = field.positionAt(p.x, p.y)
                if (index && at > field.selectionStart) field.select(field.selectionStart, at)
                if (!index && at < field.selectionEnd) field.select(at, field.selectionEnd)
            }
            Rectangle {
                anchors.centerIn: parent
                width: 16
                height: width
                radius: 8
                color: Theme.accent
            }
        }
    }
    Rectangle {
        z: 13
        visible: !!reader.selection && !reader.nativeMenu && !menuDelay.running && !reader.draggingHandle
        anchors.horizontalCenter: parent.horizontalCenter
        y: {
            const field = reader.selection
            if (!field) return 0
            App.dependOn(flick.contentY)
            const start = field.positionToRectangle(field.selectionStart)
            const end = field.positionToRectangle(field.selectionEnd)
            const above = field.mapToItem(reader, 0, start.y).y - height - 28
            const below = field.mapToItem(reader, 0, end.y + end.height).y + 28
            return Math.max(8, Math.min(reader.height - height - 8, above >= 8 ? above : below))
        }
        width: selectionActions.implicitWidth + 12
        height: selectionActions.implicitHeight + 12
        radius: Theme.radiusLg
        // (Over text: not see-through in Glass.)
        color: Theme.glass ? Theme.alpha(Theme.base, 0.95) : Theme.surface
        border.color: Theme.border
        Row {
            id: selectionActions
            anchors.centerIn: parent
            spacing: 4
            ScButton {
                compact: true
                text: qsTr("Copy")
                onClicked: { App.copy(reader.selection.selectedText); reader.clearSelection() }
            }
            ScButton {
                compact: true
                text: qsTr("Look up")
                onClicked: { App.lookUp(reader.selection.selectedText); reader.clearSelection() }
            }
            ScButton {
                compact: true
                visible: !App.settings.incognito && !!reader.series.id
                text: reader.selection?.overlaps ? qsTr("Remove highlight") : qsTr("Highlight")
                onClicked: reader.saveHighlight(reader.selection.overlaps)
            }
            IconButton { iconName: "x"; tip: qsTr("Clear selection"); onClicked: reader.clearSelection() }
        }
    }
    // Phones: on full screen while the bars are hidden (Settings → Reading).
    readonly property bool systemBarsHidden: App.platform === "android" && App.settings.readerHideBars !== false && !barsShown
    onSystemBarsHiddenChanged: App.setSystemBars(!systemBarsHidden)
    property real lastY: 0
    property var resumePosition: null
    // As wide as the text, or its own size when that is less.
    component Illustration: Item {
        required property var dataBlock
        readonly property alias picture: drawn
        width: parent ? parent.width : 0
        height: drawn.height
        Image {
            id: drawn
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, implicitWidth)
            height: status === Image.Ready ? width * implicitHeight / Math.max(1, implicitWidth) : 0
            asynchronous: true
            autoTransform: true
            sourceSize.width: 1200
            fillMode: Image.PreserveAspectFit
            source: parent.dataBlock.offlineImage !== undefined ? parent.dataBlock.offlineImage
                : parent.dataBlock.image ? App.image(parent.dataBlock.image, parent.dataBlock.referer || "") : ""
            TapHandler {
                enabled: !App.mobile && !Theme.eink && !reader.byTouch
                onTapped: pictureView.get().show(drawn.source)
            }
        }
    }
    // What a book draws above a chapter's title.
    component Opening: Column {
        property var from: []
        width: parent.width
        visible: from.length > 0 && from[0].above === true
        spacing: reader.fontSize * reader.paragraphSpacing
        bottomPadding: reader.fontSize * 0.6
        Repeater {
            model: {
                const at = parent.from.findIndex(b => !b.above)
                return at < 0 ? parent.from.filter(b => b.above) : parent.from.slice(0, at)
            }
            Illustration { required property var modelData; dataBlock: modelData }
        }
    }
    LazyPanel { id: pictureView; PictureView {} }
    // Read to the end of a story that is over: a score for it.
    readonly property bool over: !hasNext && !!series.id && Router.isOver(series)
    LazyPanel { id: scoring; ScoreSheet { seriesId: reader.series.id; ended: Object.assign({}, reader.series, { media: "novel" }) } }
    function askScore() { scoring.open() }
    property bool finished: false

    readonly property var themes: Theme.readingThemes
    // The preset picked for this novel, if any, before the general settings.
    readonly property ReadingPreset preset: ReadingPreset { series: reader.series; media: "novel" }
    function opt(name) { return preset.prefs && preset.prefs[name] !== undefined ? preset.prefs[name] : App.settings[name] }
    function setOpt(name, value) { if (preset.current) preset.set({ [name]: value }); else App.setSetting(name, value) }
    function presetSnapshot() {
        const prefs = {}
        for (const key of ["novelTheme", "novelFont", "novelWeight", "novelSize", "novelLineHeight", "novelParagraphSpacing", "novelWidth", "novelMargin",
                           "novelLandscape", "novelJustify", "novelIndent", "novelContinuous", "novelTapPages", "novelDim", "novelAutoScrollSpeed"])
            if (opt(key) !== undefined) prefs[key] = opt(key)
        return prefs
    }
    function newPreset(name) { preset.add(name, presetSnapshot()) }
    // A page at a time: by the sides of the screen (always on e-ink, which
    // should not scroll), by swiping sideways and by the volume keys.
    readonly property bool tapPages: opt("novelTapPages") === true
    readonly property bool volumeKeys: App.platform === "android" && !App.tv && opt("novelVolumeKeys") === true && !ReadAloud.playing
    onVolumeKeysChanged: App.setVolumeKeys(volumeKeys)
    Connections {
        target: App
        enabled: reader.volumeKeys
        function onVolumeKey(down) { reader.turnPage(down ? 1 : -1) }
    }
    function turnPage(step) {
        barsShown = false
        if (pager.turn(step, !Theme.eink)) return
        if (step > 0 && hasNext) load(index + 1)
        else if (step < 0 && runsBack) flick.scrollTo(flick.originY - 96, !Theme.eink)
        else if (step < 0 && hasPrev) load(index - 1)
        else barsShown = true
    }
    readonly property var look: Theme.readingLook(opt("novelTheme"))
    readonly property int fontSize: opt("novelSize") || 19
    readonly property real lineHeight: opt("novelLineHeight") || 1.5
    readonly property int margin: opt("novelMargin") === undefined ? 32 : opt("novelMargin")
    readonly property int columnWidth: Math.min(width - 2 * margin, opt("novelWidth") || 720)
    readonly property string fontFamily: App.bundledFont(opt("novelFont") || Theme.fontSerif)
    readonly property int fontWeight: opt("novelWeight") || Font.Normal
    readonly property real paragraphSpacing: opt("novelParagraphSpacing") === undefined ? 0.9 : opt("novelParagraphSpacing")
    readonly property bool indent: opt("novelIndent") === true
    readonly property bool justified: opt("novelJustify") === true

    // Reading aloud (ReadAloud, which goes on when the reader closes):
    // whether it is this chapter, and the paragraph being spoken (-1 for
    // the title).
    readonly property bool readingHere: ReadAloud.active && ReadAloud.series.id === series.id && ReadAloud.chapterIndex === index
    readonly property bool speaking: readingHere && ReadAloud.playing
    readonly property int spokenBlock: readingHere ? ReadAloud.block : -2
    // Scrolling by itself, at novelAutoScrollSpeed pixels a second.
    property bool autoScrolling: false

    // Drawn under the phone's status bar in the reading theme's colour; the
    // bars and text are padded by the inset instead.
    readonly property bool edgeToEdge: true
    // Hidden bars wait above the top edge: never let them show outside.
    clip: true
    readonly property bool systemBarsDark: Theme.isDark(look.bg)
    readonly property real insetTop: SafeArea.margins.top
    readonly property real insetBottom: SafeArea.margins.bottom

    color: look.bg
    focus: true
    Behavior on color { ColorAnimation { duration: Motion.slow } }

    // The chapter's text fades in (the list's header plays it).
    signal reveal()

    function openNote(link) {
        if (!link.startsWith("note:")) return
        try {
            noteText.text = decodeURIComponent(link.slice(5))
            noteScroll.contentY = 0
            notePopup.open()
        } catch (_) { Router.toast(qsTr("Note unavailable")) }
    }
    Popup {
        id: notePopup
        enter: Motion.popIn
        exit: Motion.popOut
        anchors.centerIn: parent
        modal: true
        width: Math.min(460, reader.width - 32)
        height: Math.min(reader.height * 0.7, noteText.implicitHeight + 86)
        padding: 16
        background: SurfacePanel { radius: Theme.radiusLg; border.width: 1; border.color: Theme.border }
        contentItem: Column {
            spacing: 8
            Flickable {
                id: noteScroll
                clip: true
                width: parent.width
                height: Math.max(1, parent.height - closeNote.height - 8)
                contentHeight: noteText.implicitHeight
                Text {
                    id: noteText
                    width: parent.width
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    font.pixelSize: reader.fontSize
                    color: Theme.text
                }
            }
            ScButton { id: closeNote; text: qsTr("Back to reading"); onClicked: notePopup.close() }
        }
    }
    function reloadChapter() {
        if (speaking) stopSpeaking()
        if (blocks.length) resumePosition = { block: firstVisibleBlock() }
        placing = true
        task = Novels.retryChapter(unit.url)
        if (task.done) Qt.callLater(arrived)
    }
    function load(i, followingVoice, carried) {
        savePosition(true)
        // A chapter picked by hand stops the voice; one the voice moved on
        // to is only shown.
        if (!followingVoice && ReadAloud.active && ReadAloud.series.id === series.id && ReadAloud.chapterIndex !== i) stopSpeaking()
        // The next chapter fetched ahead, finished or still on its way.
        const ahead = nextTask && nextFor === i && (nextTask.loading || nextTask.ok)
        const behind = previousTask && i === index - 1 && (previousTask.loading || previousTask.ok)
        const next = ahead ? nextTask : behind ? previousTask : Novels.chapter(chapters[i].url, series.id)
        // Retain the adjacent chapter so reversing a scroll works offline.
        previousTask = i === index + 1 && task && task.ok ? task : null
        nextTask = i === index - 1 && task && task.ok ? task : null
        nextFor = nextTask ? index : -1
        index = i
        finished = false
        placing = true
        const p = Library.progressMap(series.id)[chapters[i].key]
        resumePosition = startAt ? startAt : !carried && p && !p.completed && p.position ? p.position : null
        startAt = null
        task = next
        flick.forceLayout()
        flick.contentY = flick.originY
        if (!carried) {
            barsShown = true
            reveal()
        }
        if (task.done) Qt.callLater(arrived)
        Presence.show("novel", series.title || "", chapters[i].title || "", { cover: series.cover || "", anilist: Number((series.extra || {}).anilist) || 0 })
    }

    // The screen stays on while reading (a setting, on by default).
    readonly property bool keepScreenOn: App.settings.readerKeepAwake !== false && Qt.application.state === Qt.ApplicationActive
    onKeepScreenOnChanged: App.keepAwake("reader", keepScreenOn)

    // On its side while reading, however it is held. A foldable's screen
    // follows it only while folded.
    readonly property bool turns: { App.dependOn(width); return App.mobile && !App.tv && App.canTurn() }
    readonly property bool sideways: turns && opt("novelLandscape") === true
    readonly property bool turned: sideways && visible
    onTurnedChanged: App.setOrientation(turned ? "landscape" : "")

    Component.onCompleted: {
        if (turned) App.setOrientation("landscape")
        load(index)
        App.keepAwake("reader", keepScreenOn)
        Activity.setMedia("novel", reader.series.id || "")
    }
    Component.onDestruction: {
        hideReaderMenu()
        App.tidySoon()
        if (turned) App.setOrientation("")
        App.setSystemBars(true)
        App.setVolumeKeys(false)
        App.keepAwake("reader", false)
        // Reading aloud goes on without the reader (the mini player has it).
        Activity.setMedia("")
        Presence.clear()
        savePosition(true)
    }

    Connections {
        target: reader.task
        function onFinished() { Qt.callLater(reader.arrived) }
    }

    // A chapter's text is in: go back to where reading stopped, and count a
    // chapter that fits on one screen as read.
    function arrived() {
        if (blocks.length === 0) return
        // The list places its paragraphs later; their positions are needed now.
        flick.forceLayout()
        if (resumePosition && resumePosition.block !== undefined)
            goToBlock(resumePosition.block)
        resumePosition = null
        placing = false
        if (flick.contentHeight - flick.height <= 4) {
            finished = true
            savePosition(true)
        }
        if (runsOn) prefetchNext()
    }

    // Reads the chapter aloud from block `from` (-1: from its title).
    function startSpeaking(from) {
        const title = (task && task.ok && task.result.title) ? task.result.title : (unit.title || "")
        ReadAloud.start(series, chapters, index, blocks, from, title)
        autoScrolling = false
    }
    function stopSpeaking() { ReadAloud.stop() }
    // The spoken sentence in a paragraph's markup, in the highlight colour.
    // start and length count the paragraph's plain text: tags are skipped
    // and an entity (&amp;) is one character.
    readonly property color sentenceColor: Theme.accentIsMono ? (Theme.isDark(look.bg) ? "#fbbf24" : "#b45309") : Theme.accent
    function markSentence(html, start, length) {
        if (length <= 0) return html
        const open = '<font color="' + String(sentenceColor).slice(0, 7) + '">'
        let out = "", seen = 0, opened = false, closed = false
        for (let i = 0; i < html.length; ++i) {
            const c = html[i]
            if (c === "<") {
                const end = html.indexOf(">", i)
                if (end < 0) { out += html.slice(i); break }
                out += html.slice(i, end + 1)
                i = end
                continue
            }
            if (!opened && seen === start) { out += open; opened = true }
            if (opened && !closed && seen === start + length) { out += "</font>"; closed = true }
            if (c === "&") {
                const end = html.indexOf(";", i)
                if (end > i && end - i < 10) { out += html.slice(i, end + 1); i = end; ++seen; continue }
            }
            out += c
            ++seen
        }
        if (opened && !closed) out += "</font>"
        return out
    }

    // A voice setting changed while reading: the next sentence uses it.
    function openSpokenWords() { spokenWords.get().open() }
    LazyPanel { id: spokenWords; SpokenWords { onChanged: reader.restartVoice() } }
    function restartVoice() {
        if (!speaking) return
        ReadAloud.pause()
        ReadAloud.play()
    }

    Connections {
        target: ReadAloud
        // Keep the spoken sentence on screen, without jumping for every line.
        function onPositionChanged() {
            if (!reader.readingHere || ReadAloud.block < 0 || App.settings.ttsFollow === false) return
            const item = flick.itemAtIndex(ReadAloud.block)
            if (!item || item.y < flick.contentY + 80 || item.y + item.height > flick.contentY + flick.height - 80)
                flick.showBlock(ReadAloud.block, flick.height * 0.25, !!item)
        }
        // The voice went on to another chapter of this book: show it.
        function onChapterChanged() {
            if (ReadAloud.active && ReadAloud.series.id === reader.series.id && ReadAloud.chapterIndex >= 0
                    && ReadAloud.chapterIndex !== reader.index)
                reader.load(ReadAloud.chapterIndex, true)
        }
        function onFailed(message) { Router.toast(message, "error") }
        function onSlept() { Router.toast(qsTr("Sleep timer: reading aloud stopped"), "info") }
    }

    FrameAnimation {
        running: reader.autoScrolling && !reader.selection && !flick.moving && !flick.dragging
        onTriggered: {
            if (flick.atYEnd) {
                reader.autoScrolling = false
                return
            }
            flick.contentY += (Number(reader.opt("novelAutoScrollSpeed")) || 40) * frameTime
        }
    }

    // Paragraph `i` just under the bar at the top.
    function goToBlock(i) { flick.showBlock(Math.max(0, Math.min(i, blocks.length - 1)), 80, false) }

    // The paragraph just under the bar at the top (the title counts as 0).
    function firstVisibleBlock() {
        // indexAt misses the gaps between paragraphs; look a little lower.
        for (let dy = 80; dy < 240; dy += 20) {
            const i = flick.indexAt(flick.width / 2, flick.contentY + dy)
            if (i >= 0) return i
        }
        return 0
    }

    property real lastSaved: 0
    property string aheadChecked: ""
    ReadingPace { id: pace }
    // Words of the chapter, or what takes as long in a script without
    // spaces: told from its first paragraphs, the rest by their length.
    property var counted: ({ unit: "", words: 0 })
    function words() {
        if (counted.unit === unit.key) return counted.words
        let chars = 0, seen = 0, wide = 0
        for (const b of blocks) {
            const text = String(b.text || "")
            chars += text.length
            if (seen > 6000) continue
            seen += text.length
            wide += (text.match(/[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/g) || []).length
        }
        const share = seen ? wide / seen : 0
        counted = { unit: unit.key, words: Math.round(chars * ((1 - share) / 6 + share / 1.7)) }
        return counted.words
    }
    function countChapterWords(blockList) {
        if (!Array.isArray(blockList) || blockList.length === 0) return 0
        let chars = 0, seen = 0, wide = 0
        for (let i = 0; i < blockList.length; ++i) {
            const b = blockList[i]
            const text = String((b && b.text) || "")
            chars += text.length
            if (seen > 6000) continue
            seen += text.length
            wide += (text.match(/[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/g) || []).length
        }
        const share = seen ? wide / seen : 0
        return Math.round(chars * ((1 - share) / 6 + share / 1.7))
    }
    readonly property int chapterWords: countChapterWords(blocks)
    function estimateReadMinutes(totalWords, progress, wpm) {
        const w = Math.max(0, Number(totalWords) || 0)
        const p = Math.min(1, Math.max(0, Number(progress) || 0))
        const rate = Math.max(60, Number(wpm) || 230)
        if (w <= 0 || p >= 1) return 0
        return (w * (1 - p)) / rate
    }
    readonly property real remainingReadMinutes: chapterWords > 0 ? estimateReadMinutes(chapterWords, seekArea.displayed, 230) : 0
    function formatSleepCountdown(endsAtMs, nowMs) {
        const diffSec = Math.max(0, Math.ceil(((Number(endsAtMs) || 0) - (Number(nowMs) || 0)) / 1000))
        if (diffSec <= 0) return "0:00"
        const h = Math.floor(diffSec / 3600)
        const m = Math.floor((diffSec % 3600) / 60)
        const s = diffSec % 60
        const pad = n => (n < 10 ? "0" : "") + n
        return h > 0 ? (h + ":" + pad(m) + ":" + pad(s)) : (m + ":" + pad(s))
    }
    function resetChapterLook() {
        setOpt("novelTheme", "app")
        setOpt("novelFont", Theme.fontSerif)
        setOpt("novelWeight", Font.Normal)
        setOpt("novelSize", 19)
        setOpt("novelLineHeight", 1.5)
        setOpt("novelParagraphSpacing", 0.9)
        setOpt("novelWidth", 720)
        setOpt("novelMargin", 32)
        setOpt("novelJustify", false)
        setOpt("novelIndent", false)
        setOpt("novelDim", 0)
    }
    // The chapter is not back at its place yet: its start is not where
    // reading stopped.
    property bool placing: false
    // Where a scroll came to rest (saved on the way at most every 1.5 s).
    Timer { id: saveRest; interval: 1600; onTriggered: reader.savePosition(false) }
    // Left for another app: the system may close this one without a word.
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state !== Qt.ApplicationActive) reader.savePosition(true) }
    }
    function savePosition(force) {
        if (!series.id || !unit.key || blocks.length === 0 || placing) return
        if (!force && Date.now() - lastSaved < 1500) { saveRest.restart(); return }
        saveRest.stop()
        lastSaved = Date.now()
        const percent = finished ? 1 : flick.progress
        if (percent >= 0.7 && aheadChecked !== unit.key) {
            aheadChecked = unit.key
            ReadingTools.ahead(series, chapters, index)
        }
        pace.moved(unit.key, percent)
        const at = { type: "text", block: firstVisibleBlock(), percent: percent, words: words() }
        if (pace.whole > 0) at.pace = pace.whole
        const done = finished || percent > 0.97
        if (force || done) Library.recordProgress(series, unit, at, percent, done)
        else Library.keepPlace(series, unit, at, percent)
    }

    function exit() {
        savePosition(true)
        Router.leave(reader)
    }

    // Keys: this series' key profile (Settings → Keyboard), and, side by
    // side, only in the reader last clicked.
    property string keyProfile: series.id ? (Library.seriesSettings(series.id).keys || "") : ""
    function setKeyProfile(name) {
        Library.setSeriesSetting(series.id, "keys", name)
        keyProfile = name
    }
    readonly property bool keysHere: {
        const shell = Router.shell
        if (!shell || !shell.splitItem) return true
        return shell.keyReader === reader || (shell.keyReader !== shell.splitItem && reader !== shell.splitItem)
    }
    onActiveFocusChanged: if (activeFocus && Router.shell) Router.shell.keyReader = reader
    // Over everything in the reader, it notes the press and passes it on
    // (a handler on the reader itself never hears presses its pages take).
    MouseArea {
        anchors.fill: parent
        z: 100000
        enabled: !!Router.shell && !!Router.shell.splitItem
        acceptedButtons: Qt.AllButtons
        onPressed: (mouse) => {
            mouse.accepted = false
            Router.shell.keyReader = reader
            for (let item = reader.Window.activeFocusItem; item; item = item.parent)
                if (item === reader) return
            reader.forceActiveFocus()
        }
    }

    function keyHint(action) {
        const keys = Keymap.labels(action, keyProfile)
        return keys.length ? " (" + keys[0] + ")" : ""
    }

    function toggleFullScreen() { fullScreen.toggle() }
    ReaderWindow { id: fullScreen }

    // The keys come from Settings → Keyboard (see Keymap), as in the comic
    // reader; scrolling keys only while the reader has focus.
    Keys.onPressed: (event) => {
        if (Router.shell && Router.shell.readerKey(event, reader, () => reader.barsShown = true)) event.accepted = true
        else if (event.key === Qt.Key_Escape) exit()
        else if (Keymap.matches("reader.down", event, keyProfile)) flick.scrollTo(flick.target + 90)
        else if (Keymap.matches("reader.up", event, keyProfile)) flick.scrollTo(flick.target - 90)
        else if (Keymap.matches("reader.pageDown", event, keyProfile)) tapPages ? turnPage(1) : pager.turn(1)
        else if (Keymap.matches("reader.pageUp", event, keyProfile)) tapPages ? turnPage(-1) : pager.turn(-1)
        else if (event.key === Qt.Key_Right) { if (hasNext) load(index + 1) }
        else if (event.key === Qt.Key_Left) { if (hasPrev) load(index - 1) }
        else return
        event.accepted = true
    }
    Shortcut { sequences: Keymap.sequences("reader.next", reader.keyProfile); enabled: reader.keysHere; onActivated: if (reader.hasNext) reader.load(reader.index + 1) }
    Shortcut { sequences: Keymap.sequences("reader.prev", reader.keyProfile); enabled: reader.keysHere; onActivated: if (reader.hasPrev) reader.load(reader.index - 1) }
    Shortcut { sequences: Keymap.sequences("reader.first", reader.keyProfile); enabled: reader.keysHere; onActivated: flick.contentY = flick.originY }
    Shortcut { sequences: Keymap.sequences("reader.last", reader.keyProfile); enabled: reader.keysHere; onActivated: flick.positionViewAtEnd() }
    Shortcut { sequences: Keymap.sequences("reader.fullscreen", reader.keyProfile); enabled: reader.keysHere; onActivated: reader.toggleFullScreen() }
    Shortcut { sequences: [StandardKey.Find]; enabled: reader.keysHere; onActivated: { reader.barsShown = true; bookFind.open() } }
    Shortcut { sequences: Keymap.sequences("reader.wider", reader.keyProfile); enabled: reader.keysHere; onActivated: reader.setOpt("novelSize", Math.min(34, reader.fontSize + 1)) }
    Shortcut { sequences: Keymap.sequences("reader.narrower", reader.keyProfile); enabled: reader.keysHere; onActivated: reader.setOpt("novelSize", Math.max(13, reader.fontSize - 1)) }

    // The chapter as a list of its paragraphs, so only those near the
    // screen exist: a chapter of thousands of paragraphs opens and scrolls
    // as fast as a short one. Positions are by paragraph (block).
    ListView {
        id: flick
        anchors.fill: parent
        model: reader.blocks
        // No current row: the list moves twice for one above the screen that
        // changes height (a picture at the beginning loading).
        currentIndex: -1
        onMovementStarted: reader.clearSelection()
        clip: true
        spacing: reader.fontSize * reader.paragraphSpacing
        cacheBuffer: Math.max(1200, height * 2)
        boundsBehavior: Flickable.StopAtBounds
        topMargin: reader.runsBack ? 96 : 0
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        reuseItems: true
        ScrollBar.vertical: ScScrollBar {}
        // Where an eased scroll is heading (contentY when none is running).
        readonly property real target: wheel.ease.running ? wheel.target : contentY
        // How far through the chapter, from 0 to 1 (contentY starts at
        // originY, which moves as paragraph heights become known).
        readonly property real chapterRange: Math.max(0, footerItem && footerItem.runOn
            ? footerItem.y - originY - height + reader.fontSize * 3 : contentHeight - height)
        readonly property real progress: chapterRange > 0 ? Math.min(1, Math.max(0, (contentY - originY) / chapterRange)) : 1
        function scrollTo(y, animated) { wheel.scrollTo(y, animated) }
        // Paragraph `i` at `offset` pixels below the top of the screen.
        function showBlock(i, offset, animated) {
            const item = itemAtIndex(i)
            if (!item) {
                positionViewAtIndex(i, ListView.Beginning)
                contentY = Math.max(originY, contentY - offset)
                return
            }
            scrollTo(item.y - offset, animated)
        }
        WheelScroll { id: wheel; wheelStep: 110 }

        // The paragraph at a point of the screen, here or in the next
        // chapter's beginning under this one.
        function passageAt(at) {
            const y = contentY + at.y
            const row = itemAt(width / 2, y)
            const found = row ? row.passage : footerItem && footerItem.passageAt(y - footerItem.y)
            return found && found.contains(mapToItem(found, at)) ? found : null
        }
        function pictureAt(at) {
            const row = itemAt(width / 2, contentY + at.y), found = row && row.drawing ? row.drawing.picture : null
            return found && found.contains(mapToItem(found, at)) ? found : null
        }
        // A finger or a pointer: whichever was used last.
        PointHandler {
            acceptedDevices: PointerDevice.TouchScreen
            onActiveChanged: if (active) reader.byTouch = true
        }
        HoverHandler {
            enabled: !App.mobile
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            property point last
            onPointChanged: {
                if (point.scenePosition === last) return
                last = point.scenePosition
                reader.byTouch = false
            }
        }

        // Phone: a tap toggles the bar, on a link opens its note, and lets go
        // of selected words; holding a word selects it. On the list, which
        // takes touches before anything behind it. E-ink: the sides turn a
        // page at once (no scrolling to redraw), the middle toggles the bar.
        TapHandler {
            enabled: App.mobile || Theme.eink || reader.byTouch
            acceptedDevices: App.mobile || Theme.eink ? PointerDevice.AllDevices : PointerDevice.TouchScreen
            // On the screen: a handler's own position is in the list's
            // content, which scrolls.
            function under(point) { return flick.mapFromItem(null, point.scenePosition.x, point.scenePosition.y) }
            onLongPressed: {
                const at = under(point)
                const words = reader.byTouch ? flick.passageAt(at) : null
                if (words) words.selectAt(flick.mapToItem(words, at))
            }
            onSingleTapped: (point) => {
                if (reader.selection) return reader.clearSelection()
                const at = under(point)
                const words = reader.byTouch ? flick.passageAt(at) : null
                const on = words ? flick.mapToItem(words, at) : null
                const link = words ? words.linkAt(on.x, on.y) : ""
                if (link) return reader.openNote(link)
                const side = !Theme.eink && !reader.tapPages ? 0 : at.x < flick.width / 3 ? -1 : at.x > flick.width * 2 / 3 ? 1 : 0
                const picture = side ? null : flick.pictureAt(at)
                if (picture) return pictureView.get().show(picture.source)
                if (side) reader.turnPage(side)
                else reader.barsShown = !reader.barsShown
            }
        }
        DragHandler {
            enabled: reader.tapPages && !reader.selection
            acceptedDevices: PointerDevice.TouchScreen
            target: null
            yAxis.enabled: false
            // (Its distance reads 0 once the finger is up.)
            property real went: 0
            onActiveTranslationChanged: if (active) went = activeTranslation.x
            onActiveChanged: {
                if (active) went = 0
                else if (Math.abs(went) > 48) reader.turnPage(went < 0 ? 1 : -1)
            }
        }

        onContentYChanged: {
            if (reader.runningOn) return
            if (contentY < originY && reader.runsBack) Qt.callLater(reader.runBack)
            const delta = contentY - reader.lastY
            if (pager.turning) reader.lastY = contentY
            else if (Math.abs(delta) > 6) {
                reader.barsShown = seekArea.pressed || delta < 0 || contentY - originY < 60
                reader.lastY = contentY
            }
            reader.savePosition(false)
            if (progress > 0.6 && reader.nextFor !== reader.index + 1) Qt.callLater(reader.prefetchNext)
            const ended = atYEnd || (footerItem && footerItem.runOn && footerItem.y - contentY < height)
            if (ended && reader.blocks.length > 0 && !reader.finished) {
                reader.finished = true
                reader.savePosition(true)
            }
            if (footerItem && footerItem.runOn && !reader.runningOn) Qt.callLater(reader.runOn)
        }
        onDraggingChanged: if (!dragging) {
            if (contentY < originY) Qt.callLater(reader.runBack)
            else if (footerItem && footerItem.runOn) Qt.callLater(reader.runOn)
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: flick.originY - 56
            visible: reader.runsBack && flick.contentY < flick.originY
            width: reader.columnWidth
            text: reader.previousTask && reader.previousTask.loading ? qsTr("Loading…")
                : Router.unitText((reader.chapters[reader.index - 1] || {}).title)
            elide: Text.ElideRight
            color: reader.look.muted
            font.family: Theme.fontSans
            horizontalAlignment: Text.AlignHCenter
        }

        header: Column {
            id: body
            x: (flick.width - width) / 2
            width: reader.columnWidth
            topPadding: reader.headTop
            bottomPadding: flick.spacing
            spacing: reader.fontSize * reader.paragraphSpacing

            opacity: 1
            transform: Translate { id: bodyShift; y: 0 }
            Connections {
                target: reader
                function onReveal() { contentReveal.restart() }
            }
            Opening { from: reader.blocks }
            ParallelAnimation {
                id: contentReveal
                NumberAnimation { target: body; property: "opacity"; from: 0; to: 1; duration: Motion.slow; easing.type: Easing.OutCubic }
                NumberAnimation { target: bodyShift; property: "y"; from: 18; to: 0; duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
            }

            Text {
                width: parent.width
                text: reader.series.title || ""
                color: reader.look.muted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.DemiBold
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 1.3
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: (reader.task && reader.task.ok && reader.task.result.title) ? reader.task.result.title : Router.unitText(reader.unit.title)
                color: reader.look.text
                font.family: Theme.fontDisplay
                font.pixelSize: Math.round(reader.fontSize * 1.55)
                font.weight: Font.Bold
                wrapMode: Text.Wrap
                bottomPadding: reader.fontSize * 0.6
            }
        }

        delegate: Item {
            required property var modelData
            required property int index
            readonly property alias passage: text
            readonly property alias drawing: textPicture.item
            // ListView puts every delegate at x 0; the column is centred inside.
            width: flick.width
            height: block.height
            Item {
                id: block
                x: (parent.width - width) / 2
                width: reader.columnWidth
                height: modelData.above ? 0 : modelData.kind === "image" ? textPicture.height : modelData.kind === "break" ? reader.fontSize * 1.6 : text.implicitHeight
                Loader {
                    id: textPicture
                    active: modelData.kind === "image" && !modelData.above
                    width: parent.width
                    sourceComponent: Illustration { dataBlock: modelData }
                }
                // The paragraph being read aloud, and its sentence.
                Rectangle {
                    visible: reader.spokenBlock === index
                    anchors.fill: parent
                    anchors.margins: -Math.round(reader.fontSize * 0.35)
                    radius: Theme.radiusSm
                    color: Theme.alpha(String(reader.look.text).slice(0, 7), 0.08)
                }

                Passage {
                    id: text
                    blockIndex: index
                    chapterKey: reader.unit.key || ""
                    paragraph: modelData
                    markup: reader.translated.length > index && reader.translated[index] ? reader.plainHtml(reader.translated[index])
                        : reader.spokenBlock === index && App.settings.ttsHighlight !== false
                        ? reader.markSentence(modelData.html, ReadAloud.sentenceStart, ReadAloud.sentenceLength) : modelData.html || ""
                }
                Text {
                    visible: modelData.kind === "break"
                    anchors.centerIn: parent
                    text: "⁂"
                    color: reader.look.muted
                    font.pixelSize: reader.fontSize
                }
            }
        }

        footer: Item {
            id: tail
            width: flick.width
            readonly property bool runOn: reader.nextReady && reader.blocks.length > 0
            function passageAt(y) {
                const row = runOn ? preview.childAt(preview.width / 2, y - preview.y) : null
                return row && row.passage ? row.passage : null
            }
            // Where the next chapter's first line is, in the footer.
            readonly property real startsAt: preview.y + preview.topPadding
            // Room below it to scroll its title up to the top.
            height: runOn ? preview.y + preview.height + flick.height : buttons.height + 40 + 120 + reader.insetBottom

            // The next chapter, laid out as the chapter above it is, so
            // nothing moves when it becomes the chapter shown.
            Rectangle {
                visible: tail.runOn
                anchors.horizontalCenter: parent.horizontalCenter
                y: preview.topPadding / 2
                width: Math.min(120, reader.columnWidth / 3)
                height: 1
                color: reader.look.muted
                opacity: 0.4
            }
            Column {
                id: preview
                visible: tail.runOn
                x: (flick.width - width) / 2
                width: reader.columnWidth
                topPadding: reader.fontSize * 4
                spacing: reader.fontSize * reader.paragraphSpacing
                Opening { from: tail.runOn ? reader.nextTask.result.blocks : [] }
                Text {
                    width: parent.width
                    text: reader.series.title || ""
                    color: reader.look.muted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 1.3
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    text: !tail.runOn ? "" : (reader.nextTask.result.title || Router.unitText((reader.chapters[reader.index + 1] || {}).title))
                    color: reader.look.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Math.round(reader.fontSize * 1.55)
                    font.weight: Font.Bold
                    wrapMode: Text.Wrap
                    bottomPadding: reader.fontSize * 0.6
                }
                Repeater {
                    model: tail.runOn ? reader.nextTask.result.blocks.slice(0, 30) : []
                    Item {
                        required property int index
                        required property var modelData
                        readonly property alias passage: line
                        width: preview.width
                        height: modelData.above ? 0 : modelData.kind === "image" ? linePicture.height : modelData.kind === "break" ? reader.fontSize * 1.6 : line.implicitHeight
                        Loader {
                            id: linePicture
                            active: modelData.kind === "image" && !modelData.above
                            width: parent.width
                            sourceComponent: Illustration { dataBlock: modelData }
                        }
                        Passage {
                            id: line
                            blockIndex: index
                            chapterKey: reader.chapters[reader.index + 1]?.key || ""
                            paragraph: modelData
                            markup: modelData.html || ""
                        }
                    }
                }
            }

            Row {
                id: buttons
                visible: reader.blocks.length > 0 && !tail.runOn
                y: 40
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 12
                ScButton {
                    text: qsTr("Previous")
                    iconName: "chevron-left"
                    enabled: reader.hasPrev
                    onClicked: reader.load(reader.index - 1)
                }
                ScButton {
                    variant: "primary"
                    text: reader.hasNext ? qsTr("Next chapter") : qsTr("Finished")
                    iconName: reader.hasNext ? "chevron-right" : "check"
                    onClicked: reader.hasNext ? reader.load(reader.index + 1) : reader.exit()
                }
                IconButton {
                    visible: reader.over
                    iconName: "star"
                    iconColor: reader.look.text
                    tip: qsTranslate("ScoreSheet", "Your score")
                    onClicked: reader.askScore()
                }
            }
        }
    }

    LinePages {
        id: pager
        anchors.fill: flick
        list: flick
        wheel: wheel
        above: reader.insetTop + 14
        below: reader.insetBottom + 10
        covers: (Theme.eink || reader.tapPages) && !reader.barsShown
        paper: reader.look.bg
        laidFor: [reader.columnWidth, reader.fontSize, reader.lineHeight, reader.paragraphSpacing,
                  reader.fontFamily, reader.fontWeight, reader.indent, reader.justified].join(" ")
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 260
        spacing: 14
        visible: reader.task !== null && (reader.task.loading || !reader.task.ok)
        Spinner {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: reader.task !== null && reader.task.loading
            color: reader.look.muted
            size: 28
        }
        Text {
            width: Math.min(420, reader.width - 48)
            visible: reader.task !== null && !reader.task.loading && !reader.task.ok
            text: reader.task ? reader.task.error : ""
            color: reader.look.text
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        ScButton {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: reader.task !== null && !reader.task.loading && !reader.task.ok
            text: qsTr("Try again")
            iconName: "refresh-cw"
            onClicked: reader.reloadChapter() // Bypass the saved copy.
        }
        ScButton {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: reader.task !== null && !reader.task.loading && !reader.task.ok && !!reader.series.title && reader.series.source !== "local"
            text: qsTranslate("ComicReader", "Other sources")
            iconName: "compass"
            onClicked: Router.readFrom(ReadingTools.elsewhere(reader.series, "novel"))
        }
        ScButton {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: reader.task && !reader.task.loading && !reader.task.ok && !!reader.series.id
            text: qsTr("Other editions")
            onClicked: Router.shell.push("pages/ReadingIndex.qml", { origin: reader.series, target: reader.unit })
        }
    }

    // Desktop: the bar returns when the mouse moves near the top.
    PointerMotion {
        onMoved: (position) => { if (position.y < 90 + (topBar.twoRows ? 46 : 0) + reader.insetTop) reader.barsShown = true }
    }

    // Dimmer than the screen allows, for reading in the dark.
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: Math.min(0.8, Number(reader.opt("novelDim")) || 0)
        visible: opacity > 0
    }

    // While reading aloud: progress/sleep readout, paragraph scrubber,
    // chapter skip, back/on a sentence, play or pause, sleep timer and stop.
    Rectangle {
        id: speechBar
        z: 2
        visible: reader.readingHere
        property real nowMs: Date.now()
        Timer {
            interval: 1000
            repeat: true
            running: reader.readingHere && ReadAloud.sleepMode === "minutes"
            onTriggered: speechBar.nowMs = Date.now()
        }
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        // Over the buttons at the bottom, while they are up.
        anchors.bottomMargin: 24 + reader.insetBottom + (dock.shown ? dock.height + dock.gap - 12 : 0)
        Behavior on anchors.bottomMargin { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
        width: Math.min(reader.width - 32, Math.max(speechRow.implicitWidth + 24, 280))
        height: speechColumn.implicitHeight + 16
        radius: Math.min(24, Theme.pill(height))
        color: Theme.alpha(String(reader.look.chrome).slice(0, 7), 0.96)
        border.width: 1
        border.color: Theme.alpha(String(reader.look.text).slice(0, 7), 0.12)
        Column {
            id: speechColumn
            anchors.centerIn: parent
            width: parent.width - 20
            spacing: 4
            Row {
                width: parent.width
                spacing: 8
                Text {
                    id: speechProgressText
                    text: Math.round(ReadAloud.progress * 100) + "%"
                        + (ReadAloud.blocks.length > 0 ? " · ¶ " + (Math.max(0, ReadAloud.block) + 1) + "/" + ReadAloud.blocks.length : "")
                    color: reader.look.muted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                }
                Item { width: Math.max(0, parent.width - speechProgressText.implicitWidth - sleepReadout.implicitWidth - 16); height: 1 }
                Text {
                    id: sleepReadout
                    visible: ReadAloud.sleepMode !== "off"
                    text: ReadAloud.sleepMode === "chapter"
                        ? qsTr("Sleep: end of ch.")
                        : qsTr("Sleep: %1").arg(reader.formatSleepCountdown(ReadAloud.sleepEndsAt, speechBar.nowMs))
                    color: Theme.accent
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                }
            }
            ScSlider {
                id: blockScrubber
                visible: ReadAloud.blocks.length > 1
                width: parent.width
                from: 0
                to: Math.max(1, ReadAloud.blocks.length - 1)
                stepSize: 1
                Accessible.name: qsTr("Jump to paragraph")
                onMoved: ReadAloud.seekBlock(Math.round(value))
                Binding {
                    target: blockScrubber
                    property: "value"
                    when: !blockScrubber.pressed
                    value: Math.max(0, Math.min(ReadAloud.blocks.length - 1, ReadAloud.block))
                }
            }
            Row {
                id: speechRow
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 2
                IconButton {
                    iconName: "chevron-left"
                    iconColor: reader.look.text
                    enabled: reader.index > 0
                    tip: qsTr("Previous chapter")
                    onClicked: ReadAloud.skipChapter(-1)
                }
                IconButton {
                    iconName: "skip-back"
                    iconColor: reader.look.text
                    tip: qsTr("Previous sentence")
                    onClicked: ReadAloud.skip(-1)
                }
                IconButton {
                    iconName: ReadAloud.playing ? "pause" : "play"
                    iconColor: reader.look.text
                    tip: ReadAloud.playing ? qsTr("Pause") : qsTr("Go on reading aloud")
                    onClicked: ReadAloud.toggle()
                }
                IconButton {
                    iconName: "skip-forward"
                    iconColor: reader.look.text
                    tip: qsTr("Next sentence")
                    onClicked: ReadAloud.skip(1)
                }
                IconButton {
                    iconName: "chevron-right"
                    iconColor: reader.look.text
                    enabled: reader.index + 1 < reader.chapters.length
                    tip: qsTr("Next chapter")
                    onClicked: ReadAloud.skipChapter(1)
                }
                IconButton {
                    id: sleepButton
                    iconName: "moon"
                    iconColor: ReadAloud.sleepMode !== "off" ? Theme.accent : reader.look.text
                    tip: ReadAloud.sleepMode === "minutes" ? qsTr("Sleep timer: stops at %1").arg(Router.clock(new Date(ReadAloud.sleepEndsAt)))
                        : ReadAloud.sleepMode === "chapter" ? qsTr("Sleep timer: stops at the end of the chapter") : qsTr("Sleep timer")
                    onClicked: sleepMenu.openAt(sleepButton, 0, -sleepMenu.implicitHeight - 8, [
                        { text: qsTr("Off"), checked: ReadAloud.sleepMode === "off", run: () => ReadAloud.setSleep(0) },
                        { text: qsTr("In 15 minutes"), run: () => ReadAloud.setSleep(15) },
                        { text: qsTr("In 30 minutes"), run: () => ReadAloud.setSleep(30) },
                        { text: qsTr("In 45 minutes"), run: () => ReadAloud.setSleep(45) },
                        { text: qsTr("In an hour"), run: () => ReadAloud.setSleep(60) },
                        { text: qsTr("At the end of the chapter"), checked: ReadAloud.sleepMode === "chapter", run: () => ReadAloud.setSleep(-1) }
                    ])
                }
                IconButton {
                    iconName: "x"
                    iconColor: reader.look.text
                    tip: qsTr("Stop reading aloud")
                    onClicked: reader.stopSpeaking()
                }
            }
        }
    }
    ActionMenu { id: sleepMenu }

    // The status bar area keeps the reading theme's colour (the bar's while
    // it is shown). It is drawn over the top bar, which slides away under
    // it instead of across the phone's clock and icons.
    Rectangle {
        z: 3
        width: parent.width
        height: reader.insetTop
        visible: height > 0 && !reader.systemBarsHidden
        color: reader.barsShown && !Theme.glass ? Theme.alpha(reader.look.chrome, 0.94) : reader.look.bg
        Behavior on color { ColorAnimation { duration: Motion.slow } }
    }

    // Reading progress along the top edge.
    Rectangle {
        z: 2
        // (With the system's bars away it goes to the very edge, not across
        // the page under the camera.)
        y: Math.max(reader.systemBarsHidden ? 0 : reader.insetTop, topBar.y + topBar.height)
        height: reader.barsShown ? 5 : 3
        width: parent.width
        visible: reader.blocks.length > 0
        color: Theme.alpha(reader.look.muted, 0.25)
        Rectangle {
            height: parent.height
            width: parent.width * seekArea.displayed
            color: Theme.accent
        }
        MouseArea {
            id: seekArea
            anchors.fill: parent
            anchors.margins: -9
            enabled: reader.barsShown
            preventStealing: true
            property real preview: -1
            property int chapter: -1
            readonly property real displayed: preview >= 0 ? preview : flick.progress
            function fraction(x) { return Math.max(0, Math.min(1, (x - 9) / Math.max(1, parent.width))) }
            onPressed: mouse => {
                flick.cancelFlick()
                chapter = reader.index
                preview = fraction(mouse.x)
            }
            onPositionChanged: mouse => { if (pressed && preview >= 0) preview = fraction(mouse.x) }
            onCanceled: preview = -1
            onReleased: mouse => {
                const commit = preview >= 0 && chapter === reader.index
                preview = -1
                if (commit) flick.scrollTo(flick.originY + flick.chapterRange * fraction(mouse.x), false)
            }
        }
    }

    // Glass: what the bar's glass shows, a live copy of the page (a layer;
    // made only while the bar is up).
    Loader {
        id: glassPage
        anchors.fill: parent
        active: Theme.glass && (reader.barsShown || GlassScene.frostUsers > 0)
        visible: false
        sourceComponent: Item {
            layer.enabled: true
            layer.textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
            Rectangle { anchors.fill: parent; color: reader.look.bg }
            ShaderEffectSource { anchors.fill: parent; sourceItem: flick; live: true }
        }
    }
    readonly property Item glassBackdrop: glassPage.item

    // Phones and tablets: the main buttons on a card along the bottom, as in
    // the comic reader; the rest is in the top bar's menu.
    readonly property bool touchBars: Theme.touch && !App.tv
    ReaderDock {
        id: dock
        z: 2
        shown: reader.touchBars && reader.barsShown
        backdrop: glassPage.item
        tintColor: reader.look.chrome
        tint: 0.55
        card: String(reader.look.chrome).slice(0, 7)
        line: Theme.alpha(String(reader.look.text).slice(0, 7), 0.12)
        insetBottom: reader.insetBottom
        IconButton { diameter: dock.button; iconSize: 20; iconName: "chevron-left"; iconColor: reader.look.text; enabled: reader.hasPrev; tip: qsTr("Previous chapter"); onClicked: reader.load(reader.index - 1) }
        IconButton { diameter: dock.button; iconSize: 20; iconName: "list"; iconColor: reader.look.text; tip: qsTr("Chapters"); onClicked: chapterPopup.open() }
        IconButton { diameter: dock.button; iconSize: 20; iconName: readButton.iconName; iconColor: readButton.iconColor; enabled: readButton.enabled; tip: readButton.tip; onClicked: readButton.clicked() }
        IconButton { diameter: dock.button; iconSize: 20; iconName: rollButton.iconName; iconColor: rollButton.iconColor; enabled: rollButton.enabled; tip: rollButton.tip; onClicked: rollButton.clicked() }
        IconButton { diameter: dock.button; iconSize: 20; iconName: "type"; iconColor: reader.look.text; tip: qsTr("Text settings"); onClicked: typePopup.open() }
        IconButton { diameter: dock.button; iconSize: 20; iconName: "chevron-right"; iconColor: reader.look.text; enabled: reader.hasNext; tip: qsTr("Next chapter"); onClicked: reader.load(reader.index + 1) }
    }

    Rectangle {
        id: topBar
        z: 1
        width: parent.width
        // Glass: a capsule round Back and the title and one round the
        // buttons over the page (as the comic reader), not a bar.
        GlassSurface {
            visible: Theme.glass && !!glassPage.item
            anchors.fill: parent
            backdrop: glassPage.item
            merge: 0
            tintColor: reader.look.chrome
            tint: 0.3
            readonly property real hgt: 48
            readonly property real from: closeButton.x + closeButton.width / 2 - hgt / 2
            readonly property real words: Math.max(novelTitleLine.width, novelUnitLine.width)
            shapes: [
                { x: from, y: topBar.rowY - hgt / 2, w: topBar.twoRows || words <= 0 ? hgt : titleColumn.x + words + 18 - from, h: hgt, r: hgt / 2 },
                { x: titleColumn.x - 16, y: titleColumn.y + titleColumn.height / 2 - hgt / 2, w: topBar.twoRows && words > 0 ? words + 32 : 0, h: hgt, r: hgt / 2 },
                { x: novelActions.x - 7, y: topBar.rowY - hgt / 2, w: novelActions.width + 14, h: hgt, r: hgt / 2 }
            ]
        }
        // Phones: the buttons leave the title no room, so it gets a row of
        // its own under them (as in the comic reader).
        readonly property bool twoRows: reader.width - novelActions.width - 110 < (reader.touchBars ? 100 : 140)
        readonly property real rowY: reader.insetTop + 32
        height: 64 + (twoRows ? 46 : 0) + reader.insetTop
        y: reader.barsShown ? 0 : -height
        color: Theme.glass ? "transparent" : Theme.alpha(reader.look.chrome, 0.94)
        Behavior on y { NumberAnimation { duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
        Rectangle { visible: !Theme.glass; anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.alpha(reader.look.text, 0.08) }

        IconButton {
            id: closeButton
            diameter: reader.touchBars ? 40 : 34
            x: 16
            y: topBar.rowY - height / 2
            iconName: "arrow-left"
            iconColor: reader.look.text
            tip: qsTr("Close (Esc)")
            onClicked: reader.exit()
        }
        Column {
            id: titleColumn
            x: topBar.twoRows ? 24 : closeButton.x + closeButton.width + 12
            y: topBar.twoRows ? reader.insetTop + 60 : topBar.rowY - height / 2
            width: topBar.twoRows ? topBar.width - 48 : Math.max(0, reader.width - (Theme.glass ? 112 : 90) - novelActions.width)
            Text {
                id: novelTitleLine
                text: reader.series.title || ""
                color: reader.look.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                width: Math.min(implicitWidth, parent.width)
                elide: Text.ElideRight
            }
            Text {
                id: novelUnitLine
                text: Math.round(seekArea.displayed * 100) + "% · " + (reader.index + 1) + qsTr(" of ") + reader.chapters.length + " · " + Router.unitText(reader.unit.title)
                    + (reader.blocks.length > 0 ? " · " + (reader.remainingReadMinutes <= 0 ? qsTr("Done") : reader.remainingReadMinutes < 1 ? qsTr("<1 min left") : qsTr("~%1 min left").arg(Math.ceil(reader.remainingReadMinutes))) : "")
                    + (reader.task && reader.task.ok && reader.task.result.offline ? qsTr(" · Downloaded") : "")
                    + (App.settings.incognito === true ? qsTr(" · Incognito") : "")
                color: reader.look.muted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                width: Math.min(implicitWidth, parent.width)
                elide: Text.ElideRight
            }
        }
        Row {
            id: novelActions
            anchors.right: parent.right
            anchors.rightMargin: 16
            y: topBar.rowY - height / 2
            // Phones: smaller buttons, no gaps, so all fit beside the close button.
            readonly property int button: reader.touchBars ? 40 : reader.width < 420 ? 32 : 34
            spacing: reader.width < 420 ? 0 : 4
            IconButton { visible: !reader.touchBars; diameter: novelActions.button; iconName: "chevron-left"; iconColor: reader.look.text; enabled: reader.hasPrev; tip: qsTr("Previous chapter") + reader.keyHint("reader.prev"); onClicked: reader.load(reader.index - 1) }
            IconButton { visible: !reader.touchBars; diameter: novelActions.button; iconName: "chevron-right"; iconColor: reader.look.text; enabled: reader.hasNext; tip: qsTr("Next chapter") + reader.keyHint("reader.next"); onClicked: reader.load(reader.index + 1) }
            IconButton { visible: !reader.touchBars; diameter: novelActions.button; iconName: "list"; iconColor: reader.look.text; tip: qsTr("Chapters"); onClicked: chapterPopup.open() }
            IconButton { visible: !reader.touchBars; diameter: novelActions.button; iconName: "search"; iconColor: reader.look.text; tip: qsTranslate("BookFind", "Find in this book"); togglesPopup: bookFind; onClicked: if (!popupWasUp) bookFind.open() }
            // Computers: on in a window of its own (where it left off).
            IconButton {
                diameter: novelActions.button
                visible: Router.windows && !(Window.window && Window.window.isPageWindow === true)
                iconName: "external-link"
                iconColor: reader.look.text
                tip: qsTr("Open in a new window")
                onClicked: {
                    reader.savePosition(true)
                    Router.openWindow("pages/NovelReader.qml", { series: reader.series, chapters: reader.chapters, index: reader.index })
                    Router.leave(reader)
                }
            }
            // Wide windows: another comic or novel on the right half.
            IconButton {
                diameter: novelActions.button
                visible: !!Router.shell && Router.shell.canSplit && Router.shell.splitItem !== reader
                iconName: "panel-left"
                iconColor: reader.look.text
                tip: qsTr("Read another beside this")
                onClicked: splitPicker.start()
            }
            IconButton {
                diameter: novelActions.button
                id: talkButton
                readonly property bool offered: !String(reader.series.sourceUrl || "").startsWith("file:")
                visible: offered && !reader.touchBars
                iconName: "message-circle"
                iconColor: reader.look.text
                tip: qsTr("Comments")
                onClicked: comments.open()
            }
            ContinueOn {
                id: continueOn
                readonly property bool offered: Live.devices.length > 0 && seriesId !== "" && !App.settings.incognito
                visible: offered && !reader.touchBars
                diameter: novelActions.button
                seriesId: reader.series.id || ""
                iconColor: reader.look.text
                save: () => reader.savePosition(true)
            }
            IconButton {
                id: readButton
                visible: !reader.touchBars
                diameter: novelActions.button
                iconName: reader.speaking ? "pause" : "mic-vocal"
                iconColor: reader.readingHere ? Theme.accent : reader.look.text
                enabled: Speech.available && reader.blocks.length > 0
                tip: !Speech.available ? qsTr("No voices are installed on this device")
                    : reader.speaking ? qsTr("Pause reading aloud") : reader.readingHere ? qsTr("Go on reading aloud") : qsTr("Read aloud from here")
                onClicked: reader.readingHere ? ReadAloud.toggle()
                    : reader.startSpeaking(flick.contentY - flick.originY < 40 ? -1 : reader.firstVisibleBlock())
            }
            IconButton {
                id: translateButton
                diameter: novelActions.button
                visible: Translator.textReady && !reader.touchBars
                iconName: "languages"
                iconColor: reader.translating ? Theme.accent : reader.look.text
                enabled: reader.blocks.length > 0 && !(reader.translateTask && reader.translateTask.loading)
                tip: reader.translateTask && reader.translateTask.loading ? qsTr("Translating…")
                    : reader.translating ? qsTr("Show the original") : qsTr("Translate the chapter")
                onClicked: {
                    reader.translating = !reader.translating
                    // This series is read translated (or not) from now on.
                    if (reader.series.id) Library.setSeriesSetting(reader.series.id, "translate", reader.translating)
                }
            }
            IconButton {
                id: rollButton
                visible: !reader.touchBars
                diameter: novelActions.button
                iconName: "move-vertical"
                iconColor: reader.autoScrolling ? Theme.accent : reader.look.text
                enabled: reader.blocks.length > 0 && !reader.speaking
                tip: reader.autoScrolling ? qsTr("Stop scrolling") : qsTr("Scroll by itself")
                onClicked: reader.autoScrolling = !reader.autoScrolling
            }
            // A bookmark at the paragraph at the top of the screen (listed
            // under Notes on the series' page).
            IconButton {
                readonly property int block: { App.dependOn(Library.revision, flick.contentY); return reader.blocks.length ? reader.firstVisibleBlock() : -1 }
                readonly property bool marked: { App.dependOn(Library.revision); return block >= 0 && Library.hasPageMark(reader.series.id, reader.unit.key || "", block) }
                visible: !!reader.series.id && !!reader.unit.key
                diameter: novelActions.button
                iconName: marked ? "bookmark-check" : "bookmark-plus"
                iconColor: reader.look.text
                tip: marked ? qsTr("Remove this bookmark") : qsTr("Bookmark this place")
                onClicked: {
                    if (block < 0) return
                    if (marked) {
                        Library.removePageMark(reader.series.id, reader.unit.key, block)
                    } else {
                        Library.addPageMark(reader.series.id, { unitKey: reader.unit.key, unitTitle: reader.unit.title || "", unitNumber: reader.unit.number || "",
                                                                page: block, position: { block: block }, excerpt: String((reader.blocks[block] || {}).text || "").slice(0, 160) })
                        Router.toast(qsTr("Bookmarked. Find it under Notes on the series' page."), "success")
                    }
                }
            }
            IconButton { visible: !reader.touchBars; diameter: novelActions.button; iconName: "type"; iconColor: reader.look.text; tip: qsTr("Text settings"); onClicked: typePopup.open() }
            IconButton {
                visible: !reader.touchBars
                diameter: novelActions.button
                iconName: fullScreen.fullScreen ? "minimize" : "maximize"
                iconColor: reader.look.text
                tip: qsTr("Full screen") + reader.keyHint("reader.fullscreen")
                onClicked: reader.toggleFullScreen()
            }
            IconButton {
                id: moreActions
                visible: reader.touchBars
                diameter: novelActions.button
                iconName: "ellipsis"
                iconColor: reader.look.text
                tip: qsTr("More")
                togglesPopup: moreMenu
                onClicked: {
                    if (popupWasUp) return
                    const list = [{ text: qsTranslate("BookFind", "Find in this book"), icon: "search", run: () => bookFind.open() }]
                    if (Translator.textReady && translateButton.enabled)
                        list.push({ text: translateButton.tip, icon: "languages", run: () => translateButton.clicked() })
                    if (talkButton.offered) list.push({ text: qsTr("Comments"), icon: "message-circle", run: () => comments.open() })
                    if (continueOn.offered)
                        for (const device of Live.devices)
                            list.push({ text: qsTr("Continue on %1").arg(device.name), icon: (device.platform === "android" || device.platform === "ios") ? "smartphone" : "monitor",
                                        run: () => continueOn.send(device) })
                    list.push({ text: fullScreen.fullScreen ? qsTr("Leave full screen") : qsTr("Full screen"),
                                icon: fullScreen.fullScreen ? "minimize" : "maximize", run: () => reader.toggleFullScreen() })
                    moreMenu.openAt(moreActions, moreActions.width, moreActions.height, list)
                }
                ActionMenu { id: moreMenu }
            }
        }
    }

    CommentsPanel {
        id: comments
        media: "novel"
        title: reader.series.title || ""
        url: reader.series.sourceUrl || ""
        // The same chapter on any source is one discussion.
        unit: App.chapterNumber(String(reader.unit.number || ""), reader.unit.title || "")
        label: qsTr("Chapter ") + (unit || reader.unit.number || "")
    }

    Popup {
        id: chapterPopup
        enter: Motion.popIn
        exit: Motion.popOut
        x: parent.width - width - 16
        y: 70 + (topBar.twoRows ? 46 : 0) + reader.insetTop
        width: Math.min(360, parent.width - 32)
        height: Math.min(parent.height - 120, 600)
        padding: 6
        onOpened: chapterList.positionViewAtIndex(reader.index, ListView.Center)
        background: SurfacePanel { radius: Theme.radiusLg; origin: Qt.point(width, 0); border.width: 1; border.color: Theme.borderStrong }
        contentItem: ListView {
            id: chapterList
            header: Column {
                width: chapterList.width
                ScButton {
                    visible: !String(reader.unit.url).startsWith("file:")
                    text: qsTr("Reload from source")
                    variant: "ghost"
                    onClicked: { chapterPopup.close(); reader.reloadChapter() }
                }
                ScButton {
                    visible: !!reader.series.id
                    text: qsTr("Other editions")
                    variant: "ghost"
                    onClicked: {
                        chapterPopup.close()
                        Router.shell.push("pages/ReadingIndex.qml", { origin: reader.series, target: reader.unit })
                    }
                }
            }
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            clip: true
            model: reader.chapters
            ScrollBar.vertical: ScScrollBar {}
            delegate: ItemDelegate {
                required property var modelData
                required property int index
                width: chapterList.width
                height: 38
                onClicked: {
                    chapterPopup.close()
                    reader.load(index)
                }
                background: Rectangle { radius: Theme.radiusSm; color: index === reader.index ? Theme.surface3 : parent.hovered ? Theme.surface2 : "transparent" }
                contentItem: Text {
                    text: modelData.title
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: index === reader.index ? Font.DemiBold : Font.Normal
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
            }
        }
    }

    BookFind {
        id: bookFind
        seriesId: reader.series.id || ""
        chapters: reader.chapters
        at: reader.index
        x: parent.width - width - 16
        y: 70 + (topBar.twoRows ? 46 : 0) + reader.insetTop
        width: Math.min(360, parent.width - 32)
        most: Math.min(600, (App.keyboardVisible && App.keyboardRect.height > 0 ? App.keyboardRect.y / Screen.devicePixelRatio : parent.height - reader.insetBottom) - y - 12)
        onPicked: (place) => reader.showFound(place)
    }

    Popup {
        id: typePopup
        // Phones: a sheet from the bottom edge that scrolls; computers: a
        // panel under the top bar.
        readonly property bool sheet: Theme.compact
        readonly property real restY: sheet ? parent.height - height : 70 + (topBar.twoRows ? 46 : 0) + reader.insetTop
        x: sheet ? 0 : parent.width - width - 16
        // 0 at rest, 1 below the screen: what the slides move, so a sheet that
        // grows or shrinks on its way still ends on the bottom edge.
        property real slide: 0
        y: restY + slide * (sheet ? 60 : -12)
        width: sheet ? parent.width : Math.min(340, parent.width - 32)
        property EasedHeight grown: EasedHeight { of: typePopup.implicitHeight; shown: typePopup.visible }
        height: grown.height
        padding: 20
        bottomPadding: sheet ? 20 + reader.insetBottom : 20
        background: SurfacePanel {
            radius: Theme.radiusLg
            fill: Theme.surface
            border.width: 1
            border.color: Theme.borderStrong
            squareBottom: typePopup.sheet
        }
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast }
                NumberAnimation { target: typePopup; property: "slide"; from: 1; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic }
            }
        }
        contentItem: Flickable {
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            implicitHeight: Math.min(options.implicitHeight, typePopup.sheet ? reader.height * 0.62 : reader.height - 140 - (topBar.twoRows ? 46 : 0) - reader.insetTop)
            contentHeight: options.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            WheelScroll {}
            ScrollBar.vertical: ScScrollBar {}
            ReaderOptions {
                id: options
                width: parent.width
                reader: reader
            }
        }
    }

    ColorPicker {
        id: bgPicker
        title: qsTr("Page colour")
        onChanged: (c) => App.setSetting("novelCustomBg", String(c).slice(0, 7))
    }
    ColorPicker {
        id: textPicker
        title: qsTr("Text colour")
        onChanged: (c) => App.setSetting("novelCustomText", String(c).slice(0, 7))
    }

    // Everything in the text panel, as a column of labelled controls.
    component OptionLabel: Text {
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textXs
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 1
    }
    component OptionSwitch: Row {
        property alias checked: toggle.checked
        property alias text: label.text
        signal toggled(bool checked)
        spacing: 10
        Toggle { id: toggle; onToggled: parent.toggled(checked) }
        Text { id: label; anchors.verticalCenter: parent.verticalCenter; color: Theme.text; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
    }

    component ReaderOptions: Column {
        id: opts
        property Item reader
        // The book's own voice (ReadAloud), or undefined.
        property var ownVoice: { const v = reader && reader.series.id ? Library.seriesSettings(reader.series.id).readVoice : undefined; return v === null ? undefined : v }
        function keepVoice(v) { ownVoice = v; Library.setSeriesSetting(reader.series.id, "readVoice", v === undefined ? null : v) }
        spacing: 12

        OptionLabel { text: qsTranslate("PresetPicker", "Preset") }
        PresetPicker {
            width: parent.width
            preset: opts.reader.preset
            onPicked: (id) => opts.reader.preset.pick(id)
            onNamed: (name) => opts.reader.newPreset(name)
            onUpdateRequested: (id) => updateFrom(id, opts.reader.presetSnapshot())
        }
        OptionLabel { text: qsTr("Theme") }
        Flow {
            width: parent.width
            spacing: 10
            Repeater {
                model: ["app", "paper", "sepia", "dark", "black", "custom"]
                Rectangle {
                    required property string modelData
                    readonly property var colors: Theme.readingLook(modelData)
                    width: 44
                    height: 44
                    radius: 22
                    color: colors.bg
                    border.width: (opts.reader.opt("novelTheme") || "app") === modelData ? 2 : 1
                    border.color: (opts.reader.opt("novelTheme") || "app") === modelData ? Theme.accent : Theme.borderStrong
                    Text { anchors.centerIn: parent; text: "Aa"; color: parent.colors.text; font.family: App.bundledFont(Theme.fontSerif); font.pixelSize: 15 }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: opts.reader.setOpt("novelTheme", parent.modelData) }
                }
            }
        }
        Row {
            visible: opts.reader.opt("novelTheme") === "custom"
            spacing: 8
            ScButton { compact: true; text: qsTr("Page colour"); onClicked: { bgPicker.edit(Theme.readingLook("custom").bg); bgPicker.open() } }
            ScButton { compact: true; text: qsTr("Text colour"); onClicked: { textPicker.edit(Theme.readingLook("custom").text); textPicker.open() } }
        }

        OptionLabel { text: qsTr("Font") }
        Select {
            width: parent.width
            // The app's own three first, then every font on this device.
            model: [{ value: "Literata", label: qsTr("Literata (serif)"), font: App.bundledFont("Literata") }, { value: "DM Sans", label: qsTr("DM Sans (sans)"), font: "DM Sans" },
                    { value: "Space Grotesk", label: "Space Grotesk", font: "Space Grotesk" }]
                .concat((App.bundledFont("Selawik"), Qt.fontFamilies()).filter(f => ["Literata", "DM Sans", "Space Grotesk"].indexOf(f) < 0 && !f.startsWith("."))
                .map(f => ({ value: f, label: f, font: f })))
            value: opts.reader.fontFamily
            onPicked: (v) => opts.reader.setOpt("novelFont", v)
        }
        Segmented {
            options: [{ value: 300, label: qsTr("Light") }, { value: 400, label: qsTr("Regular") }, { value: 500, label: qsTr("Medium") }, { value: 600, label: qsTr("Bold") }]
            value: opts.reader.fontWeight
            onPicked: (v) => opts.reader.setOpt("novelWeight", v)
        }

        OptionLabel { text: qsTr("Size · %1").arg(opts.reader.fontSize) }
        ScSlider { width: parent.width; from: 13; to: 40; stepSize: 1; value: opts.reader.fontSize; onMoved: opts.reader.setOpt("novelSize", value) }
        OptionLabel { text: qsTr("Line spacing · %1").arg(opts.reader.lineHeight.toFixed(2)) }
        ScSlider { width: parent.width; from: 1.1; to: 2.6; stepSize: 0.05; value: opts.reader.lineHeight; onMoved: opts.reader.setOpt("novelLineHeight", Math.round(value * 100) / 100) }
        OptionLabel { text: qsTr("Paragraph spacing · %1").arg(opts.reader.paragraphSpacing.toFixed(1)) }
        ScSlider { width: parent.width; from: 0; to: 2.5; stepSize: 0.1; value: opts.reader.paragraphSpacing; onMoved: opts.reader.setOpt("novelParagraphSpacing", Math.round(value * 10) / 10) }
        OptionLabel { text: qsTr("Width · %1").arg(opts.reader.columnWidth) }
        ScSlider { width: parent.width; from: 400; to: 1400; stepSize: 10; value: opts.reader.opt("novelWidth") || 720; onMoved: opts.reader.setOpt("novelWidth", value) }
        OptionLabel { text: qsTr("Side margins · %1").arg(opts.reader.margin) }
        ScSlider { width: parent.width; from: 8; to: 120; stepSize: 2; value: opts.reader.margin; onMoved: opts.reader.setOpt("novelMargin", value) }
        OptionSwitch { visible: opts.reader.turns; text: qsTr("Landscape"); checked: opts.reader.sideways; onToggled: (c) => opts.reader.setOpt("novelLandscape", c) }
        OptionSwitch { text: qsTr("Justify text"); checked: opts.reader.opt("novelJustify") === true; onToggled: (c) => opts.reader.setOpt("novelJustify", c) }
        OptionSwitch { text: qsTr("Indent paragraphs"); checked: opts.reader.indent; onToggled: (c) => opts.reader.setOpt("novelIndent", c) }
        OptionSwitch { text: qsTr("Run on into the next chapter"); checked: opts.reader.opt("novelContinuous") !== false; onToggled: (c) => opts.reader.setOpt("novelContinuous", c) }
        OptionSwitch { visible: App.mobile && !Theme.eink; text: qsTr("Tap the sides to turn pages"); checked: opts.reader.tapPages; onToggled: (c) => opts.reader.setOpt("novelTapPages", c) }
        OptionSwitch { visible: App.platform === "android"; text: qsTranslate("ComicReader", "Volume keys turn pages"); checked: opts.reader.opt("novelVolumeKeys") === true; onToggled: (c) => opts.reader.setOpt("novelVolumeKeys", c) }
        OptionLabel { text: qsTr("Dim the page · %1%").arg(Math.round((Number(opts.reader.opt("novelDim")) || 0) * 100)) }
        ScSlider { width: parent.width; from: 0; to: 0.8; stepSize: 0.05; value: Number(opts.reader.opt("novelDim")) || 0; onMoved: opts.reader.setOpt("novelDim", Math.round(value * 100) / 100) }
        OptionLabel { text: qsTr("Auto-scroll speed · %1").arg(Number(opts.reader.opt("novelAutoScrollSpeed")) || 40) }
        ScSlider { width: parent.width; from: 10; to: 200; stepSize: 5; value: Number(opts.reader.opt("novelAutoScrollSpeed")) || 40; onMoved: opts.reader.setOpt("novelAutoScrollSpeed", value) }
        ScButton {
            compact: true
            iconName: "rotate-ccw"
            text: qsTr("Reset chapter look")
            Accessible.name: qsTr("Reset chapter look to defaults")
            onClicked: opts.reader.resetChapterLook()
        }

        // Key profiles (Settings → Keyboard), once there are any.
        OptionLabel { visible: keysSelect.visible; text: qsTr("Keys for this series") }
        Select {
            id: keysSelect
            visible: !!opts.reader.series.id && Keymap.profileNames.length > 0
            width: parent.width
            Accessible.name: qsTr("Keys for this series")
            model: [{ value: "", label: qsTr("Everyday keys") }].concat(Keymap.profileNames.map(n => ({ value: n, label: n })))
            value: opts.reader.keyProfile
            onPicked: (v) => opts.reader.setKeyProfile(v)
        }

        OptionLabel { text: qsTr("Read aloud") }
        Text {
            visible: !Speech.available
            width: parent.width
            text: qsTr("No voices installed.")
            color: Theme.textMuted
            wrapMode: Text.Wrap
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }
        Select {
            visible: Speech.available && Speech.voices.length > 0
            width: parent.width
            model: [{ value: "", label: qsTr("System voice") }].concat(Speech.voices.map(v => ({ value: v.id, label: v.name + " · " + v.language })))
            value: opts.ownVoice !== undefined ? opts.ownVoice : App.settings.ttsVoice || ""
            onPicked: (v) => { if (opts.ownVoice !== undefined) opts.keepVoice(v); else App.setSetting("ttsVoice", v); opts.reader.restartVoice() }
        }
        OptionSwitch {
            visible: Speech.available && Speech.voices.length > 0 && !!opts.reader.series.id
            text: qsTr("This voice only for this book")
            checked: opts.ownVoice !== undefined
            onToggled: (c) => { opts.keepVoice(c ? App.settings.ttsVoice || "" : undefined); opts.reader.restartVoice() }
        }
        OptionLabel { visible: Speech.available; text: qsTr("Voice speed · %1×").arg(Number(App.settings.ttsRate || 1).toFixed(2)) }
        ScSlider {
            visible: Speech.available
            width: parent.width; from: 0.5; to: 3; stepSize: 0.05; value: Number(App.settings.ttsRate) || 1
            onMoved: App.setSetting("ttsRate", Math.round(value * 100) / 100)
            onPressedChanged: if (!pressed) opts.reader.restartVoice()
        }
        OptionLabel { visible: Speech.available; text: qsTr("Voice pitch · %1×").arg(Number(App.settings.ttsPitch || 1).toFixed(2)) }
        ScSlider {
            visible: Speech.available
            width: parent.width; from: 0.5; to: 2; stepSize: 0.05; value: Number(App.settings.ttsPitch) || 1
            onMoved: App.setSetting("ttsPitch", Math.round(value * 100) / 100)
            onPressedChanged: if (!pressed) opts.reader.restartVoice()
        }
        ScButton {
            visible: Speech.available
            compact: true
            text: qsTranslate("SpokenWords", "Names and words…")
            onClicked: opts.reader.openSpokenWords()
        }
        OptionSwitch { visible: Speech.available; text: qsTr("Go on to the next chapter"); checked: App.settings.ttsContinue !== false; onToggled: (c) => App.setSetting("ttsContinue", c) }
        OptionSwitch { visible: Speech.available; text: qsTr("Keep the spoken paragraph on screen"); checked: App.settings.ttsFollow !== false; onToggled: (c) => App.setSetting("ttsFollow", c) }
        OptionSwitch { visible: Speech.available; text: qsTr("Highlight the spoken sentence"); checked: App.settings.ttsHighlight !== false; onToggled: (c) => App.setSetting("ttsHighlight", c) }
        OptionLabel { visible: Speech.available; text: qsTr("Pause between paragraphs · %1 s").arg(((Number(App.settings.ttsParagraphPause) || (App.settings.ttsParagraphPause === 0 ? 0 : 350)) / 1000).toFixed(1)) }
        ScSlider {
            visible: Speech.available
            width: parent.width; from: 0; to: 2000; stepSize: 50
            value: App.settings.ttsParagraphPause === undefined ? 350 : Number(App.settings.ttsParagraphPause)
            onMoved: App.setSetting("ttsParagraphPause", Math.round(value))
            onPressedChanged: if (!pressed) opts.reader.restartVoice()
        }
        OptionLabel { visible: Speech.available; text: qsTr("Pause between sentences · %1 s").arg(((Number(App.settings.ttsSentencePause) || 0) / 1000).toFixed(1)) }
        ScSlider {
            visible: Speech.available
            width: parent.width; from: 0; to: 1500; stepSize: 50
            value: Number(App.settings.ttsSentencePause) || 0
            onMoved: App.setSetting("ttsSentencePause", Math.round(value))
            onPressedChanged: if (!pressed) opts.reader.restartVoice()
        }
    }

    SplitPicker { id: splitPicker }
}
