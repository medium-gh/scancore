import QtCore
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Window
import Scancore

// Full-window comic reader. Vertical strip (webtoons) or single pages
// (manga), with eased scrolling, auto-hiding controls, progress saved as you
// read and the next chapter fetched ahead of time.
Rectangle {
    id: reader
    readonly property string preloadProfile: App.settings.lighter === true ? "low" : App.settings.readerPreload || "balanced"
    readonly property int aheadPages: preloadProfile === "low" ? 1 : preloadProfile === "high" ? 5 : 3
    function pageFailure(number, error) {
        if (error === "The site returned a page instead of an image.")
            return qsTr("The source returned a web page instead of an image for page %1.").arg(number)
        return qsTr("Page %1 did not load").arg(number)
    }
    property var series: ({})
    property var chapters: []
    property int index: 0
    // Where to open the first chapter ({panel}), a page bookmark's page,
    // instead of where it was left.
    property var startAt: null

    readonly property var unit: chapters[index] || ({})
    readonly property bool hasPrev: index > 0
    readonly property bool hasNext: index < chapters.length - 1
    // Read to the end of a story that is over: a score for it.
    readonly property bool over: !hasNext && !!series.id && Router.isOver(series)
    LazyPanel { id: scoring; ScoreSheet { seriesId: reader.series.id; ended: Object.assign({}, reader.series, { media: "comic" }) } }
    function askScore() { scoring.open() }
    property int endTold: -1

    property var task: null
    property var nextTask: null
    readonly property var panels: task && task.ok ? task.result.panels : []
    readonly property string referer: task && task.ok ? task.result.referer : ""

    // Settings chosen for this series alone (the reader's settings, "Only
    // this series") win over the general ones. Kept with the series' own
    // settings ("reader"), which sync to the reader's other devices; older
    // ones from the readerSeries setting are read until they change.
    property int seriesRevision: 0
    readonly property var seriesPrefs: {
        App.dependOn(seriesRevision)
        if (!series.id) return null
        const own = Library.seriesSettings(series.id).reader
        if (own && typeof own === "object") return own
        const all = App.settings.readerSeries || {}
        return all[series.id] ? all[series.id] : null
    }
    function storeSeriesPrefs(prefs) {
        Library.setSeriesSetting(series.id, "reader", prefs)
        // Gone from the old place, so it is not read back from there.
        const all = Object.assign({}, App.settings.readerSeries || {})
        if (all[series.id] !== undefined) {
            delete all[series.id]
            App.setSetting("readerSeries", all)
        }
        seriesRevision++
    }
    // Without settings of its own, the preset that is on (its own pick, or
    // its kind's) comes before the general ones.
    readonly property ReadingPreset preset: ReadingPreset {
        series: reader.series
        readonly property string kept: reader.series.id ? Library.seriesSettings(reader.series.id).readerKind || "" : ""
        kind: { const k = reader.kind || kept || ReadingTools.comicKind(reader.series); return k === "strip" ? "strip" : k ? "paged" : "" }
    }
    readonly property bool presetOn: !seriesPrefs && preset.current !== null
    function opt(name, fallback) {
        if (seriesPrefs && seriesPrefs[name] !== undefined) return seriesPrefs[name]
        const mine = presetOn ? preset.prefs : null
        const value = mine && mine[name] !== undefined ? mine[name] : App.settings[name]
        return value === undefined || value === null ? fallback : value
    }
    function setOpt(name, value) {
        if (!seriesPrefs) {
            if (presetOn) preset.set({ [name]: value })
            else App.setSetting(name, value)
            return
        }
        const mine = Object.assign({}, seriesPrefs)
        mine[name] = value
        storeSeriesPrefs(mine)
    }
    function setSeriesOnly(on) {
        if (on && presetOn)
            storeSeriesPrefs(snapshot())
        else if (on)
            storeSeriesPrefs({ readerMode: mode, readerDirection: direction, readerWidth: opt("readerWidth", 820),
                               readerWidthPercent: widthPercent,
                               readerGap: gap, readerSpread: opt("readerSpread", "single"), readerFirstAlone: opt("readerFirstAlone", true) !== false,
                               readerCrop: crop, readerLandscape: sideways })
        else
            storeSeriesPrefs(null)
    }
    // What a new preset is made of: everything about how it is read now.
    function snapshot() {
        return { readerMode: mode, readerDirection: direction, readerWidth: opt("readerWidth", 820), readerWidthPercent: widthPercent,
                 readerGap: gap, readerSpread: opt("readerSpread", "single"), readerFirstAlone: opt("readerFirstAlone", true) !== false,
                 readerCrop: crop, readerLandscape: opt("readerLandscape", false) === true,
                 readerSplitWide: splitWide, readerGuided: opt("readerGuided", false) === true, readerContinuous: opt("readerContinuous", true) !== false,
                 readerBrightness: brightness, readerWarmth: warmth, readerGrey: opt("readerGrey", false) === true, readerContrast: Number(opt("readerContrast", 0)) || 0, readerInvert: opt("readerInvert", false) === true,
                 readerSharpen: sharpen, readerTapZones: tapZones, readerTapInvert: tapInvert, readerStripTaps: stripTaps,
                 readerVolumeKeys: opt("readerVolumeKeys", false) === true }
    }
    // One picked for this title: strip or pages comes with it. Back to none,
    // it is read as what it is again.
    function usePreset(id) {
        const next = preset.all.find(p => p.id === id), way = next ? (next.prefs || {}).readerMode : ""
        if (way) keepKind(way === "strip" ? "strip" : next.prefs.readerDirection === "rtl" ? "rtl" : "ltr")
        else if (!next && ReadingTools.comicKind(series)) keepKind(ReadingTools.comicKind(series))
        if (seriesPrefs) storeSeriesPrefs(null)
        preset.pick(id)
    }
    function newPreset(name) {
        const prefs = snapshot()
        if (!preset.add(name, prefs)) return
        keepKind(mode === "strip" ? "strip" : direction)
        if (seriesPrefs) storeSeriesPrefs(null)
    }

    // "auto": a webtoon as a strip, a manga as pages. Worked out once for
    // each comic and kept with it ("readerKind": strip, rtl or ltr pages, or
    // paged, the general direction), so it never changes under the reader;
    // a choice made here changes only that. With a preset too: one for every
    // webtoon would turn over all of them.
    readonly property bool autoMode: presetOn || ["strip", "paged"].indexOf(opt("readerMode", "auto")) < 0
    property string kind: ""
    readonly property bool judging: autoMode && !kind
    readonly property string mode: (autoMode ? kind : opt("readerMode", "auto")) === "strip" || judging ? "strip" : "paged"
    readonly property string direction: (autoMode && (kind === "rtl" || kind === "ltr") ? kind : opt("readerDirection", "ltr")) === "rtl" ? "rtl" : "ltr"
    function keepKind(next) {
        kind = next
        if (series.id && next) Library.setSeriesSetting(series.id, "readerKind", next)
    }
    function setMode(next) { if (autoMode) turnTo(next === "strip" ? "strip" : ReadingTools.comicKind(series) === "rtl" ? "rtl" : "paged"); else setOpt("readerMode", next) }
    function setDirection(next) { if (autoMode) turnTo(next === "rtl" ? "rtl" : "ltr"); else setOpt("readerDirection", next) }
    // (A preset picked for this very title learns it.)
    function turnTo(next) {
        keepKind(next)
        if (presetOn && preset.own === preset.id) preset.set({ readerMode: mode, readerDirection: direction })
    }
    // As it opens: what was kept; a comic begun before there was "auto"
    // stays the strip it was; else what it is called. Not known: its first
    // pages say (they are measured, then shown).
    function startKind() {
        const kept = series.id ? Library.seriesSettings(series.id).readerKind || "" : ""
        if (kept) kind = kept
        else if (presetOn && ReadingTools.comicKind(series)) keepKind(ReadingTools.comicKind(series))
        else if (series.id && Library.lastProgress(series.id).unitKey) keepKind("strip")
        else keepKind(ReadingTools.comicKind(series))
    }
    property var samples: []
    property var afterJudging: null
    function judge(then) {
        const list = panels, picks = list.length > 3 ? [1, 2, 3] : list.map((p, i) => i)
        afterJudging = then
        const known = picks.map(i => list[i]).filter(p => p.width > 0 && p.height > 0)
        if (known.length) return judged(known.map(p => p.height / p.width))
        samples = picks.map(i => list[i].url)
        patience.restart()
    }
    function judged(ratios) {
        patience.stop()
        samples = []
        const found = ReadingTools.shapeKind(ratios, panels.length)
        if (found) keepKind(found)
        else kind = "strip"
        const then = afterJudging
        afterJudging = null
        if (then) then()
    }
    Timer { id: patience; interval: 4000; onTriggered: reader.judged(probes.measured()) }
    Repeater {
        id: probes
        model: reader.samples
        PanelImage {
            required property string modelData
            visible: false
            preload: true
            source: modelData
            referer: reader.referer
            onLoaded: { const all = probes.measured(); if (all.length === probes.count) reader.judged(all) }
        }
        function measured() {
            const out = []
            for (let i = 0; i < count; ++i) {
                const p = itemAt(i) as PanelImage
                if (p && p.sourceWidth > 0) out.push(p.sourceHeight / p.sourceWidth)
            }
            return out
        }
    }
    readonly property int gap: opt("readerGap", 0)
    readonly property bool crop: opt("readerCrop", false) === true
    // Pages translated over (Translator), from the source's language.
    // SCANCORE_START {"translate": true} opens readers translating (tests).
    property bool translating: App.startAction.translate === true
    readonly property string translateFrom: {
        const key = reader.series.source || ""
        const found = key ? Comics.sources().find(s => s.key === key) : null
        return found && found.language ? String(found.language) : ""
    }
    // What a language model is told about a page besides its bubbles: the
    // series (its memory of names and the story is kept under it), the
    // chapter, and up to three pages before and one after, in `list`.
    function translateContext(list, i, chapter) {
        const url = (k) => list[k] ? list[k].url : ""
        return {
            work: series.title || "",
            scope: String(series.id || series.sourceUrl || series.title || ""),
            chapter: (chapters[chapter] || {}).title || "",
            before: [url(i - 3), url(i - 2), url(i - 1)].filter(u => u),
            after: [url(i + 1)].filter(u => u)
        }
    }
    // Small scans enlarged: sharpened as they are (0 off, to 1).
    readonly property real sharpen: Number(opt("readerSharpen", 0)) || 0
    // The strip runs on into the next chapter: it joins the strip once
    // fetched (at 70% of this one), after a line naming it, and the chapter
    // read changes as it scrolls past (Mihon's continuous webtoon). Off, a
    // chapter ends with the next-chapter card.
    readonly property bool continuous: mode === "strip" && opt("readerContinuous", true) !== false
    // The strip's rows: {chapter, panel, ratio}; panel -1 is the line before
    // a chapter; ratio is the page's height over its width once known (from
    // the source, or measured when it loads), so a row built again (scrolled
    // back to) has its height at once. stripChapters: chapter index →
    // {panels, referer, start row}.
    ListModel { id: stripModel }
    property var stripChapters: ({})
    property var chapterTasks: ({})
    function stripFill() {
        stripModel.clear()
        stripChapters = {}
        if (judging) return
        pageRatios = []
        resumeRow = -1
        if (mode !== "strip" || !task || !task.ok) return
        stripAppend(index, task.result)
    }
    function stripAppend(ci, result) {
        if (stripChapters[ci] || !result || !result.panels) return
        const chapters = Object.assign({}, stripChapters)
        if (stripModel.count > 0) stripModel.append({ chapter: ci, panel: -1, ratio: 0 })
        chapters[ci] = { panels: result.panels, referer: result.referer || "", start: stripModel.count }
        stripChapters = chapters
        const rows = []
        for (let k = 0; k < result.panels.length; ++k) {
            const p = result.panels[k]
            rows.push({ chapter: ci, panel: k, ratio: p.width > 0 && p.height > 0 ? p.height / p.width : 0 })
        }
        stripModel.append(rows)
    }
    // A page whose size is not known yet stands as tall as the others here
    // turned out: a book's page is 1.4 times its width, a strip's several
    // times that, and a swipe ran right through a chapter still loading (#68).
    property real pageGuess: 1.4
    property var pageRatios: []
    function learnPage(ratio) {
        pageRatios.push(ratio)
        const n = pageRatios.length
        if (n !== 1 && n !== 4 && n !== 12) return
        pageGuess = Math.max(0.5, Math.min(12, pageRatios.slice().sort((a, b) => a - b)[n >> 1]))
    }
    // The place gone back to, until its page has its real height (or the
    // strip is scrolled): so far down that page, not down its guess.
    property int resumeRow: -1
    property real resumeOffset: 0
    function returnToPlace() {
        const item = resumeRow >= 0 && mode === "strip" ? strip.itemAtIndex(resumeRow) : null
        if (item) strip.contentY = Math.max(strip.originY, item.y + item.height * resumeOffset - strip.height * 0.35)
    }
    // The screen turned, or a window grew: the strip's pages are higher or
    // lower, and what was read is gone back to.
    property var stripHeld: null
    Timer {
        id: stripSettled
        interval: 200
        onTriggered: {
            if (reader.restoring) return restart()
            reader.stripHeld = { chapter: reader.index, panel: reader.currentPanel, part: reader.stripPartial,
                                 start: strip.contentY <= strip.originY + 1 }
        }
    }
    onWidthChanged: if (stripHeld) Qt.callLater(keepStrip)
    function keepStrip() {
        const at = stripHeld, c = at ? stripChapters[at.chapter] : null
        if (!c || mode !== "strip" || widthTween.running) return
        strip.cancelFlick()
        strip.forceLayout()
        resumeRow = at.start ? -1 : c.start + at.panel
        resumeOffset = at.part
        if (at.start) strip.contentY = strip.originY
        else if (!strip.itemAtIndex(resumeRow)) strip.positionViewAtIndex(resumeRow, ListView.Beginning)
        returnToPlace()
    }
    function stripRow(p) {
        const c = stripChapters[index]
        return c ? c.start + p : p
    }
    // Scrolled into another chapter of the strip: it becomes the one read
    // (its progress, page count and the next one's prefetch), with no jump.
    function stripSwitch(ci, panel) {
        if (ci === index || !chapterTasks[ci] || restoring) return
        if (ci > index) markFinished()
        saveProgress(true)
        index = ci
        finished = false
        prefetchFailures = 0
        task = chapterTasks[ci]
        nextTask = null
        currentPanel = panel
        Presence.show("comic", series.title || "", chapters[ci].title || "", { cover: series.cover || "", anilist: Number((series.extra || {}).anilist) || 0 })
    }
    // A zero percentage keeps the existing fixed pixel preference.
    readonly property int widthPercent: Math.max(0, Math.min(100, opt("readerWidthPercent", 0)))
    readonly property int targetWidth: widthPercent > 0 ? Math.round(width * widthPercent / 100)
        : Math.min(width, opt("readerWidth", 820))
    property real animatedWidth: -1
    readonly property int stripWidth: animatedWidth < 0 ? targetWidth : Math.round(animatedWidth)
    readonly property int effectivePercent: Math.round(100 * targetWidth / Math.max(1, width))
    NumberAnimation {
        id: widthTween
        target: reader
        property: "animatedWidth"
        easing.type: Easing.OutCubic
        duration: Motion.fast
        onFinished: reader.animatedWidth = -1
    }
    property int anchorRow: -1
    property real anchorFraction: 0
    onStripWidthChanged: {
        if (anchorRow < 0 || animatedWidth < 0) return
        strip.forceLayout()
        const current = strip.itemAtIndex(anchorRow)
        if (current) {
            const target = current.y + anchorFraction * current.height - strip.height * 0.35
            strip.contentY = Math.max(strip.originY, Math.min(target, strip.originY + strip.contentHeight - strip.height))
        }
    }
    function resizeStrip(percent, pixels) {
        widthTween.stop()
        const y = strip.contentY + strip.height * 0.35
        const row = strip.indexAt(strip.width / 2, y)
        const page = row >= 0 ? strip.itemAtIndex(row) : null
        anchorRow = row
        anchorFraction = page && page.height ? (y - page.y) / page.height : 0
        animatedWidth = stripWidth
        resetStripZoom()
        if (pixels !== undefined) setOpt("readerWidth", pixels)
        else setOpt("readerWidthPercent", percent === 0 ? 0 : Math.max(10, Math.min(100, Math.round(percent))))
        if (!Motion.fast || animatedWidth === targetWidth) {
            animatedWidth = targetWidth
            animatedWidth = -1
            return
        }
        widthTween.from = animatedWidth
        widthTween.to = targetWidth
        widthTween.start()
    }
    // Colour filter: brightness and warmth are shades over the page (they
    // change live); grey and invert are applied while pages decode.
    readonly property real brightness: Math.max(0.2, Math.min(1, Number(opt("readerBrightness", 1))))
    readonly property real warmth: Math.max(0, Math.min(1, Number(opt("readerWarmth", 0))))
    readonly property string imageFilter: [opt("readerGrey", false) === true ? "grey" : "",
                                           Number(opt("readerContrast", 0)) > 0 ? "contrast" + Number(opt("readerContrast", 0)) : "",
                                           opt("readerInvert", false) === true ? "invert" : ""].filter(f => f).join(" ")
    // Pages: a wide spread shown as its two halves, one after the other.
    readonly property bool splitWide: opt("readerSplitWide", false) === true
    // Pages: one panel at a time, zoomed to fit; turning goes on to the
    // next panel, then the next page.
    readonly property bool guided: mode === "paged" && opt("readerGuided", false) === true
    readonly property string tapZones: opt("readerTapZones", "sides")
    readonly property string tapInvert: opt("readerTapInvert", "none")
    readonly property bool stripTaps: opt("readerStripTaps", false) === true
    // Holding a finger (or the mouse) on the page magnifies it twice, under
    // the finger or at the middle, until it lets go: small dialogue and
    // margin notes. Double tap (double click) zooms in on paged pages.
    readonly property bool longPressZoom: opt("readerLongPressZoom", true) !== false
    readonly property bool longPressAtCentre: opt("readerLongPressZoomAt", "press") === "centre"
    readonly property bool doubleTapZoom: opt("readerDoubleTapZoom", true) !== false
    // Where a double tap zooms, a single tap waits to be sure it is not the
    // first of two (as Android's own single-tap-confirmed): otherwise the
    // first tap toggles the controls or turns, then the second zooms.
    Timer {
        id: tapWait
        interval: Qt.styleHints.mouseDoubleClickInterval
        property var run: null
        onTriggered: {
            const f = run
            run = null
            if (f) f()
        }
    }
    function afterDoubleTap(f) {
        tapWait.run = f
        tapWait.restart()
    }
    function cancelTap() {
        tapWait.stop()
        tapWait.run = null
    }
    // Holding a speech bubble, or a double tap on it, lifts it off the page.
    readonly property bool liftsBubbles: opt("readerBubbles", true) !== false && !App.tv
    readonly property real bubbleZoom: bubble.open ? bubble.factor : 1
    // The page it is on, drawn sharper meanwhile.
    property Item liftedFrom: null
    function bubbleAt(item, x, y, miss) {
        if (!liftsBubbles || pageText.opened) return miss()
        let page = Qt.rect(0, 0, 0, 0)
        liftedFrom = null
        if (item === strip) {
            const i = strip.indexAt(x + strip.contentX, y + strip.contentY), row = i >= 0 ? strip.itemAtIndex(i) : null
            if (!row || !row.pageImage) return miss()
            liftedFrom = row.pageImage
            // (Its pages go on past the screen.)
            page = Qt.rect(row.pageImage.mapToItem(strip, 0, 0).x, -100000, row.pageImage.width, 200000)
        } else {
            const a = pageView.pageImage, b = pageView.secondImage
            page = a.mapToItem(pageView, Qt.rect(0, 0, a.width, a.height))
            if (b.visible) {
                const q = b.mapToItem(pageView, Qt.rect(0, 0, b.width, b.height))
                const left = Math.min(page.x, q.x), top = Math.min(page.y, q.y)
                page = Qt.rect(left, top, Math.max(page.x + page.width, q.x + q.width) - left, Math.max(page.y + page.height, q.y + q.height) - top)
            }
        }
        bubble.at(item, x, y, page, miss)
    }
    property bool magnifying: false
    property point magnifyAt: Qt.point(0, 0)
    function startMagnifier(item, x, y) {
        if (!longPressZoom) return
        magnifyAt = longPressAtCentre ? Qt.point(item.width / 2, item.height / 2) : Qt.point(x, y)
        magnifying = true
        controlsShown = false
    }
    function moveMagnifier(x, y) { if (magnifying && !longPressAtCentre) magnifyAt = Qt.point(x, y) }
    // Where a finger is on `item` (the strip's screen, or the page) as it
    // would be with nothing magnified: the magnifier's centre comes from
    // this. A handler on the list reports its content's coordinates, and
    // one under the magnifier its scaled ones; either put the lens away
    // from the finger.
    function plainPoint(item, sceneX, sceneY) {
        const p = item.parent.mapFromItem(null, sceneX, sceneY)
        const z = item === strip ? stripZoom : 1
        return Qt.point((p.x - item.x) / z, (p.y - item.y) / z)
    }

    // Zoom in the strip: pinch (a touchpad's too), a double tap on phones,
    // or Ctrl + wheel past the window's width. The list is made smaller by
    // the zoom and scaled back up, so what it shows is what is on screen:
    // scrolling, the page being read and the next chapter work as at 1x, and
    // moving sideways is the list's own horizontal scroll.
    property real stripZoom: 1
    readonly property bool stripZoomed: stripZoom > 1.01
    // (x, y) in the strip, as the pointer finds it, stays where it is.
    function zoomStrip(x, y, target) {
        const z = Math.max(stripMin, Math.min(4, target))
        const old = stripZoom
        // (Tiny steps too: an animation's last one lands exactly on 1.)
        if (z === old) return
        const cx = strip.contentX + x - x * old / z
        const cy = strip.contentY + y - y * old / z
        stripZoom = z
        strip.contentX = Math.max(0, Math.min(width - width / z, z === 1 ? 0 : cx))
        strip.contentY = Math.max(strip.originY, Math.min(strip.originY + Math.max(0, strip.contentHeight - strip.height), cy))
    }
    function resetStripZoom() {
        stripZoomAnim.stop()
        stripUnderBack.stop()
        stripZoom = 1
        stripUnder = 1
        strip.contentX = 0
    }
    // Zoom feel (Komikku's as the baseline). The strip zooms out past the
    // fit, down to half, and stays there, showing more of it (Settings →
    // Reading → Zoom out in the vertical strip). Paged pages, and the strip
    // with that off, go on a little past the fit against resistance and
    // ease back on release. One let go just either side of the fit eases
    // onto it. Taps and releases ease in and out, not OutCubic's jump.
    readonly property bool stripZoomOut: opt("readerZoomOut", true) !== false
    readonly property real stripMin: stripZoomOut ? 0.5 : 1
    onStripMinChanged: if (stripZoom < stripMin) resetStripZoom()
    readonly property real fitSnap: 1.08
    readonly property real fitSnapUnder: 0.94
    function rubber(t) { return t >= 1 ? t : 1 - (1 - Math.max(0.4, t)) * 0.4 }
    // (A pinch caught while easing back starts from where it is.)
    function unrubber(s) { return s >= 1 ? s : 1 - (1 - s) / 0.4 }
    readonly property int zoomDuration: Motion.ms(300)
    // The strip's part below the fit: only drawn smaller, about the pinch.
    property real stripUnder: 1
    property point stripUnderAt: Qt.point(0, 0)
    NumberAnimation {
        id: stripUnderBack
        target: reader
        property: "stripUnder"
        to: 1
        duration: reader.zoomDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.standard
    }
    // Double tap: in to 2x at the tap (as Komikku), or back to the fit from
    // a zoom either way.
    function toggleStripZoom(x, y) {
        animateStripZoom(x, y, Math.abs(stripZoom - 1) > 0.01 ? 1 : 2)
    }
    function animateStripZoom(x, y, factor) {
        stripZoomAnim.stop()
        stripZoomAnim.atX = x
        stripZoomAnim.atY = y
        stripZoomAnim.from = stripZoom
        stripZoomAnim.to = factor
        stripZoomAnim.start()
    }
    NumberAnimation {
        id: stripZoomAnim
        property real atX: 0
        property real atY: 0
        property real step: 1
        target: stripZoomAnim
        property: "step"
        duration: reader.zoomDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.standard
        // Stepped through zoomStrip, so the point tapped stays put.
        onStepChanged: if (running) {
            // The tapped point moves with each step: follow it in the list.
            const before = reader.stripZoom
            reader.zoomStrip(atX, atY, step)
            atX = atX * before / reader.stripZoom
            atY = atY * before / reader.stripZoom
        }
        // The last step comes once it has stopped running.
        onFinished: reader.zoomStrip(atX, atY, to)
    }

    // ---------------------------------------------------------- this page
    // Copy, save or share a page: a right click on it, a long press when the
    // long press does not zoom, or More → This page.
    // {url, referer, chapter, number, item (its PanelImage, when known)} of
    // a chapter's page, or null.
    function pageRef(chapter, panel, item) {
        const c = stripChapters[chapter]
        const list = c ? c.panels : chapter === index ? panels : []
        const p = panel >= 0 ? list[panel] : null
        return p && p.url ? { url: p.url, referer: c ? (c.referer || referer) : referer, chapter: chapter, number: panel + 1, item: item || null } : null
    }
    // The page under (x, y) of the strip or the paged view.
    function pageUnder(item, x, y) {
        if (item === strip) {
            const i = strip.indexAt(x + strip.contentX, y + strip.contentY)
            const row = i >= 0 ? stripModel.get(i) : null
            const shownRow = i >= 0 ? strip.itemAtIndex(i) : null
            return row && row.panel >= 0 ? pageRef(row.chapter, row.panel, shownRow ? shownRow.pageImage : null) : null
        }
        const shown = pageView.shown
        if (shown.length > 1) {
            const second = pageView.secondImage, q = second.mapFromItem(item, x, y)
            if (q.x >= 0 && q.x <= second.width) return pageRef(index, shown[1], second)
        }
        return pageRef(index, shown[0], pageView.pageImage)
    }
    function pageInView() {
        if (mode === "paged") return pageRef(index, pageView.shown[0], pageView.pageImage)
        return pageUnder(strip, strip.width / 2, strip.height * 0.35) || pageRef(index, currentPanel)
    }
    function copyChapterInfo() {
        const parts = []
        if (series.title) parts.push(String(series.title))
        if (unit.title) parts.push(Router.unitText(unit.title))
        const header = parts.join(" — ")
        const link = unit.url ? String(unit.url) : ""
        const text = header && link ? (header + "\n" + link) : (header || link)
        if (!text) return
        App.copy(text)
        Router.toast(link ? qsTr("Copied chapter info and link") : qsTr("Copied chapter info"))
    }
    // Its picture is here to work on, with a pointer or a finger (so not from
    // a TV's remote).
    function pageReady(page) { return !!page.item && page.item.status === PanelImage.Ready && !page.item.hidden && !App.tv }
    function pageMenu(anchor, x, y, page) {
        if (!page) return
        magnifying = false
        const list = [{ text: qsTr("Copy image"), icon: "copy", run: () => pageDo("copy", page) },
                      { text: qsTr("Copy chapter info"), icon: "link", run: () => reader.copyChapterInfo() },
                      { text: qsTr("Save image…"), icon: "download", run: () => pageDo("save", page) }]
        if (App.platform === "android") list.push({ text: qsTr("Share…"), icon: "share-2", run: () => pageDo("share", page) })
        if (pageReady(page)) {
            // The text pressed is picked at once.
            const at = anchor === strip || anchor === pageView ? page.item.mapFromItem(anchor, x, y) : null
            list.push({ text: qsTr("Text on this page"), icon: "type", run: () => reader.showText(page, at) })
        }
        const unit = chapters[page.chapter] || {}
        if (series.id && unit.key) {
            const marked = Library.hasPageMark(series.id, unit.key, page.number - 1)
            list.push({ text: marked ? qsTr("Remove page bookmark") : qsTr("Bookmark this page"), icon: marked ? "bookmark-check" : "bookmark-plus",
                        run: () => reader.togglePageMark(page) })
            list.push({ text: qsTr("Use as cover"), icon: "image", run: () => pageDo("cover", page) })
        }
        // An ad or a group's banner: gone from every chapter (PageFilter).
        if (pageReady(page)) {
            list.push({ text: qsTr("Hide this picture everywhere"), icon: "eye-off", run: () => reader.hidePage(page) })
            list.push({ text: qsTr("Erase part of it…"), icon: "eraser", run: () => eraser.open(page) })
        }
        pageActions.openAt(anchor, x, y, list)
    }
    function showText(page, at) {
        magnifying = false
        autoScrolling = false
        controlsShown = false
        pageText.context = translateContext((stripChapters[page.chapter] || { panels: panels }).panels, page.number - 1, page.chapter)
        pageText.open(at ? { item: page.item, x: at.x, y: at.y } : null)
    }
    // The pages on screen, and whether one of them is still loading.
    function pagesSeen() {
        const pages = []
        let waiting = false
        const add = (ref) => {
            if (!ref || !ref.item || ref.item.hidden) return
            if (ref.item.status === PanelImage.Ready) pages.push(ref)
            else if (ref.item.status === PanelImage.Loading) waiting = true
        }
        if (mode === "paged") {
            pageView.shown.forEach((p, k) => add(pageRef(index, p, k ? pageView.secondImage : pageView.pageImage)))
        } else {
            for (let i = 0; i < stripModel.count; i++) {
                const row = strip.itemAtIndex(i)
                if (row && !row.line && row.onScreen()) add(pageRef(row.chapter, row.panel, row.pageImage))
            }
        }
        return { pages: pages, waiting: waiting }
    }
    readonly property bool readingText: pageText.opened
    // Pages turned sideways, and a page looked at up close, have the left
    // edge to themselves while nothing else is up (iPhone's back swipe).
    readonly property bool keepsEdge: !controlsShown && !readingText && (mode === "paged" || stripZoomed)
    // Back: what is open over the page first.
    function handleBack() {
        if (pageText.opened) pageText.close()
        else if (bubble.open) bubble.close()
        else if (eraser.page) eraser.close()
        else return false
        return true
    }
    PageText {
        id: pageText
        from: reader.translateFrom
        insetTop: reader.insetTop
        insetBottom: reader.insetBottom
        here: reader.pagesSeen
        onClosed: reader.forceActiveFocus()
    }
    // A page bookmark: the series page's Notes lists them and opens the
    // chapter at that page.
    function togglePageMark(page) {
        const unit = chapters[page.chapter] || {}
        if (Library.hasPageMark(series.id, unit.key, page.number - 1)) {
            Library.removePageMark(series.id, unit.key, page.number - 1)
            Router.toast(qsTr("Page bookmark removed"))
        } else {
            Library.addPageMark(series.id, { unitKey: unit.key, unitTitle: unit.title || "", unitNumber: unit.number || "",
                                             page: page.number - 1, position: { panel: page.number - 1 } })
            Router.toast(qsTr("Page bookmarked. Find it under Notes on the series' page."), "success")
        }
    }
    function hidePage(page) {
        const task = PageFilter.hide(page.url, page.referer)
        task.finished.connect(() => Router.toast(qsTr("Hidden wherever it shows up. Settings → Reading lists what is hidden."), "success"))
        task.failed.connect((error) => Router.toast(error, "error"))
    }
    property var pageTask: null
    property string pageAction: ""
    property var pageTarget: null
    function pageDo(action, page) {
        pageAction = action
        pageTarget = page
        pageTask = App.pageFile(page.url, page.referer)
    }
    function pageName(page, suffix) {
        const chapter = (chapters[page.chapter] || {})
        const parts = [series.title || "", chapter.number ? qsTr("Chapter %1").arg(chapter.number) : (chapter.title || ""), qsTr("page %1").arg(page.number)]
        return parts.filter(t => t).join(" - ").replace(/[\\/:*?"<>|]+/g, " ").replace(/\s+/g, " ").trim().slice(0, 150) + "." + suffix
    }
    Connections {
        target: reader.pageTask
        function onFinished(file) {
            if (reader.pageAction === "copy") {
                const ok = App.copyImageFile(file.path, file.mime)
                Router.toast(ok ? qsTr("Page copied") : qsTr("The page could not be copied"), ok ? "success" : "error")
            } else if (reader.pageAction === "cover") {
                const ok = Library.setCoverFile(reader.series.id, file.path)
                Router.toast(ok ? qsTr("Cover changed") : qsTr("That picture could not be read"), ok ? "success" : "error")
            } else if (reader.pageAction === "share") {
                if (!App.shareFile(file.path, file.mime, reader.pageName(reader.pageTarget, file.suffix)))
                    Router.toast(qsTr("The page could not be shared"), "error")
            } else {
                pageSave.file = file
                pageSave.nameFilters = [qsTr("Picture (*.%1)").arg(file.suffix)]
                pageSave.defaultSuffix = file.suffix
                const name = reader.pageName(reader.pageTarget, file.suffix)
                const folder = String(pageSave.currentFolder || "")
                pageSave.selectedFile = folder ? folder + "/" + encodeURIComponent(name) : name
                pageSave.open()
            }
        }
        function onFailed(error) { Router.toast(error, "error") }
    }
    ActionMenu { id: pageActions }

    // Erasing part of a page (a banner, a credit, a watermark): boxes dragged
    // over it are painted over with the colour round them, on this picture
    // wherever it shows up (PageFilter).
    Item {
        id: eraser
        anchors.fill: parent
        z: 1000
        visible: page !== null
        property var page: null
        // The page on screen, in this item's coordinates.
        property rect area: Qt.rect(0, 0, 0, 0)
        // Boxes in this item's coordinates; the one being dragged.
        property var boxes: []
        property var draft: null
        function open(ref) {
            reader.magnifying = false
            if (reader.mode !== "paged") reader.resetStripZoom()
            else pageView.resetZoom()
            boxes = []
            draft = null
            page = ref
            area = ref.item.mapToItem(eraser, 0, 0, ref.item.width, ref.item.height)
        }
        function close() { page = null; boxes = []; draft = null; reader.forceActiveFocus() }
        function clampPoint(x, y) {
            const top = Math.max(area.y, 0), bottom = Math.min(area.y + area.height, height)
            return Qt.point(Math.max(area.x, Math.min(area.x + area.width, x)), Math.max(top, Math.min(bottom, y)))
        }
        function save() {
            const shown = page.item.shownRect
            const parts = boxes.map(b => ({
                x: shown.x + (b.x - area.x) / area.width * shown.width,
                y: shown.y + (b.y - area.y) / area.height * shown.height,
                w: b.width / area.width * shown.width,
                h: b.height / area.height * shown.height
            }))
            const task = PageFilter.erase(page.url, page.referer, parts)
            task.finished.connect(() => Router.toast(qsTr("Erased wherever this picture shows up."), "success"))
            task.failed.connect((error) => Router.toast(error, "error"))
            close()
        }
        Keys.onEscapePressed: close()
        onVisibleChanged: if (visible) forceActiveFocus()

        // Dim all but the page.
        Rectangle { x: 0; y: 0; width: parent.width; height: Math.max(0, eraser.area.y); color: "#b3000000" }
        Rectangle { x: 0; y: eraser.area.y + eraser.area.height; width: parent.width; height: Math.max(0, parent.height - y); color: "#b3000000" }
        Rectangle { x: 0; y: eraser.area.y; width: Math.max(0, eraser.area.x); height: eraser.area.height; color: "#b3000000" }
        Rectangle { x: eraser.area.x + eraser.area.width; y: eraser.area.y; width: Math.max(0, parent.width - x); height: eraser.area.height; color: "#b3000000" }
        MouseArea {
            anchors.fill: parent
            preventStealing: true
            cursorShape: Qt.CrossCursor
            property point from
            onPressed: (mouse) => from = eraser.clampPoint(mouse.x, mouse.y)
            onPositionChanged: (mouse) => {
                const to = eraser.clampPoint(mouse.x, mouse.y)
                eraser.draft = Qt.rect(Math.min(from.x, to.x), Math.min(from.y, to.y), Math.abs(to.x - from.x), Math.abs(to.y - from.y))
            }
            onReleased: {
                if (eraser.draft && eraser.draft.width > 6 && eraser.draft.height > 6) eraser.boxes = eraser.boxes.concat([eraser.draft])
                eraser.draft = null
            }
            onWheel: (wheel) => wheel.accepted = true
        }
        Repeater {
            model: eraser.boxes.concat(eraser.draft ? [eraser.draft] : [])
            Rectangle {
                required property var modelData
                x: modelData.x; y: modelData.y; width: modelData.width; height: modelData.height
                color: "#59ef4444"
                border.width: 2
                border.color: "#ef4444"
            }
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 24 + reader.insetBottom
            width: bar.width + 24
            height: bar.height + 16
            radius: height / 2
            color: "#e6141416"
            border.width: 1
            border.color: "#33ffffff"
            Row {
                id: bar
                anchors.centerIn: parent
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 6
                    text: eraser.boxes.length === 1 ? qsTr("1 part") : eraser.boxes.length ? qsTr("%1 parts").arg(eraser.boxes.length) : qsTr("Drag over what to erase")
                    color: "#e4e4e7"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                }
                ScButton { compact: true; text: qsTr("Undo"); enabled: eraser.boxes.length > 0; onClicked: eraser.boxes = eraser.boxes.slice(0, -1) }
                ScButton { compact: true; text: qsTr("Cancel"); onClicked: eraser.close() }
                ScButton { compact: true; variant: "primary"; text: qsTr("Erase"); enabled: eraser.boxes.length > 0; onClicked: eraser.save() }
            }
        }
    }
    FileDialog {
        id: pageSave
        property var file: null
        fileMode: FileDialog.SaveFile
        // Computers: the Pictures folder to start with.
        currentFolder: App.mobile ? "" : StandardPaths.writableLocation(StandardPaths.PicturesLocation)
        onAccepted: {
            const ok = App.saveFileTo(file.path, selectedFile)
            Router.toast(ok ? qsTr("Page saved") : qsTr("The page could not be saved"), ok ? "success" : "error")
        }
    }
    readonly property bool volumeKeys: App.platform === "android" && opt("readerVolumeKeys", false) === true
    readonly property var tapZoneOptions: [{ value: "sides", label: qsTr("Tap zones: left and right") }, { value: "lshape", label: qsTr("Tap zones: L shape") },
        { value: "kindle", label: qsTr("Tap zones: Kindle") }, { value: "edge", label: qsTr("Tap zones: edges") }, { value: "off", label: qsTr("Tap zones: off") }]
    readonly property var tapInvertOptions: [{ value: "none", label: qsTr("Not flipped") }, { value: "horizontal", label: qsTr("Flipped left and right") },
        { value: "vertical", label: qsTr("Flipped top and bottom") }, { value: "both", label: qsTr("Flipped both ways") }]
    onVolumeKeysChanged: App.setVolumeKeys(volumeKeys)
    property int currentPanel: 0
    property bool controlsShown: true
    // Glass on the reader (its popups' controls) shows the pages.
    readonly property Item glassBackdrop: glassPages.item

    // Auto-scroll (as in TachiyomiSY): the strip moves by itself, or the
    // pages turn every few seconds; speed 1–20. Holding the strip pauses it;
    // the end of the last chapter stops it.
    property bool autoScrolling: false
    readonly property int autoSpeed: Math.max(1, Math.min(20, Number(opt("readerAutoSpeed", 5)) || 5))
    function setAutoSpeed(v) { setOpt("readerAutoSpeed", Math.max(1, Math.min(20, v))) }
    FrameAnimation {
        running: reader.autoScrolling && !bubble.open && reader.mode === "strip" && Qt.application.state === Qt.ApplicationActive
                 && !strip.dragging && !strip.flicking && !settingsPopup.opened && !reader.magnifying && !widthTween.running
        onTriggered: {
            const end = strip.originY + strip.contentHeight - strip.height
            if (strip.contentY >= end - 1) {
                if (!reader.hasNext || !reader.continuous) reader.autoScrolling = false
                return
            }
            // The same speed on screen at any zoom.
            strip.contentY = Math.min(end, strip.contentY + reader.autoSpeed * 40 * Math.min(frameTime, 0.05) / reader.stripZoom)
        }
    }
    Timer {
        running: reader.autoScrolling && !bubble.open && reader.mode === "paged" && Qt.application.state === Qt.ApplicationActive
                 && !settingsPopup.opened && !pageView.zoomed
        interval: (22 - reader.autoSpeed) * 1000
        repeat: true
        onTriggered: {
            if (pageView.view >= pageView.views.length - 1 && !reader.hasNext) reader.autoScrolling = false
            else pageView.turn(1)
        }
    }
    property bool finished: false
    property var resumePosition: null
    // How far down the current image the reading line is (strip), 0-1.
    property real stripPartial: 0
    // The page is being put back where it was read to: not a page turn.
    property bool restoring: false
    Timer { id: restored; interval: 400; onTriggered: reader.restoring = false }

    // Drawn under the phone's status and navigation bars; the controls are
    // padded by these insets instead (see the immersive stack in Main.qml).
    readonly property bool edgeToEdge: true
    // Hidden bars wait above the top edge: never let them show outside.
    clip: true
    readonly property real insetTop: SafeArea.margins.top
    readonly property real insetBottom: SafeArea.margins.bottom
    // Phones: on full screen while the controls are hidden (Settings →
    // Reading → Hide the status bar), pages to the very top, beside a punch
    // hole too.
    readonly property bool barsHidden: App.platform === "android" && App.settings.readerHideBars !== false && !controlsShown
    onBarsHiddenChanged: App.setSystemBars(!barsHidden)

    color: "#000000"
    focus: true

    function load(i, fromEnd) {
        saveProgress(true)
        prefetchFailures = 0
        index = i
        finished = false
        currentPanel = 0
        const last = Library.progressMap(series.id)[chapters[i].key]
        // Turned back into from the next chapter's first page: its last page
        // (as far as the pages go), not where it was left.
        resumePosition = fromEnd ? { panel: 1e9, offset: 0, end: true }
                       : startAt ? startAt : last && !last.completed && last.position ? last.position : null
        startAt = null
        if (nextTask && nextTask.ok && nextTask.done && nextFor === i) task = nextTask
        else task = Comics.panels(chapters[i].url, series.id, chapters[i].key, chapters[i].title || "", chapters[i].alternates || [])
        nextTask = null
        chapterTasks = ({ [i]: task })
        stripFill()
        resetStripZoom()
        strip.contentY = strip.originY
        pageView.resetZoom()
        pageView.page = 0
        // (Its first page is not a place read to.)
        saveRest.stop()
        showControls()
        Presence.show("comic", series.title || "", chapters[i].title || "", { cover: series.cover || "", anilist: Number((series.extra || {}).anilist) || 0 })
    }
    property int nextFor: -1

    // The screen stays on while reading (a setting, on by default).
    readonly property bool keepScreenOn: App.settings.readerKeepAwake !== false && Qt.application.state === Qt.ApplicationActive
    onKeepScreenOnChanged: App.keepAwake("reader", keepScreenOn)

    // On its side while reading, however it is held. A foldable's screen
    // follows it only while folded.
    readonly property bool turns: { App.dependOn(width); return App.mobile && !App.tv && App.canTurn() }
    readonly property bool sideways: turns && opt("readerLandscape", false) === true
    readonly property bool turned: sideways && visible
    onTurnedChanged: App.setOrientation(turned ? "landscape" : "")

    Component.onCompleted: {
        if (turned) App.setOrientation("landscape")
        if (autoMode) startKind()
        load(index)
        App.keepAwake("reader", keepScreenOn)
        Activity.setMedia("comic", reader.series.id || "")
        App.setVolumeKeys(volumeKeys)
    }
    Component.onDestruction: {
        App.tidySoon()
        if (turned) App.setOrientation("")
        App.setSystemBars(true)
        App.keepAwake("reader", false)
        App.setVolumeKeys(false)
        Activity.setMedia("")
        Presence.clear()
        saveProgress(true)
    }

    onModeChanged: {
        const at = currentPanel
        resetStripZoom()
        stripFill()
        // The page being read stays in view. (Not as a chapter opens: that
        // goes to where it was left.)
        if (!afterJudging && panels.length > 0) Qt.callLater(() => keepPage(at))
    }
    function keepPage(at) {
        restoring = true
        jumpTo(at)
        currentPanel = at
        restored.restart()
    }
    Connections {
        target: reader.task
        function onFinished(result) {
            if (result?.fallback) Router.toast(qsTr("Reading a backup copy from %1").arg(result.fallback))
            // A chapter switched to in the strip is there already.
            if (reader.stripChapters[reader.index]) return
            if (reader.judging) reader.judge(() => reader.opened())
            else reader.opened()
        }
        function onFailed(error) { reader.showControls() }
    }
    // The chapter's pages are here: shown from where it was left.
    function opened() {
            reader.stripFill()
            Qt.callLater(() => {
                const at = reader.resumePosition
                if (at && (at.panel > 0 || at.offset > 0)) {
                    reader.restoring = true
                    const p = Math.min(at.panel, reader.panels.length - 1)
                    if (reader.mode === "strip") {
                        const row = reader.stripRow(p)
                        strip.positionViewAtIndex(row, ListView.Beginning)
                        // Where in that image: tall webtoon images hold a
                        // whole scene each.
                        if (at.offset > 0) {
                            reader.resumeRow = row
                            reader.resumeOffset = at.offset
                            reader.returnToPlace()
                        }
                    } else {
                        pageView.page = pageView.views[pageView.viewOf(p)][0]
                        // A wide page split in two: its second half.
                        if (at.end && pageView.split) pageView.part = 1
                    }
                    reader.currentPanel = p
                    restored.restart()
                }
            })
    }

    // ------------------------------------------------------------ progress

    property real lastSaved: 0
    property string aheadChecked: ""
    ReadingPace { id: pace }
    // Where a scroll came to rest (saved on the way at most every 1.5 s).
    Timer { id: saveRest; interval: 1600; onTriggered: if (!reader.judging) reader.saveProgress(false) }
    onStripPartialChanged: saveRest.restart()
    // Left for another app: the system may close this one without a word.
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state !== Qt.ApplicationActive) reader.saveProgress(true) }
    }
    function saveProgress(force) {
        if (!series.id || !unit.key || panels.length === 0) return
        // (On its way back to its place, it is not where reading stopped.)
        if (restoring) { if (!force) saveRest.restart(); return }
        const now = Date.now()
        if (!force && now - lastSaved < 1500) { saveRest.restart(); return }
        saveRest.stop()
        lastSaved = now
        // Read only once its end was reached (markFinished): a chapter of a
        // few tall images is otherwise "read" on its last image's first
        // screen, and Continue went on to the next chapter.
        const strip = reader.mode === "strip"
        const percent = finished ? 1 : Math.min(0.97, (currentPanel + (strip ? stripPartial : 1)) / panels.length)
        if (percent >= 0.7 && aheadChecked !== unit.key) {
            aheadChecked = unit.key
            ReadingTools.ahead(series, chapters, index)
        }
        pace.moved(unit.key, percent)
        const at = { type: reader.mode, panel: currentPanel, panels: panels.length }
        if (strip) at.offset = stripPartial
        if (pace.whole > 0) at.pace = pace.whole
        if (force || finished) Library.recordProgress(series, unit, at, percent, finished)
        else Library.keepPlace(series, unit, at, percent)
    }

    onCurrentPanelChanged: {
        // E-ink: a black frame between pages clears the last one's ghost.
        if (Theme.eink && mode === "paged" && App.settings.einkFlash !== false) einkFlash.start()
        saveProgress(false)
        if (panels.length > 0 && currentPanel >= panels.length * 0.7) prefetchNext()
    }

    function prefetchNext() {
        if (!hasNext || nextFor === index + 1) return
        nextFor = index + 1
        const chapter = chapters[index + 1]
        nextTask = Comics.panels(chapter.url, series.id, chapter.key, chapter.title || "", chapter.alternates || [])
        chapterTasks = Object.assign({}, chapterTasks, { [index + 1]: nextTask })
    }
    Connections {
        target: reader.nextTask
        function onFinished(result) {
            reader.prefetchFailures = 0
            if (reader.preloadProfile !== "low") Comics.prefetch(result.panels, result.referer, reader.aheadPages * 2)
            // Only after the chapter it follows (not after one jumped away from).
            if (reader.continuous && reader.stripChapters[reader.nextFor - 1]) reader.stripAppend(reader.nextFor, result)
        }
        // A moment offline or a site's hiccup: asked again a few times, so
        // the strip still runs on (the card at its end offers it by hand).
        function onFailed(error) {
            if (reader.nextFor !== reader.index + 1 || reader.prefetchFailures >= 5) return
            reader.prefetchFailures += 1
            reader.nextFor = -1
            prefetchRetry.interval = 2000 * reader.prefetchFailures
            prefetchRetry.restart()
        }
    }
    property int prefetchFailures: 0
    Timer {
        id: prefetchRetry
        onTriggered: if (reader.panels.length > 0 && reader.currentPanel >= reader.panels.length * 0.7) reader.prefetchNext()
    }

    function markFinished() {
        if (finished) return
        finished = true
        saveProgress(true)
    }

    // ------------------------------------------------------------ controls

    // This chapter's page reactions (PageReactions below).
    readonly property var pageReactions: reactions
    function showControls() {
        controlsShown = true
        hideTimer.restart()
    }
    function toggleControls() {
        if (controlsShown) controlsShown = false
        else showControls()
    }
    Timer {
        id: hideTimer
        interval: 2600
        onTriggered: {
            // Stay up while the pointer rests on the controls, a popup is
            // open, or there are no pages yet (loading, or an error to act on).
            if (settingsPopup.opened || chapterPopup.opened || comments.opened || reactPopup.opened || translatePopup.opened || topHover.hovered || dock.hovered
                || reader.panels.length === 0 || (Router.shell && Router.shell.onControl(reader)))
                restart()
            else
                reader.controlsShown = false
        }
    }

    // Where a tap lands: "prev", "next" or "menu". Zones are laid out for
    // left-to-right reading and mirrored for right to left; the invert
    // setting flips them on top of that.
    readonly property var tapLayouts: ({
        sides:  ["prev", "menu", "next", "prev", "menu", "next", "prev", "menu", "next"],
        lshape: ["prev", "prev", "prev", "prev", "menu", "next", "next", "next", "next"],
        kindle: ["menu", "menu", "menu", "prev", "next", "next", "prev", "next", "next"],
        edge:   ["next", "menu", "next", "next", "menu", "next", "next", "prev", "next"],
        off:    ["menu", "menu", "menu", "menu", "menu", "menu", "menu", "menu", "menu"]
    })
    function tapZone(x, y, w, h) {
        const flipX = tapInvert === "horizontal" || tapInvert === "both"
        if (flipX !== (mode === "paged" && direction === "rtl")) x = w - x
        if (tapInvert === "vertical" || tapInvert === "both") y = h - y
        const c = Math.max(0, Math.min(2, Math.floor(x * 3 / w)))
        const r = Math.max(0, Math.min(2, Math.floor(y * 3 / h)))
        return (tapLayouts[tapZones] || tapLayouts.sides)[r * 3 + c]
    }
    function act(action) {
        if (bubble.open) return bubble.close()
        if (action === "menu") {
            toggleControls()
            return
        }
        const step = action === "next" ? 1 : -1
        if (mode === "paged") pageView.turn(step)
        else scrollBy(step * height * 0.85)
    }
    Connections {
        target: App
        function onVolumeKey(down) { reader.act(down ? "next" : "prev") }
    }

    function scrollBy(delta) {
        if (mode === "strip") {
            resumeRow = -1
            stripWheel.scrollTo(stripWheel.ease.running ? stripWheel.target + delta : strip.contentY + delta)
        } else {
            pageView.turn(delta > 0 ? 1 : -1)
        }
    }

    function exit() {
        saveProgress(true)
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

    // Scrolling keys come from Settings → Keyboard too, but only count
    // while the reader has focus (not in its chapter list, say).
    Keys.onPressed: (event) => {
        if (Router.shell && Router.shell.readerKey(event, reader, () => reader.showControls())) event.accepted = true
        else if (event.key === Qt.Key_Escape) { if (!handleBack()) exit() }
        else if (Keymap.matches("reader.down", event, keyProfile)) scrollBy(height * 0.18)
        else if (Keymap.matches("reader.up", event, keyProfile)) scrollBy(-height * 0.18)
        else if (Keymap.matches("reader.pageDown", event, keyProfile)) scrollBy(height * 0.85)
        else if (Keymap.matches("reader.pageUp", event, keyProfile)) scrollBy(-height * 0.85)
        else if (event.key === Qt.Key_Right) mode === "paged" ? pageView.turn(direction === "rtl" ? -1 : 1) : (hasNext && load(index + 1))
        else if (event.key === Qt.Key_Left) mode === "paged" ? pageView.turn(direction === "rtl" ? 1 : -1) : (hasPrev && load(index - 1))
        else return
        event.accepted = true
    }

    // The rest come from Settings → Keyboard (see Keymap).
    Shortcut { sequences: Keymap.sequences("reader.next", reader.keyProfile); enabled: reader.keysHere; onActivated: if (reader.hasNext) reader.load(reader.index + 1) }
    Shortcut { sequences: Keymap.sequences("reader.prev", reader.keyProfile); enabled: reader.keysHere; onActivated: if (reader.hasPrev) reader.load(reader.index - 1) }
    Shortcut {
        sequences: Keymap.sequences("reader.first", reader.keyProfile)
        enabled: reader.keysHere
        onActivated: reader.mode === "strip" ? strip.positionViewAtBeginning() : (pageView.page = 0)
    }
    Shortcut {
        sequences: Keymap.sequences("reader.last", reader.keyProfile)
        enabled: reader.keysHere
        onActivated: reader.mode === "strip" ? strip.positionViewAtEnd() : (pageView.page = pageView.views[pageView.views.length - 1][0])
    }
    Shortcut {
        sequences: Keymap.sequences("reader.fullscreen", reader.keyProfile)
        enabled: reader.keysHere
        onActivated: fullScreen.toggle()
    }
    ReaderWindow { id: fullScreen }
    Shortcut { sequences: Keymap.sequences("reader.mode", reader.keyProfile); enabled: reader.keysHere; onActivated: reader.setMode(reader.mode === "strip" ? "paged" : "strip") }
    Shortcut { sequences: Keymap.sequences("reader.wider", reader.keyProfile); enabled: reader.keysHere && reader.mode === "strip"; onActivated: reader.resizeStrip(Math.max(10, reader.effectivePercent + 5)) }
    Shortcut { sequences: Keymap.sequences("reader.narrower", reader.keyProfile); enabled: reader.keysHere && reader.mode === "strip"; onActivated: reader.resizeStrip(Math.max(10, reader.effectivePercent - 5)) }

    Shortcut { sequences: Keymap.sequences("reader.auto", reader.keyProfile); enabled: reader.keysHere; onActivated: reader.autoScrolling = !reader.autoScrolling }
    Shortcut { sequences: Keymap.sequences("reader.guided", reader.keyProfile); enabled: reader.keysHere && reader.mode === "paged"; onActivated: reader.setOpt("readerGuided", !reader.guided) }
    Shortcut { sequences: Keymap.sequences("reader.lens", reader.keyProfile); enabled: reader.keysHere && !App.mobile; onActivated: reader.lensOn = !reader.lensOn }

    // Computers: a lens under the mouse (L, or the reader's settings),
    // twice as large, for small lettering and margin notes.
    property bool lensOn: App.settings.readerLens === true
    onLensOnChanged: App.setSetting("readerLens", lensOn)
    HoverHandler {
        id: lensHover
        enabled: reader.lensOn && !App.mobile
    }
    Rectangle {
        id: lens
        z: 2
        readonly property real size: 260
        readonly property Item view: reader.mode === "strip" ? strip : pageView
        // SCANCORE_START {"lensAt": [x, y]} holds it there (tests).
        readonly property point at: App.startAction.lensAt ? Qt.point(App.startAction.lensAt[0], App.startAction.lensAt[1])
                                                           : lensHover.point.position
        visible: reader.lensOn && (lensHover.hovered || !!App.startAction.lensAt) && !reader.controlsShown
        width: size
        height: size
        radius: size / 2
        x: at.x - size / 2
        y: at.y - size / 2
        color: "black"
        border.width: 2
        border.color: Qt.rgba(1, 1, 1, 0.7)
        // The page under the mouse, half the lens wide, drawn at twice that.
        ShaderEffectSource {
            id: lensImage
            anchors.fill: parent
            anchors.margins: 2
            visible: false
            sourceItem: lens.visible ? lens.view : null
            live: true
            hideSource: false
            // Drawn at the lens's own size, so the page's shader enlarges it
            // (sharper than stretching a small copy).
            textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
            sourceRect: {
                const p = lens.view.mapFromItem(reader, lens.at.x, lens.at.y)
                return Qt.rect(p.x - lens.size / 4, p.y - lens.size / 4, lens.size / 2, lens.size / 2)
            }
        }
        // Round, with soft edges: the covers' shader cuts the circle.
        ShaderEffect {
            anchors.fill: lensImage
            property variant source: lensImage
            property size size: Qt.size(width, height)
            property size crop: Qt.size(1, 1)
            property real radius: width / 2
            property real zoom: 1
            property vector4d square: Qt.vector4d(0, 0, 0, 0)
            property real eye: 0.5
            property real melt: 0
            fragmentShader: "qrc:/shaders/cover.frag.qsb"
        }
    }

    // ------------------------------------------------------------ strip

    ListView {
        id: strip
        // Smaller by the zoom, scaled back up to fill the reader (stripZoom).
        // Zoomed out: as wide as ever and taller by the zoom, so scaled down
        // it shows more of the strip, in the middle of the screen.
        width: reader.width / Math.max(1, reader.stripZoom)
        height: reader.height / reader.stripZoom
        x: reader.stripZoom < 1 ? reader.width * (1 - reader.stripZoom) / 2 : 0
        contentWidth: reader.width
        flickableDirection: reader.stripZoomed ? Flickable.HorizontalAndVerticalFlick : Flickable.VerticalFlick
        visible: reader.mode === "strip"
        interactive: !reader.magnifying && !stripPinch.active
        enabled: !reader.barHeld
        transform: [
            Scale {
                xScale: reader.stripZoom
                yScale: reader.stripZoom
            },
            // Below the fit, while pinching (stripZoom is 1 then).
            Scale {
                origin.x: reader.stripUnderAt.x
                origin.y: reader.stripUnderAt.y
                xScale: reader.stripUnder
                yScale: reader.stripUnder
            },
            Scale {
                origin.x: reader.magnifyAt.x
                origin.y: reader.magnifyAt.y
                xScale: reader.magnifying ? 2 : 1
                yScale: xScale
                Behavior on xScale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
            }
        ]
        model: stripModel
        // No current row: the list would keep the first page for good, and
        // move the strip twice for it when it loads (see HeldRow).
        currentIndex: -1
        cacheBuffer: reader.preloadProfile === "low" ? Math.round(height * 0.75) : Math.max(2400, height * reader.aheadPages)
        boundsBehavior: Flickable.StopAtBounds
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        // Swipes in a row go no faster (Touch.cpp): right for a long list, not
        // for pages being read (#68: past a page, or a whole chapter).
        readonly property bool flingsAddUp: false
        spacing: reader.gap
        reuseItems: false

        // A tap waiting on a second (see tapWait) is not one once it scrolls.
        onMovementStarted: {
            reader.cancelTap()
            reader.resumeRow = -1
        }
        onContentYChanged: {
            pageText.moved()
            if (!stripSettled.running) stripSettled.start()
            const i = indexAt(width / 2, contentY + height * 0.35)
            const row = i >= 0 ? stripModel.get(i) : null
            if (row && row.panel >= 0) {
                const item = itemAtIndex(i)
                reader.stripPartial = item && item.height > 0 ? Math.max(0, Math.min(1, (contentY + height * 0.35 - item.y) / item.height)) : 0
                if (row.chapter !== reader.index) reader.stripSwitch(row.chapter, row.panel)
                else reader.currentPanel = row.panel
            }
            // The end reached by scrolling (or auto-scroll), not the strip
            // being short while its pages load or put back where it was.
            if (atYEnd && reader.panels.length > 0 && reader.currentPanel >= reader.panels.length - 1
                && (moving || stripWheel.ease.running || reader.autoScrolling) && !reader.restoring)
                reader.markFinished()
            if (moving || stripWheel.ease.running) reader.controlsShown = false
        }

        // Wheel, touchpad and keys (scrollBy) share one eased scroll.
        WheelScroll {
            id: stripWheel
            wheelStep: 180
        }
        Connections {
            target: stripWheel
            function onWheel() { reader.resumeRow = -1 }
        }

        // Phone: a tap toggles the controls; on desktop single clicks are left
        // alone and a double click does. On the list itself, which takes
        // touches before anything behind it.
        TapHandler {
            onSingleTapped: (point) => {
                if (reader.barHeld || App.severalFingers) return
                if (pageText.opened) { pageText.tap(point.scenePosition.x, point.scenePosition.y); return }
                let run = null
                if (reader.stripTaps) {
                    const p = reader.mapFromItem(null, point.scenePosition.x, point.scenePosition.y)
                    const zone = reader.tapZone(p.x, p.y, reader.width, reader.height)
                    run = () => reader.act(zone)
                } else if (App.mobile) {
                    run = () => reader.toggleControls()
                }
                if (!run) return
                if (App.mobile && reader.doubleTapZoom) reader.afterDoubleTap(run)
                else run()
            }
            onDoubleTapped: (point) => {
                reader.cancelTap()
                if (App.severalFingers) return
                if (App.mobile && reader.doubleTapZoom) {
                    const p = strip.mapFromItem(null, point.scenePosition.x, point.scenePosition.y)
                    if (reader.stripZoomed) reader.toggleStripZoom(p.x, p.y)
                    else reader.bubbleAt(strip, p.x, p.y, () => reader.toggleStripZoom(p.x, p.y))
                } else if (!App.mobile) {
                    reader.toggleControls()
                }
            }
            onLongPressed: {
                if (reader.barHeld || App.severalFingers) return
                if (pageText.opened) { pageText.tap(point.scenePosition.x, point.scenePosition.y); return }
                const p = reader.plainPoint(strip, point.scenePosition.x, point.scenePosition.y)
                if (reader.longPressZoom && !reader.stripZoomed) reader.bubbleAt(strip, p.x, p.y, () => { if (stripFinger.active) reader.startMagnifier(strip, p.x, p.y) })
                else reader.pageMenu(strip, p.x, p.y, reader.pageUnder(strip, p.x, p.y))
            }
        }
        // Right click: this page's menu (mice only; touch taps also fire a
        // right-button handler).
        TapHandler {
            acceptedButtons: Qt.RightButton
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onTapped: (point) => {
                const p = reader.plainPoint(strip, point.scenePosition.x, point.scenePosition.y)
                reader.pageMenu(strip, p.x, p.y, reader.pageUnder(strip, p.x, p.y))
            }
        }
        // Follows the finger while magnifying, and lets go with it.
        PointHandler {
            id: stripFinger
            onPointChanged: {
                if (!reader.magnifying) return
                const p = reader.plainPoint(strip, point.scenePosition.x, point.scenePosition.y)
                reader.moveMagnifier(p.x, p.y)
            }
            onActiveChanged: if (!active) reader.magnifying = false
        }

        // Two fingers (or a touchpad's pinch): zoom about them.
        FingerZoom {
            id: stripPinch
            grabPermissions: PointerHandler.CanTakeOverFromAnything
            property real startZoom: 1
            property point at
            onActiveChanged: {
                if (active) {
                    stripZoomAnim.stop()
                    stripUnderBack.stop()
                    startZoom = reader.stripUnder < 1 ? reader.unrubber(reader.stripUnder) : reader.stripZoom
                    reader.controlsShown = false
                } else if (reader.stripUnder < 1) {
                    stripUnderBack.start()
                } else if (reader.stripZoom !== 1 && reader.stripZoom < reader.fitSnap && reader.stripZoom > reader.fitSnapUnder) {
                    reader.animateStripZoom(at.x, at.y, 1)
                }
            }
            onActiveScaleChanged: if (active) {
                const p = strip.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y)
                at = p
                const t = startZoom * activeScale
                reader.zoomStrip(p.x, p.y, t)
                if (reader.stripZoomOut) return
                // Zoom-out off: below the fit stripZoom is 1, so the reader's
                // own point is the strip's (and does not move with this scale).
                if (reader.stripUnder >= 1) reader.stripUnderAt = reader.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y)
                reader.stripUnder = Math.min(1, reader.rubber(t))
            }
        }

        // Ctrl+wheel: the strip's width, and once it fills the window, zoom
        // (out of a zoom first, then narrower).
        WheelHandler {
            id: stripCtrlWheel
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            acceptedModifiers: Qt.ControlModifier
            onWheel: (event) => {
                const wider = event.angleDelta.y > 0
                if (reader.stripZoomed || (wider && reader.targetWidth >= reader.width)) {
                    const p = strip.mapFromItem(null, stripCtrlWheel.point.scenePosition.x, stripCtrlWheel.point.scenePosition.y)
                    const base = stripZoomAnim.running ? stripZoomAnim.to : reader.stripZoom
                    reader.animateStripZoom(p.x, p.y, Math.min(4, Math.max(1, base * (wider ? 1.15 : 1 / 1.15))))
                } else {
                    reader.resizeStrip(Math.max(10, reader.effectivePercent + (wider ? 5 : -5)))
                }
            }
        }

        delegate: Item {
            id: panelItem
            required property int index
            required property int chapter
            required property int panel
            required property real ratio
            readonly property var source: reader.stripChapters[chapter] || null
            readonly property var modelData: source && panel >= 0 ? source.panels[panel] || ({}) : ({})
            readonly property bool line: panel < 0
            readonly property alias pageImage: image
            // Hidden (PageFilter) unless asked to show it here.
            property bool revealed: false
            readonly property bool folded: image.hidden && !revealed
            width: reader.width
            height: line ? 140
                : folded ? 52
                : image.status === PanelImage.Ready && image.sourceWidth > 0
                ? reader.stripWidth * image.sourceHeight / image.sourceWidth
                : reader.stripWidth * (ratio > 0 ? ratio : reader.pageGuess)
            HeldRow { target: panelItem; list: strip; index: panelItem.index }
            onHeightChanged: if (index === reader.resumeRow) Qt.callLater(reader.returnToPlace)
            function onScreen() { return y < strip.contentY + strip.height && y + height > strip.contentY }

            // Between two chapters of the strip.
            Column {
                visible: panelItem.line
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, 420)
                spacing: 6
                Rectangle { width: parent.width; height: 1; color: "#3f3f46" }
                Item { width: 1; height: 10 }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("Finished: ") + Router.unitText((reader.chapters[panelItem.chapter - 1] || {}).title)
                    elide: Text.ElideRight
                    color: "#9a9aa2"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("Next: ") + Router.unitText((reader.chapters[panelItem.chapter] || {}).title)
                    elide: Text.ElideRight
                    color: "#e4e4e7"
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textLg
                    font.weight: Font.DemiBold
                }
            }

            PanelImage {
                id: image
                anchors.horizontalCenter: parent.horizontalCenter
                width: reader.stripWidth
                height: parent.height
                source: panelItem.line ? "" : panelItem.modelData.url || ""
                referer: panelItem.source ? panelItem.source.referer : reader.referer
                visible: !panelItem.line && !panelItem.folded
                filter: reader.imageFilter
                sharpen: reader.sharpen
                // Decoded sharper for a zoom.
                zoom: bubble.open && reader.liftedFrom === image ? Math.max(reader.stripZoom, bubble.factor) : reader.stripZoom
                maxDecodeWidth: 2400
                // Ready off screen: there at once. Loading in view: a short
                // fade from the spinner.
                opacity: 0
                onStatusChanged: {
                    if (status !== PanelImage.Ready) {
                        fadeIn.stop()
                        opacity = 0
                        return
                    }
                    if (sourceWidth > 0 && panelItem.ratio <= 0) {
                        reader.learnPage(sourceHeight / sourceWidth)
                        stripModel.setProperty(panelItem.index, "ratio", sourceHeight / sourceWidth)
                    }
                    if (panelItem.onScreen()) fadeIn.restart()
                    else opacity = 1
                }
                NumberAnimation { id: fadeIn; target: image; property: "opacity"; to: 1; duration: Motion.fast }
            }
            TranslationLayer {
                anchors.fill: image
                visible: translating && !pageText.opened
                translating: reader.translating
                url: panelItem.line ? "" : panelItem.modelData.url || ""
                referer: panelItem.source ? panelItem.source.referer : reader.referer
                from: reader.translateFrom
                context: panelItem.source && !panelItem.line ? reader.translateContext(panelItem.source.panels, panelItem.panel, panelItem.chapter) : ({})
            }
            HiddenPicture {
                anchors.centerIn: parent
                visible: panelItem.folded
                onShow: panelItem.revealed = true
            }
            Column {
                anchors.centerIn: parent
                spacing: 10
                visible: !panelItem.line && image.status !== PanelImage.Ready
                Spinner {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: image.status === PanelImage.Loading
                    color: "#7a7a80"
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: image.status === PanelImage.Error
                    text: reader.pageFailure(panelItem.panel + 1, image.errorString)
                    color: "#a0a0a8"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                }
                ScButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: image.status === PanelImage.Error
                    text: qsTr("Retry")
                    compact: true
                    onClicked: image.reload()
                }
            }
        }

        footer: Item {
            width: reader.width
            height: Math.max(320, reader.height * 0.6)
            visible: reader.panels.length > 0
            NextChapterCard {
                anchors.centerIn: parent
                host: reader
            }
        }
    }

    // The strip's scroll bar, placed by page (the row on screen and how far
    // through it) rather than by the list's height, which ListView guesses
    // from the pages made so far and which jumps as pages of other heights
    // load. Drag it to go to a page: with a finger once it has rested on
    // the bar itself (HoldSlide), as swipes start along this edge too.
    readonly property bool barHeld: stripHold.held || railBar.held
    Item {
        id: stripBar
        readonly property int rows: stripModel.count
        readonly property real progress: {
            if (rows < 2) return 0
            const y = strip.contentY + 1
            const row = strip.indexAt(strip.width / 2, y)
            const item = row >= 0 ? strip.itemAtIndex(row) : null
            const within = item ? Math.min(1, Math.max(0, (y - item.y) / Math.max(1, item.height))) : 0
            return row < 0 ? (strip.atYEnd ? 1 : 0) : Math.min(1, (row + within) / rows)
        }
        // (Long enough after a swipe for a finger to find it.)
        Timer { id: stripRest; interval: 1200 }
        Connections { target: strip; enabled: App.mobile; function onMovementEnded() { stripRest.restart() } }
        readonly property bool shown: drag.pressed || drag.containsMouse || stripHold.touching || stripRest.running || reader.controlsShown || strip.moving || stripWheel.ease.running
        visible: reader.mode === "strip" && rows > 1 && App.settings.readerStripBar !== false
        // The reader's edge: the strip itself is smaller by its zoom.
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: 16
        Rectangle {
            id: stripThumb
            readonly property real length: Math.max(32, stripBar.height * Math.min(0.5, 2 / Math.max(1, stripBar.rows)))
            anchors.right: parent.right
            anchors.rightMargin: 2
            width: drag.pressed || drag.containsMouse || stripHold.held ? 10 : 6
            height: length
            y: (stripBar.height - length) * stripBar.progress
            radius: width / 2
            color: drag.pressed || stripHold.held ? Theme.textMuted : Theme.alpha(Theme.text, drag.containsMouse ? 0.35 : 0.2)
            opacity: stripBar.shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.slow } }
            Behavior on width { NumberAnimation { duration: Motion.fast } }
        }
        MouseArea {
            id: drag
            anchors.fill: parent
            enabled: stripBar.shown
            hoverEnabled: true
            preventStealing: true
            function go(y) { goTo(Math.max(0, Math.min(stripBar.rows - 1, Math.floor(y / Math.max(1, height) * stripBar.rows)))) }
            function goTo(row) {
                reader.resumeRow = -1
                strip.positionViewAtIndex(row, ListView.Beginning)
            }
            onPressed: (mouse) => {
                if (mouse.source === Qt.MouseEventNotSynthesized) go(mouse.y)
                else mouse.accepted = false
            }
            onPositionChanged: (mouse) => { if (pressed) go(mouse.y) }
        }
        HoldSlide {
            id: stripHold
            enabled: stripBar.shown && stripBar.visible
            anchors.right: parent.right
            width: 28
            y: stripThumb.y - 8
            height: stripThumb.length + 16
            // From where it is: taking hold moves nothing yet.
            property real start: 0
            property int from: 0
            onGrabbed: (x, y) => {
                start = mapToItem(stripBar, 0, y).y
                from = at = Math.min(stripBar.rows - 1, Math.floor(stripBar.progress * stripBar.rows))
            }
            onSlid: (x, y) => {
                const by = (mapToItem(stripBar, 0, y).y - start) / Math.max(1, stripBar.height - stripThumb.length) * stripBar.rows
                const row = Math.max(0, Math.min(stripBar.rows - 1, Math.round(from + by)))
                if (row !== at) { at = row; drag.goTo(row) }
            }
            property int at: 0
        }
    }

    // ------------------------------------------------------------ paged

    // The page in view, the next one ready beside it and the one before: a
    // turn slides them along, with the finger or by itself.
    Item {
        id: pageView
        transform: Scale {
            origin.x: reader.magnifyAt.x
            origin.y: reader.magnifyAt.y
            xScale: reader.magnifying ? 2 : 1
            yScale: xScale
            Behavior on xScale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
        }
        anchors.fill: parent
        // (Beside another reader, or a cutout, the pages next to this one
        // would show there.)
        clip: reader.width < (reader.Window.window?.width ?? 0) - 1
        visible: reader.mode === "paged"
        enabled: !reader.barHeld
        // The first page of the pages shown.
        property int page: 0
        property int direction: 1
        readonly property bool rtl: reader.direction === "rtl"

        // Two pages side by side in a wide window, when chosen: the first
        // alone (as a cover is; not where the pairs then come out wrong),
        // then pairs, and a landscape page (already a spread) alone.
        // (An unfolded phone is nearly square, some a little higher than wide.)
        readonly property bool twoUp: reader.opt("readerSpread", "single") === "double" && width > height * (App.mobile && Theme.pairs ? 0.8 : 1.15) && !reader.guided
        readonly property bool firstAlone: reader.opt("readerFirstAlone", true) !== false
        onFirstAloneChanged: if (twoUp) { page = views[viewOf(page)][0]; startOver() }
        // Pages found to be landscape once loaded (many sources give no
        // sizes up front); the pages ahead load early, so this is usually
        // known before they are shown.
        property var widePages: ({})
        function noteShape(i, w, h) {
            if (i < 0 || w <= 0 || h <= 0) return
            const wide = w > h * 1.1
            if (!!widePages[i] === wide) return
            const next = Object.assign({}, widePages)
            next[i] = wide
            widePages = next
            readyAhead.restart()
        }
        Connections {
            target: reader
            function onPanelsChanged() {
                pageView.widePages = {}
                pageView.startOver()
            }
        }
        function isWide(i) {
            if (widePages[i] !== undefined) return widePages[i]
            const p = reader.panels[i]
            return !!p && p.width > 0 && p.height > 0 && p.width > p.height * 1.1
        }
        readonly property var views: {
            const out = []
            const n = reader.panels.length
            const wide = (i) => isWide(i)
            let i = 0
            while (i < n) {
                if (twoUp && (i > 0 || !firstAlone) && i + 1 < n && !wide(i) && !wide(i + 1)) {
                    out.push([i, i + 1])
                    i += 2
                } else {
                    out.push([i])
                    i += 1
                }
            }
            return out.length ? out : [[0]]
        }
        function viewOf(p) {
            for (let v = 0; v < views.length; ++v)
                if (views[v].indexOf(p) >= 0) return v
            return 0
        }
        readonly property int view: viewOf(page)
        readonly property var shown: views[view] || [page]
        // A wide page split in two: which half is showing (0 the first in
        // reading order).
        property int part: 0
        function splits(v) { return reader.splitWide && !twoUp && !!views[v] && views[v].length === 1 && isWide(views[v][0]) }
        readonly property bool split: splits(view)
        // Turning to one or two pages keeps the same first page in view.
        onTwoUpChanged: page = views[viewOf(page)][0]

        // ---- the three leaves, and where they are
        ComicLeaf { id: leafA; comic: reader; pager: pageView; place: 0; Component.onCompleted: page = pageView.page }
        ComicLeaf { id: leafB; comic: reader; pager: pageView }
        ComicLeaf { id: leafC; comic: reader; pager: pageView }
        readonly property var leaves: [leafA, leafB, leafC]
        property ComicLeaf front: leafA
        readonly property PanelImage pageImage: front.first
        readonly property PanelImage secondImage: front.second
        readonly property Item zoomLayer: front.zoomLayer
        readonly property bool frontReady: front.ready
        onFrontReadyChanged: { comeIn(); readyAhead.restart() }
        // From one page to the next, and which way they go (-1: right to left).
        readonly property real stride: width + 16
        readonly property int onward: rtl ? -1 : 1
        // How far the page in view is from its place: 0 at rest.
        property real slide: 0
        // On a wide window a page has far to slide: turned by a key or a tap
        // it comes in over the last one instead, as a page jumped to does.
        readonly property bool roomy: width > 900
        property bool turning: false
        property bool swiping: false

        // What lies a step on: null at the chapter's ends.
        function beside(step) {
            if (split && (step > 0 ? part === 0 : part === 1)) return { page: page, part: step > 0 ? 1 : 0 }
            const v = view + step
            if (v < 0 || v >= views.length) return null
            return { page: views[v][0], part: step < 0 && splits(v) ? 1 : 0 }
        }
        // The leaf for it: the one that has it, else the one farthest off.
        function leafFor(to) {
            const has = leaves.find(l => l !== front && l.page === to.page && (l.part === to.part || !l.split))
            if (has) return has
            const free = leaves.filter(l => l !== front).sort((a, b) => Math.abs(b.place) - Math.abs(a.place))[0]
            free.fit()
            free.page = to.page
            free.part = to.part
            return free
        }
        function put(leaf, place) { if (leaf && leaf !== front) leaf.place = place }
        function drop(leaf) {
            leaf.place = leaf.nowhere
            leaf.page = -1
            leaf.fit()
        }
        // Another chapter's pages.
        function startOver() {
            calm()
            slideAnim.stop()
            slide = 0
            for (const l of leaves) if (l !== front) drop(l)
            front.page = page
            front.part = part
        }

        // ---- a page coming in over the one before it
        property ComicLeaf under: null
        property int underGoes: 0
        property bool due: false
        Timer { id: overWait; interval: 400; onTriggered: pageView.comeIn(true) }
        // Once its picture is there, or has been waited for.
        function comeIn(waited) {
            if (!due || !(front.ready || waited)) return
            due = false
            overWait.stop()
            overAnim.restart()
        }
        function comeOver(old, step) {
            slide = 0
            under = old
            underGoes = step ? -step : old.nowhere
            old.place = 0
            front.opacity = 0
            front.nudge = step && !Motion.reduced ? 36 * step * onward : 0
            due = true
            overWait.restart()
            comeIn()
        }
        ParallelAnimation {
            id: overAnim
            NumberAnimation { target: pageView.front; property: "opacity"; to: 1; duration: Motion.ms(170); easing.type: Easing.OutQuad }
            NumberAnimation { target: pageView.front; property: "nudge"; to: 0; duration: Motion.ms(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
            SequentialAnimation {
                PauseAnimation { duration: Motion.ms(110) }
                NumberAnimation { target: pageView.under; property: "opacity"; to: 0; duration: Motion.ms(130) }
            }
            onFinished: { pageView.calm(); pageView.rest() }
        }
        // Ends it where it was going.
        function calm() {
            overAnim.stop()
            overWait.stop()
            due = false
            front.opacity = 1
            front.nudge = 0
            if (!under) return
            under.opacity = 1
            if (under !== front) under.place = underGoes
            under = null
        }

        // ---- a page sliding in
        NumberAnimation { id: slideAnim; target: pageView; property: "slide"; to: 0; easing.type: Easing.OutCubic; onFinished: pageView.rest() }
        // `speed` (pixels a second): a flick's, which it goes on with.
        function settle(speed) {
            const far = Math.abs(slide)
            if (far < 0.5 || Theme.eink) { slideAnim.stop(); slide = 0; rest(); return }
            const time = Motion.ms(300) * Math.sqrt(Math.min(1, far / stride))
            slideAnim.duration = Math.max(110, speed ? Math.min(time, 3000 * far / Math.abs(speed)) : time)
            slideAnim.restart()
        }
        function rest() {
            for (const l of leaves) if (l !== front) l.fit()
            readyAhead.restart()
        }
        // The next page the way it is read, made ready; the one before kept.
        Timer { id: readyAhead; interval: 90; onTriggered: pageView.prepare() }
        function prepare() {
            if (reader.mode !== "paged" || !reader.panels.length || !front.ready || slideAnim.running || under || swipe.active || slide !== 0) return
            const way = direction < 0 ? -1 : 1, next = beside(way), back = beside(-way)
            const has = (l, to) => !!to && l.page === to.page && (l.part === to.part || !l.split)
            const kept = leaves.find(l => l !== front && has(l, back)) || null
            for (const l of leaves) if (l !== front && l !== kept && !has(l, next)) drop(l)
            put(kept, -way)
            if (next && reader.preloadProfile !== "low") put(leafFor(next), way)
        }

        // ---- with the finger
        property real heldAt: 0
        property real lead: NaN
        function hold() {
            slideAnim.stop()
            calm()
            heldAt = slide
            lead = NaN
        }
        function stepOf(at) { return (at < 0) === !rtl ? 1 : -1 }
        // The next panel of the page in view comes first (panel by panel).
        function panelsLeft(step) {
            return guiding && guidedPanels.length > 1 && panelAt + step >= 0 && panelAt + step < guidedPanels.length
        }
        function dragTo(dx) {
            if (Theme.eink) return
            // (Less the few pixels it took to tell it was a swipe.)
            if (isNaN(lead)) lead = dx
            const at = heldAt + dx - lead, step = stepOf(at)
            const to = at === 0 || panelsLeft(step) ? null : beside(step)
            if (to) put(leafFor(to), step)
            // Nothing there: it gives a little.
            slide = to ? at : at * 0.3
        }
        // A quick flick turns the page however short it is (as Android's
        // pagers do); a slow drag needs to go further.
        function letGo(dx, speed, lifted) {
            const at = heldAt + dx
            const flung = Math.abs(speed) > 400 && Math.abs(dx) > 12 && (speed < 0) === (dx < 0)
            const back = Math.abs(speed) > 250 && (speed < 0) !== (dx < 0)
            if (lifted && !back && at !== 0 && (flung || Math.abs(at) > Math.min(110, width * 0.2))) {
                swiping = true
                turn(stepOf(flung ? dx : at), speed)
                swiping = false
            }
            if (!slideAnim.running) settle(0)
        }

        // ---- panel by panel: the page's panels (PanelImage.panels, once it
        // has loaded), the one in view, and whether the zoom is on it (a
        // pinch or a double tap leaves it; the next turn comes back).
        readonly property var guidedPanels: reader.guided && pageImage.status === PanelImage.Ready ? pageImage.panels : []
        property int panelAt: 0
        property bool guiding: false
        // Where a page comes in: its first panel, or its last going back.
        property bool enterAtEnd: false
        property string guidedFor: ""
        readonly property string guideKey: pageImage.source + "|" + front.half
        function focusPanel(animated) {
            const r = guidedPanels[panelAt]
            if (!r) return
            const pw = r.width * pageImage.width
            const ph = r.height * pageImage.height
            const px = pageImage.x + r.x * pageImage.width
            const py = pageImage.y + r.y * pageImage.height
            const z = Math.max(1, Math.min(6, Math.min(width / pw, height / ph) * 0.96))
            zoomAnim.stop()
            zoomAnim.toScale = z
            zoomAnim.toX = width / 2 - (px + pw / 2) * z
            zoomAnim.toY = height / 2 - (py + ph / 2) * z
            guiding = true
            if (animated && !Motion.reduced) {
                zoomAnim.restart()
            } else {
                zoomLayer.scale = zoomAnim.toScale
                zoomLayer.x = zoomAnim.toX
                zoomLayer.y = zoomAnim.toY
            }
        }
        onGuidedPanelsChanged: {
            if (guidedPanels.length < 2 || guidedFor === guideKey) return
            guidedFor = guideKey
            panelAt = enterAtEnd ? guidedPanels.length - 1 : 0
            focusPanel(false)
        }
        Connections {
            target: reader
            function onGuidedChanged() {
                pageView.guidedFor = ""
                pageView.enterAtEnd = false
                if (!reader.guided) pageView.resetZoom()
            }
        }
        onWidthChanged: if (guiding) Qt.callLater(focusPanel, false)
        onHeightChanged: if (guiding) Qt.callLater(focusPanel, false)

        function turn(step, speed) {
            // (Panels for the page in view only, not the one before it.)
            if (guidedPanels.length > 1 && guidedFor === guideKey) {
                // Zoomed by hand, or the whole page: back to the panel first.
                if (!guiding) {
                    focusPanel(true)
                    return
                }
                if (panelsLeft(step)) {
                    direction = step
                    panelAt += step
                    focusPanel(true)
                    return
                }
            }
            enterAtEnd = step < 0
            const to = beside(step)
            if (!to) {
                if (step < 0) {
                    if (reader.hasPrev) reader.load(reader.index - 1, true)
                    return
                }
                reader.markFinished()
                if (reader.hasNext) reader.load(reader.index + 1)
                else if (reader.endTold !== reader.index) Router.toast(qsTranslate("NextChapterCard", "You're all caught up"), "info",
                                  reader.over ? { label: qsTranslate("ScoreSheet", "Your score"), run: () => reader.askScore() } : null)
                reader.endTold = reader.index
                return
            }
            calm()
            const old = front, next = leafFor(to), other = to.page !== page
            for (const l of leaves) if (l !== next && l.place !== l.nowhere) l.place -= step
            next.place = 0
            next.fit()
            direction = step
            guiding = false
            zoomAnim.stop()
            turning = true
            front = next
            guidedFor = guidedFor === guideKey ? "" : guidedFor
            page = to.page
            part = to.part
            turning = false
            if (Motion.reduced || (roomy && !swiping)) {
                slideAnim.stop()
                comeOver(old, step)
            } else {
                // (Nothing has moved yet: the page left is where it was.)
                slide += step * stride * onward
                settle(speed || 0)
            }
            pageText.turned()
        }
        // Set from elsewhere (the progress bar, a bookmark, the first page):
        // it comes in over the one in view, once it is there.
        function jump() {
            calm()
            slideAnim.stop()
            slide = 0
            guiding = false
            zoomAnim.stop()
            const old = front
            if (!old.ready || !reader.panels.length || !visible) {
                old.fit()
                old.page = page
                old.part = part
                return
            }
            const next = leafFor({ page: page, part: part })
            for (const l of leaves) if (l !== next && l !== old) drop(l)
            next.place = 0
            next.fit()
            direction = page < old.page ? -1 : 1
            front = next
            comeOver(old, 0)
            pageText.turned()
        }
        onPageChanged: {
            if (!turning) {
                part = 0
                jump()
            }
            // From `page` itself: `view` and `shown` may not have caught up
            // when this runs.
            const v = viewOf(page)
            const pagesShown = views[v] || [page]
            reader.currentPanel = pagesShown[pagesShown.length - 1]
            if (v === views.length - 1 && !reader.restoring) reader.markFinished()
        }
        onPartChanged: if (!turning) front.part = part

        // ---- zoom: pinch, double-click the middle, or Ctrl + wheel
        readonly property bool zoomed: zoomLayer.scale > 1.01
        function clampPan() {
            // Pinched past the fit: smaller in the middle.
            if (zoomLayer.scale < 1) {
                zoomLayer.x = width * (1 - zoomLayer.scale) / 2
                zoomLayer.y = height * (1 - zoomLayer.scale) / 2
                return
            }
            zoomLayer.x = Math.min(0, Math.max(width * (1 - zoomLayer.scale), zoomLayer.x))
            zoomLayer.y = Math.min(0, Math.max(height * (1 - zoomLayer.scale), zoomLayer.y))
        }
        // `under`: a pinch, which may go past the fit (see reader.rubber).
        function zoomAt(px, py, target, under) {
            guiding = false
            const z = Math.min(4, under ? reader.rubber(target) : Math.max(1, target))
            const k = z / zoomLayer.scale
            zoomLayer.x = px - (px - zoomLayer.x) * k
            zoomLayer.y = py - (py - zoomLayer.y) * k
            zoomLayer.scale = z
            clampPan()
        }
        function resetZoom() {
            guiding = false
            zoomAnim.stop()
            front.fit()
        }
        // The panel at a point of the whole page, or null.
        function panelUnder(px, py) {
            for (const image of [pageImage, secondImage]) {
                if (!image.visible || image.status !== PanelImage.Ready || image.width <= 0) continue
                const fx = (px - image.x) / image.width, fy = (py - image.y) / image.height
                const r = image.panels.find(p => fx >= p.x && fx <= p.x + p.width && fy >= p.y && fy <= p.y + p.height)
                if (r) return Qt.rect(image.x + r.x * image.width, image.y + r.y * image.height, r.width * image.width, r.height * image.height)
            }
            return null
        }
        function toggleZoom(px, py) {
            guiding = false
            // In: onto the panel there, as large as it fits. Twice, where none
            // stands out or it fills the page as it is.
            const panel = zoomed ? null : panelUnder(px, py)
            const fits = panel ? Math.min(4, Math.min(width / panel.width, height / panel.height) * 0.96) : 0
            const z = zoomed ? 1 : fits >= 1.25 ? fits : 2
            const k = z / zoomLayer.scale
            const toX = fits >= 1.25 ? width / 2 - (panel.x + panel.width / 2) * z : px - (px - zoomLayer.x) * k
            const toY = fits >= 1.25 ? height / 2 - (panel.y + panel.height / 2) * z : py - (py - zoomLayer.y) * k
            zoomAnim.toScale = z
            zoomAnim.toX = z === 1 ? 0 : Math.min(0, Math.max(width * (1 - z), toX))
            zoomAnim.toY = z === 1 ? 0 : Math.min(0, Math.max(height * (1 - z), toY))
            zoomAnim.restart()
        }
        ParallelAnimation {
            id: zoomAnim
            property real toScale: 1
            property real toX: 0
            property real toY: 0
            NumberAnimation { target: pageView.zoomLayer; property: "scale"; to: zoomAnim.toScale; duration: reader.zoomDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.standard }
            NumberAnimation { target: pageView.zoomLayer; property: "x"; to: zoomAnim.toX; duration: reader.zoomDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.standard }
            NumberAnimation { target: pageView.zoomLayer; property: "y"; to: zoomAnim.toY; duration: reader.zoomDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.standard }
        }

        // The pages further ahead, fetched and measured only (the leaves
        // decode their own).
        Repeater {
            model: {
                if (reader.mode !== "paged") return []
                const last = pageView.shown[pageView.shown.length - 1]
                const ahead = Array.from({length: reader.aheadPages}, (_, i) => last + i + 1)
                if (reader.preloadProfile !== "low") ahead.push(pageView.shown[0] - 1)
                return ahead
            }
            PanelImage {
                required property var modelData
                visible: false
                width: 1
                height: 1
                preload: true
                source: modelData >= 0 && modelData < reader.panels.length ? reader.panels[modelData].url : ""
                referer: reader.referer
                cropBorders: reader.crop
                filter: reader.imageFilter
                sharpen: reader.sharpen
                maxDecodeWidth: 2400
                onLoaded: pageView.noteShape(modelData, sourceWidth, sourceHeight)
            }
        }

        // Under the pages, whose own buttons (Retry, Show) come first.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            // The tap zones turn the page (unless zoomed in) or show the
            // controls; a double click on the controls' zone zooms.
            // Where a double tap would zoom, a single tap waits for a second
            // (side zones still turn at once).
            function zoomsAt(x, y) {
                return reader.doubleTapZoom && ((pageView.zoomed && !pageView.guiding) || reader.tapZone(x, y, width, height) === "menu")
            }
            onClicked: (mouse) => {
                if (mouse.wasHeld || App.severalFingers) return
                if (pageText.opened) {
                    const p = mapToItem(null, mouse.x, mouse.y)
                    pageText.tap(p.x, p.y)
                    return
                }
                const action = pageView.zoomed && !pageView.guiding ? "menu" : reader.tapZone(mouse.x, mouse.y, width, height)
                if (zoomsAt(mouse.x, mouse.y)) reader.afterDoubleTap(() => reader.act(action))
                else reader.act(action)
            }
            onDoubleClicked: (mouse) => {
                reader.cancelTap()
                if (App.severalFingers) return
                const x = mouse.x, y = mouse.y
                if (!zoomsAt(x, y)) twice = !pageText.opened
                else if (pageView.zoomed) pageView.toggleZoom(x, y)
                else reader.bubbleAt(pageView, x, y, () => pageView.toggleZoom(x, y))
            }
            // Two taps in a row at the side turn two pages (this comes as the
            // second goes down, which may yet be a swipe).
            property bool twice: false
            onPressAndHold: (mouse) => {
                if (swipe.active || pinch.active || pageText.opened || App.severalFingers) return
                if (!reader.longPressZoom) reader.pageMenu(pageView, mouse.x, mouse.y, reader.pageUnder(pageView, mouse.x, mouse.y))
                else if (!pageView.zoomed) {
                    const x = mouse.x, y = mouse.y
                    reader.bubbleAt(pageView, x, y, () => { if (pressed) reader.startMagnifier(pageView, x, y) })
                }
            }
            // Right click: this page's menu (mice only).
            TapHandler {
                acceptedButtons: Qt.RightButton
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onTapped: (point) => reader.pageMenu(pageView, point.position.x, point.position.y, reader.pageUnder(pageView, point.position.x, point.position.y))
            }
            onPositionChanged: (mouse) => {
                if (!reader.magnifying) return
                const at = mapToItem(null, mouse.x, mouse.y)
                const p = reader.plainPoint(pageView, at.x, at.y)
                reader.moveMagnifier(p.x, p.y)
            }
            onReleased: (mouse) => {
                reader.magnifying = false
                if (!twice) return
                twice = false
                if (!mouse.wasHeld) reader.act(reader.tapZone(mouse.x, mouse.y, width, height))
            }
            onCanceled: {
                reader.magnifying = false
                twice = false
            }
            onWheel: (wheel) => {
                if (wheel.modifiers & Qt.ControlModifier) {
                    pageView.zoomAt(wheel.x, wheel.y, pageView.zoomLayer.scale * (wheel.angleDelta.y > 0 ? 1.2 : 1 / 1.2))
                } else if (pageView.zoomed && !pageView.guiding) {
                    pageView.zoomLayer.x += wheel.angleDelta.x / 120 * 90
                    pageView.zoomLayer.y += wheel.angleDelta.y / 120 * 90
                    pageView.clampPan()
                } else {
                    pageView.turn(wheel.angleDelta.y < 0 ? 1 : -1)
                }
            }

            FingerZoom {
                id: pinch
                property real startScale: 1
                onActiveChanged: {
                    if (active) {
                        zoomAnim.stop()
                        startScale = reader.unrubber(pageView.zoomLayer.scale)
                    } else if (pageView.zoomLayer.scale < reader.fitSnap && pageView.zoomLayer.scale !== 1) {
                        // Past the fit, or just short of it: eased onto it.
                        zoomAnim.toScale = 1
                        zoomAnim.toX = 0
                        zoomAnim.toY = 0
                        zoomAnim.restart()
                    }
                }
                onActiveScaleChanged: if (active) pageView.zoomAt(centroid.position.x, centroid.position.y, startScale * activeScale, true)
            }

            // Zoomed in: dragging moves around the page.
            DragHandler {
                id: pan
                target: null
                enabled: pageView.zoomed && !pageView.guiding
                property point start
                onActiveChanged: if (active) start = Qt.point(pageView.zoomLayer.x, pageView.zoomLayer.y)
                onActiveTranslationChanged: if (active) {
                    pageView.zoomLayer.x = start.x + activeTranslation.x
                    pageView.zoomLayer.y = start.y + activeTranslation.y
                    pageView.clampPan()
                }
            }

            // Swipe (or drag) sideways to turn the page: it goes with the
            // finger, the next one beside it. Inside the MouseArea, so it
            // sees the press before the MouseArea takes it.
            DragHandler {
                id: swipe
                target: null
                enabled: (!pageView.zoomed || pageView.guiding) && !pinch.active && !reader.magnifying
                yAxis.enabled: false
                // (Its distance reads 0 once the finger is up.)
                property real went: 0
                property real speed: 0
                property double startedAt: 0
                property double movedAt: 0
                property bool lifted: false
                onActiveTranslationChanged: if (active) {
                    went = activeTranslation.x
                    movedAt = Date.now()
                    // (Over a short flick the measured speed lags behind.)
                    const time = movedAt - startedAt, mean = time > 0 && time < 200 ? went * 1000 / (time + 20) : 0
                    speed = Math.abs(mean) > Math.abs(centroid.velocity.x) ? mean : centroid.velocity.x
                    pageView.dragTo(went)
                }
                onActiveChanged: {
                    if (active) {
                        went = 0
                        speed = 0
                        lifted = false
                        startedAt = Date.now()
                        bubble.drop()
                        pageView.hold()
                    } else {
                        Qt.callLater(done)
                    }
                }
                // A second finger (a pinch) ends it too, and turns nothing.
                onGrabChanged: (change, point) => lifted = point.state === EventPoint.Released
                // (A finger that rested has no speed.)
                function done() { pageView.letGo(went, Date.now() - movedAt > 90 ? 0 : speed, lifted) }
            }
        }
    }

    // (Under the shades: a white bubble would dazzle at night.)
    BubbleLift {
        id: bubble
        anchors.fill: parent
        onOpenChanged: if (open) reader.controlsShown = false
        Connections {
            target: reader
            function onIndexChanged() { bubble.close() }
            function onModeChanged() { bubble.close() }
        }
    }

    // Colour filter shades: warmth, then brightness. They take no input.
    Rectangle {
        anchors.fill: parent
        color: "#ff9a3c"
        opacity: reader.warmth * 0.28
        visible: opacity > 0
    }
    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: 1 - reader.brightness
        visible: opacity > 0
    }

    // The tap zones, shown for a moment when they change.
    Grid {
        id: zonePreview
        anchors.fill: parent
        z: 40
        columns: 3
        opacity: 0
        visible: opacity > 0
        Repeater {
            model: 9
            Rectangle {
                required property int index
                width: reader.width / 3
                height: reader.height / 3
                readonly property string action: reader.tapZone((index % 3 + 0.5) * width, (Math.floor(index / 3) + 0.5) * height, reader.width, reader.height)
                color: action === "next" ? Qt.rgba(0.2, 0.75, 0.45, 0.45) : action === "prev" ? Qt.rgba(0.95, 0.45, 0.3, 0.45) : Qt.rgba(1, 1, 1, 0.08)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.15)
                Text {
                    anchors.centerIn: parent
                    text: parent.action === "next" ? qsTr("Next") : parent.action === "prev" ? qsTr("Previous") : qsTr("Menu")
                    color: "white"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                }
            }
        }
        SequentialAnimation {
            id: zoneFlash
            NumberAnimation { target: zonePreview; property: "opacity"; to: 1; duration: Motion.fast }
            PauseAnimation { duration: 1400 }
            NumberAnimation { target: zonePreview; property: "opacity"; to: 0; duration: Motion.slow }
        }
    }
    onTapZonesChanged: zoneFlash.restart()
    onTapInvertChanged: zoneFlash.restart()

    // ------------------------------------------------------------ states

    Column {
        anchors.centerIn: parent
        spacing: 14
        visible: reader.task !== null && (reader.task.loading || !reader.task.ok || reader.judging)
        Spinner {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: reader.task !== null && (reader.task.loading || (reader.task.ok && reader.judging))
            size: 30
            color: "#9a9aa2"
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: reader.task !== null && reader.task.loading
            text: Router.unitText(reader.unit.title)
            color: "#9a9aa2"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        Text {
            width: Math.min(420, reader.width - 48)
            visible: reader.task !== null && !reader.task.loading && !reader.task.ok
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: reader.task ? reader.task.error : ""
            color: "#d4d4d8"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        ScButton {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: reader.task !== null && !reader.task.loading && !reader.task.ok
            text: qsTr("Try again")
            iconName: "refresh-cw"
            onClicked: reader.load(reader.index)
        }
        ScButton {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: reader.task !== null && !reader.task.loading && !reader.task.ok && !!reader.series.title && reader.series.source !== "local"
            text: qsTr("Other sources")
            iconName: "compass"
            onClicked: Router.readFrom(ReadingTools.elsewhere(reader.series, "comic"))
        }
    }

    // Desktop: moving the mouse reveals the controls.
    PointerMotion {
        onMoved: reader.showControls()
    }

    // The page progress bar (ReaderProgress): its look, edge, size, colours
    // and strength are set in Settings → Reading. Tap or drag along it to go
    // to a page.
    function jumpTo(i) {
        if (i < 0 || i >= reader.panels.length) return
        if (reader.mode === "strip") strip.positionViewAtIndex(reader.stripRow(i), ListView.Beginning)
        else pageView.page = pageView.views[pageView.viewOf(i)][0]
    }
    Item {
        id: rail
        // Above the controls' shading, so it reads the same with them shown.
        z: 50
        anchors.fill: parent
        // Full screen (or the "with controls" setting) keeps it out of the way
        // until the controls come up.
        readonly property var mode: App.settings.readerProgressBar
        readonly property bool shown: mode !== false && reader.panels.length > 0
                                      && (mode !== "controls" && !fullScreen.fullScreen || reader.controlsShown)
        readonly property int thickness: Number(App.settings.readerProgressWidth) || 3
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Motion.normal } }
        ReaderProgress {
            id: railBar
            ready: reader.controlsShown
            peeked: railPeek.on
            anchors.fill: parent
            inset: reader.insetTop
            insetBottom: reader.insetBottom
            count: reader.panels.length
            current: reader.currentPanel
            finished: reader.finished
            look: App.settings.readerProgressLook || "segments"
            marks: reactions.marks
            markColor: Theme.accent
            edge: App.settings.readerProgressEdge || "left"
            reversed: reader.direction === "rtl"
            thickness: rail.thickness
            unread: App.settings.readerRailUnread || "#e4e4e7"
            read: App.settings.readerRailRead || "#8b8b94"
            currentColor: App.settings.readerRailCurrent || "#000000"
            strength: App.settings.readerProgressOpacity !== undefined ? Number(App.settings.readerProgressOpacity) : 0.85
            onPicked: (i) => {
                if (i !== reader.currentPanel) reader.jumpTo(i)
                // Shown controls (and with them the bar) stay while it is used.
                if (reader.controlsShown) reader.showControls()
            }
        }
    }
    PagePeek {
        id: railPeek
        // (Over the buttons along the bottom.)
        z: 70
        anchors.fill: parent
        bar: railBar
        comic: reader
        below: reader.docked && reader.controlsShown ? dock.height + dock.gap + dock.insetBottom + 12 : 0
        visible: rail.shown
    }

    // ------------------------------------------------------------ glass
    // Glass: what the controls' glass shows, a live copy of the pages (a
    // layer: a ShaderEffectSource sampled directly comes out mirrored on
    // Direct3D). Made only while the controls are up.
    Loader {
        id: glassPages
        anchors.fill: parent
        active: Theme.glass && (reader.controlsShown || GlassScene.frostUsers > 0)
        visible: false
        sourceComponent: Item {
            layer.enabled: true
            layer.textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
            Rectangle { anchors.fill: parent; color: "black" }
            ShaderEffectSource {
                anchors.fill: parent
                sourceItem: reader.mode === "strip" ? strip : pageView
                live: true
            }
        }
    }

    // Phones and tablets: the reader's main buttons on a card along the
    // bottom, by the thumb.
    readonly property bool touchBars: Theme.touch && !App.tv
    readonly property bool docked: touchBars
    ReaderDock {
        id: dock
        z: 60
        shown: reader.docked && reader.controlsShown
        backdrop: glassPages.item
        insetBottom: reader.insetBottom
        // Clear of a page bar along the bottom edge.
        gap: 12 + (rail.shown && (App.settings.readerProgressEdge || "left") === "bottom" ? 28 : 0)
        onTouched: reader.showControls()

        IconButton {
            diameter: dock.button
            iconName: "skip-back"; iconColor: "white"; iconSize: 20
            enabled: reader.hasPrev
            tip: qsTr("Previous chapter") + reader.keyHint("reader.prev")
            onClicked: reader.load(reader.index - 1)
        }
        IconButton {
            diameter: dock.button
            iconName: "list"; iconColor: "white"; iconSize: 20
            tip: qsTr("Chapters")
            togglesPopup: chapterPopup; onClicked: if (!popupWasUp) chapterPopup.open()
        }
        IconButton {
            diameter: dock.button
            iconName: reader.mode === "strip" ? "move-vertical" : "layers"; iconColor: "white"; iconSize: 20
            tip: (reader.mode === "strip" ? qsTr("Switch to pages") : qsTr("Switch to vertical strip")) + reader.keyHint("reader.mode")
            onClicked: reader.setMode(reader.mode === "strip" ? "paged" : "strip")
        }
        IconButton {
            diameter: dock.button
            iconName: reader.autoScrolling ? "pause" : "play"; iconSize: 20
            iconColor: reader.autoScrolling ? Theme.accent : "white"
            tip: (reader.autoScrolling ? qsTr("Pause auto-scroll") : qsTr("Auto-scroll")) + reader.keyHint("reader.auto")
            onClicked: reader.autoScrolling = !reader.autoScrolling
        }
        IconButton {
            diameter: dock.button
            iconName: "sliders-horizontal"; iconColor: "white"; iconSize: 20
            tip: qsTr("Reader settings")
            togglesPopup: settingsPopup; onClicked: if (!popupWasUp) settingsPopup.open()
        }
        IconButton {
            diameter: dock.button
            iconName: "skip-forward"; iconColor: "white"; iconSize: 20
            enabled: reader.hasNext
            tip: qsTr("Next chapter") + reader.keyHint("reader.next")
            onClicked: reader.load(reader.index + 1)
        }
    }

    // ------------------------------------------------------------ top bar

    // The series, and the chapter with the page you are on.
    component TitleLines: Column {
        property real maxWidth: 200
        spacing: 1
        Text {
            text: reader.series.title || ""
            color: "white"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.DemiBold
            width: Math.max(0, Math.min(implicitWidth, parent.maxWidth))
            elide: Text.ElideRight
        }
        Text {
            text: Router.unitText(reader.unit.title)
                  + (reader.panels.length ? "  ·  " + (reader.currentPanel + 1) + " / " + reader.panels.length : "")
                  + (reader.panels.length
                      ? (reader.preloadProfile === "low"
                          ? qsTr("  ·  Preload low")
                          : qsTr("  ·  Preload +%1").arg(Math.min(reader.aheadPages, Math.max(0, reader.panels.length - reader.currentPanel - 1))))
                      : "")
                  + (reader.task && reader.task.ok && reader.task.result.offline ? qsTr("  ·  Downloaded") : "")
                  + (App.settings.incognito === true ? qsTr("  ·  Incognito") : "")
            color: "#cdcdd3"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            width: Math.max(0, Math.min(implicitWidth, parent.maxWidth))
            elide: Text.ElideRight
        }
    }

    // Keeps the status bar legible over light pages while the controls are
    // hidden. Drawn over the top bar, which slides away under it instead of
    // across the phone's clock and icons, and brings its own shade.
    Rectangle {
        z: 3
        width: parent.width
        height: reader.insetTop
        visible: height > 0 && !reader.barsHidden && opacity > 0
        opacity: Theme.glass ? 1 : 1 - topBar.opacity
        color: Qt.rgba(0, 0, 0, 0.6)
    }

    Item {
        id: topBar
        // Phones: right under the status bar, as in the novel reader.
        readonly property int pad: Theme.compact ? 8 : 16
        // Too narrow for the title beside the buttons.
        readonly property bool twoRows: reader.width - 100 - topActions.width < (reader.touchBars ? 120 : 160)
        readonly property int button: reader.touchBars ? 40 : reader.width < 420 ? 32 : 34
        width: parent.width
        height: (Theme.compact ? 64 : 76) + (twoRows ? 56 : 0) + reader.insetTop
        y: reader.controlsShown ? 0 : -height
        opacity: reader.controlsShown ? 1 : 0
        Behavior on y { NumberAnimation { duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
        Behavior on opacity { NumberAnimation { duration: Motion.normal } }
        HoverHandler { id: topHover; enabled: !App.mobile }
        // Under the buttons: a tap that misses one (they sit edge to edge
        // on phones) stops here instead of reaching the page, where it hid
        // the controls. Wheels still pass.
        MouseArea {
            anchors.fill: parent
            enabled: reader.controlsShown
            acceptedButtons: Qt.LeftButton
        }

        // Glass: a capsule round Back and the title and one round the
        // buttons, floating over the page, not a shade.
        GlassSurface {
            visible: Theme.glass && !!glassPages.item
            anchors.fill: parent
            backdrop: glassPages.item
            // Pieces, apart, not one flowing surface.
            merge: 0
            // Dark, as this reader's controls are; over a white page too.
            tintColor: "#151517"
            tint: 0.42
            readonly property real hgt: 48
            readonly property real cy: topBar.pad + reader.insetTop + topBar.button / 2
            shapes: [
                { x: 18 + topBar.button / 2 - hgt / 2, y: cy - hgt / 2, h: hgt, r: hgt / 2,
                  w: titleBeside.visible ? titleBeside.x + titleBeside.width + 18 - topBar.button / 2 + hgt / 2 : hgt },
                { x: 4, y: titleUnder.y + titleUnder.height / 2 - hgt / 2, w: titleUnder.visible ? titleUnder.width + 32 : 0, h: hgt, r: hgt / 2 },
                { x: rightInk.x + topActions.x - 7, y: cy - hgt / 2, w: topActions.width > 0 ? topActions.width + 14 : 0, h: hgt, r: hgt / 2 }
            ]
        }
        Rectangle {
            visible: !Theme.glass
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.85) }
                // Dark through the buttons, so the bar reads as one piece
                // with the status bar, then fading into the page.
                GradientStop { position: (reader.insetTop + topBar.pad + 36 + (topBar.twoRows ? 40 : 0)) / topBar.height; color: Qt.rgba(0, 0, 0, 0.82) }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0) }
            }
        }
        // Glass: what is on each piece is inked by what is behind that piece
        // (dark over a light page, light over a dark one); otherwise plain.
        GlassInk {
            id: leftInk
            tint: 0.42
            tintColor: "#151517"
            // No wider than its capsule: only what is behind that counts.
            width: topBar.twoRows ? titleUnder.x + titleUnder.width + 14 : closeRow.x + closeRow.width + 18
            height: parent.height
            backdrop: glassPages.item
            Row {
                id: closeRow
                x: 18
                y: topBar.pad + reader.insetTop
                spacing: 12
                IconButton {
                    diameter: Math.max(34, topBar.button)
                    iconName: "arrow-left"
                    iconColor: "white"
                    tip: qsTr("Close reader (Esc)")
                    onClicked: reader.exit()
                }
                TitleLines {
                    id: titleBeside
                    visible: !topBar.twoRows
                    anchors.verticalCenter: parent.verticalCenter
                    // (Glass: clear of the buttons' own capsule.)
                    maxWidth: reader.width - (Theme.glass ? 122 : 100) - topActions.width
                }
            }
            // Phones: the buttons take the first row, the title the second.
            TitleLines {
                id: titleUnder
                visible: topBar.twoRows
                x: 18
                y: topBar.pad + reader.insetTop + topBar.button + (Theme.glass ? 14 : 6)
                maxWidth: reader.width - 36
            }
        }
        GlassInk {
            id: rightInk
            x: parent.width - width
            width: topActions.width + 36
            height: topBar.pad + reader.insetTop + topBar.button + 10
            tint: 0.42
            tintColor: "#151517"
            backdrop: glassPages.item
            Row {
                id: topActions
                anchors.right: parent.right
                anchors.rightMargin: 18
                y: topBar.pad + reader.insetTop
                // Phones: smaller buttons, no gaps, so all fit beside the close button.
                readonly property int button: topBar.button
                spacing: reader.width < 420 ? 0 : 4
                // What the row would hold; when that is wider than the room
                // beside the close button, the occasional ones (reactions,
                // comments, another device, full screen) go into a More menu.
                readonly property bool online: !String(reader.series.sourceUrl || "").startsWith("file:")
                readonly property bool canReact: reactions.available && online
                readonly property bool canHandOff: Live.devices.length > 0 && !!reader.series.id && !App.settings.incognito
                readonly property int spares: (canReact ? 1 : 0) + (online ? 1 : 0) + (canHandOff ? 1 : 0) + 1
                readonly property int core: (Theme.touch ? 6 : 7) + (translateTo.visible ? 1 : 0) + (newWindow.visible ? 1 : 0) + (splitButton.visible ? 1 : 0)
                readonly property real room: reader.width - 36 - 34 - 12
                // (Phones and tablets: always, and the main ones on the card.)
                readonly property bool crowded: reader.touchBars || (core + spares + (Theme.touch ? 1 : 0)) * (button + spacing) > room
                // Pages are on the progress bar at the left edge; chapters here.
                // Computers: on in a window of its own (where it left off).
                IconButton {
                    id: newWindow
                    diameter: topActions.button
                    visible: Router.windows && !(Window.window && Window.window.isPageWindow === true)
                    iconName: "external-link"
                    iconColor: "white"
                    tip: qsTr("Open in a new window")
                    onClicked: {
                        reader.saveProgress(true)
                        Router.openWindow("pages/ComicReader.qml", { series: reader.series, chapters: reader.chapters, index: reader.index })
                        Router.leave(reader)
                    }
                }
                // On the card at the bottom where there is one.
                IconButton {
                    diameter: topActions.button
                    visible: !reader.docked
                    iconName: "skip-back"
                    iconColor: "white"
                    enabled: reader.hasPrev
                    opacity: enabled ? 1 : 0.4
                    tip: qsTr("Previous chapter") + reader.keyHint("reader.prev")
                    onClicked: reader.load(reader.index - 1)
                }
                IconButton {
                    diameter: topActions.button
                    visible: !reader.docked
                    iconName: "skip-forward"
                    iconColor: "white"
                    enabled: reader.hasNext
                    opacity: enabled ? 1 : 0.4
                    tip: qsTr("Next chapter") + reader.keyHint("reader.next")
                    onClicked: reader.load(reader.index + 1)
                }
                IconButton {
                    diameter: topActions.button
                    visible: !reader.docked
                    iconName: "list"
                    iconColor: "white"
                    tip: qsTr("Chapters")
                    togglesPopup: chapterPopup; onClicked: if (!popupWasUp) chapterPopup.open()
                }
                IconButton {
                    diameter: topActions.button
                    visible: !reader.docked
                    iconName: reader.autoScrolling ? "pause" : "play"
                    iconColor: reader.autoScrolling ? Theme.accent : "white"
                    tip: (reader.autoScrolling ? qsTr("Pause auto-scroll") : qsTr("Auto-scroll")) + reader.keyHint("reader.auto")
                    onClicked: reader.autoScrolling = !reader.autoScrolling
                }
                IconButton {
                    diameter: topActions.button
                    visible: !reader.docked && !topActions.crowded
                    iconName: reader.mode === "strip" ? "move-vertical" : "layers"
                    iconColor: "white"
                    tip: (reader.mode === "strip" ? qsTr("Switch to pages") : qsTr("Switch to vertical strip")) + reader.keyHint("reader.mode")
                    onClicked: reader.setMode(reader.mode === "strip" ? "paged" : "strip")
                }
                // Wide windows: another comic or novel on the right half.
                IconButton {
                    id: splitButton
                    diameter: topActions.button
                    visible: !!Router.shell && Router.shell.canSplit && Router.shell.splitItem !== reader
                    iconName: "panel-left"
                    iconColor: "white"
                    tip: qsTr("Read another beside this")
                    onClicked: splitPicker.start()
                }
                IconButton {
                    diameter: topActions.button
                    visible: topActions.canReact && !topActions.crowded
                    iconName: "heart"
                    iconColor: reactions.mineFor(reader.currentPanel) ? Theme.accent : "white"
                    tip: qsTr("React to this page")
                    onClicked: reactPopup.open()
                }
                IconButton {
                    diameter: topActions.button
                    visible: topActions.online && !topActions.crowded
                    iconName: "message-circle"
                    iconColor: "white"
                    tip: qsTr("Comments")
                    onClicked: comments.open()
                }
                IconButton {
                    id: translateButton
                    diameter: topActions.button
                    iconName: "languages"
                    iconColor: reader.translating ? Theme.accent : "white"
                    tip: reader.translating ? (reader.narrowBar ? qsTr("Translate into %1").arg(reader.languageName(Translator.target)) : qsTr("Show the original"))
                                            : qsTr("Translate the pages")
                    onClicked: {
                        if (!reader.translating && !Translator.pagesReady) {
                            Router.toast(Translator.hint, "info")
                            return
                        }
                        // Phones have no room for the language button: this one
                        // opens the languages, with "Show the original" first.
                        if (reader.translating && reader.narrowBar) {
                            reader.showControls()
                            translatePopup.openAt(translateButton, translateButton.width, translateButton.height + 8)
                            return
                        }
                        reader.translating = !reader.translating
                    }
                }
                IconButton {
                    id: translateTo
                    diameter: topActions.button
                    visible: reader.translating && !reader.narrowBar
                    iconName: "chevron-down"
                    iconColor: "white"
                    tip: qsTr("Translate into %1").arg(reader.languageName(Translator.target))
                    onClicked: {
                        reader.showControls()
                        translatePopup.openAt(translateTo, translateTo.width, translateTo.height + 8)
                    }
                }
                ContinueOn {
                    id: continueOn
                    diameter: topActions.button
                    visible: topActions.canHandOff && !topActions.crowded
                    seriesId: reader.series.id || ""
                    iconColor: "white"
                    save: () => reader.saveProgress(true)
                }
                // Touch screens: in the More menu instead (two small buttons
                // side by side in the corner were tapped by mistake).
                IconButton {
                    diameter: topActions.button
                    visible: !Theme.touch
                    iconName: "sliders-horizontal"
                    iconColor: "white"
                    tip: qsTr("Reader settings")
                    togglesPopup: settingsPopup; onClicked: if (!popupWasUp) settingsPopup.open()
                }
                IconButton {
                    diameter: topActions.button
                    visible: !topActions.crowded
                    iconName: fullScreen.fullScreen ? "minimize" : "maximize"
                    iconColor: "white"
                    tip: qsTr("Full screen") + reader.keyHint("reader.fullscreen")
                    onClicked: fullScreen.toggle()
                }
                // Narrow screens: the occasional buttons, as a menu.
                IconButton {
                    id: moreActions
                    diameter: topActions.button
                    // Touch screens always have it: This page… is in it.
                    visible: topActions.crowded || Theme.touch
                    iconName: "ellipsis"
                    iconColor: "white"
                    tip: qsTr("More")
                    togglesPopup: moreMenu
                    onClicked: {
                        if (popupWasUp) return
                        reader.showControls()
                        const list = []
                        const page = reader.pageInView()
                        if (Theme.touch && !reader.docked)
                            list.push({ text: qsTr("Reader settings"), icon: "sliders-horizontal", run: () => settingsPopup.open() })
                        if (page) list.push({ text: qsTr("This page…"), icon: "image", run: () => reader.pageMenu(moreActions, moreActions.width, moreActions.height, page) })
                        if (Theme.touch && page && reader.pageReady(page)) list.push({ text: qsTr("Text on this page"), icon: "type", run: () => reader.showText(page) })
                        list.push({ text: qsTr("Copy chapter info"), icon: "copy", run: () => reader.copyChapterInfo() })
                        if (topActions.crowded) {
                        if (!reader.docked)
                            list.push({ text: reader.mode === "strip" ? qsTr("Switch to pages") : qsTr("Switch to vertical strip"),
                                        icon: reader.mode === "strip" ? "move-vertical" : "layers",
                                        run: () => reader.setMode(reader.mode === "strip" ? "paged" : "strip") })
                        if (topActions.canReact)
                            list.push({ text: qsTr("React to this page"), icon: "heart", run: () => reactPopup.open() })
                        if (topActions.online)
                            list.push({ text: qsTr("Comments"), icon: "message-circle", run: () => comments.open() })
                        if (topActions.canHandOff)
                            for (const device of Live.devices)
                                list.push({ text: qsTr("Continue on %1").arg(device.name), icon: (device.platform === "android" || device.platform === "ios") ? "smartphone" : "monitor",
                                            run: () => continueOn.send(device) })
                        list.push({ text: fullScreen.fullScreen ? qsTr("Leave full screen") : qsTr("Full screen"),
                                    icon: fullScreen.fullScreen ? "minimize" : "maximize", run: () => fullScreen.toggle() })
                        }
                        moreMenu.openAt(moreActions, moreActions.width, moreActions.height, list)
                    }
                    ActionMenu { id: moreMenu }
                }
            }
        }
    }

    // ------------------------------------------------------------ popups

    // Too narrow for a language button beside the others.
    readonly property bool narrowBar: width < 420
    function languageName(code) {
        const found = Translator.targets.find(l => l.value === code)
        return found ? found.label : code
    }

    // The language pages are translated into. The controls stay up while it
    // is open and for a while after a choice, since the pages redraw under it.
    LanguagePicker {
        id: translatePopup
        original: true
        onOpened: reader.showControls()
        onClosed: reader.showControls()
        onPicked: (code) => App.setSetting("translateTarget", code)
        onOriginalPicked: reader.translating = false
    }

    Popup {
        id: chapterPopup
        x: parent.width - width - 18
        y: topBar.height - 6
        width: Math.min(340, parent.width - 36)
        height: Math.min(parent.height - 160 - reader.insetTop - reader.insetBottom, 560)
        padding: 6
        onOpened: chapterList.positionViewAtIndex(reader.index, ListView.Center)
        background: Rectangle { radius: Theme.radiusLg; color: "#151517"; border.width: 1; border.color: "#2a2a30" }
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast } }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast } }
        contentItem: ListView {
            id: chapterList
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
                background: Rectangle {
                    radius: Theme.radiusSm
                    color: index === reader.index ? "#2a2a30" : parent.hovered ? "#1f1f23" : "transparent"
                }
                contentItem: Text {
                    text: modelData.title
                    color: index === reader.index ? "white" : "#c4c4cb"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: index === reader.index ? Font.DemiBold : Font.Normal
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
            }
        }
    }

    SplitPicker { id: splitPicker }

    // Reactions on this chapter's pages (dots on the page bar).
    PageReactions {
        id: reactions
        media: "comic"
        title: comments.title
        comickHid: comments.comickHid
        url: comments.url
        unit: comments.unit
    }
    Popup {
        id: reactPopup
        enter: Motion.popIn
        exit: Motion.popOut
        x: parent.width - width - 18
        y: topBar.height - 6
        padding: 10
        background: Rectangle { radius: Theme.radiusLg; color: "#151517"; border.width: 1; border.color: "#2a2a30" }
        contentItem: Row {
            spacing: 4
            Repeater {
                model: reactions.kinds
                delegate: AbstractButton {
                    id: kind
                    required property var modelData
                    readonly property int count: reactions.countsFor(reader.currentPanel)[modelData.type] || 0
                    readonly property bool chosen: reactions.mineFor(reader.currentPanel) === modelData.type
                    width: 46
                    height: 52
                    hoverEnabled: true
                    onClicked: { reactions.react(reader.currentPanel, modelData.type); reactPopup.close() }
                    background: Rectangle {
                        radius: Theme.radiusMd
                        color: kind.chosen ? Theme.alpha(Theme.accent, 0.3) : kind.hovered ? "#26262b" : "transparent"
                    }
                    contentItem: Column {
                        spacing: 0
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: kind.modelData.glyph; font.pixelSize: 22 }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: kind.count > 0 ? kind.count : ""
                            color: "#b4b4bb"
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs
                        }
                    }
                }
            }
        }
    }

    CommentsPanel {
        id: comments
        media: "comic"
        title: (reader.series.extra && reader.series.extra.catalogTitle) || reader.series.title || ""
        readonly property string ownHid: (reader.series.extra && reader.series.extra.hid) || reader.series.hid || ""
        // A comic from a source without the catalogue's id: its title matched
        // there, so its comments are those of every source of it.
        readonly property var matchTask: !ownHid && reader.series.id ? Trackers.comickFor(reader.series.id, reader.series.title || "") : null
        comickHid: ownHid || (matchTask && matchTask.ok ? matchTask.result : "")
        url: reader.series.sourceUrl || ""
        // The same chapter on any source is one discussion.
        unit: App.chapterNumber(String(reader.unit.number || ""), reader.unit.title || "")
        label: qsTr("Chapter ") + (unit || reader.unit.number || "")
    }

    Popup {
        id: settingsPopup
        // Phones: a sheet from the bottom edge, as wide as the screen, that
        // scrolls; computers: a panel under the top bar.
        readonly property bool sheet: Theme.compact
        readonly property real restY: sheet ? parent.height - height : topBar.height - 6
        x: sheet ? 0 : parent.width - width - 18
        // 0 at rest, 1 below the screen: what the slides move, so a sheet that
        // grows or shrinks on its way still ends on the bottom edge.
        property real slide: 0
        y: restY + slide * (sheet ? height : -10)
        width: sheet ? parent.width : Math.min(320, parent.width - 36)
        property EasedHeight grown: EasedHeight { of: settingsPopup.implicitHeight; shown: settingsPopup.visible }
        height: grown.height
        padding: 18
        bottomPadding: sheet ? 18 + reader.insetBottom : 18
        background: SurfacePanel {
            radius: Theme.radiusLg
            fill: "#151517"
            border.width: 1
            border.color: "#2a2a30"
            // Square along the bottom edge.
            squareBottom: settingsPopup.sheet
        }
        // Phones: slides all the way up from the bottom edge and back down
        // (a short hop and a fade read as a pop); computers: a short drop.
        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: settingsPopup.sheet ? 0.6 : 0; to: 1; duration: Motion.fast }
                NumberAnimation { target: settingsPopup; property: "slide"; from: 1; to: 0
                                  duration: settingsPopup.sheet ? Motion.slow : Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { target: settingsPopup; property: "slide"; to: 1
                                  duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accelerate }
                NumberAnimation { property: "opacity"; to: settingsPopup.sheet ? 0.6 : 0; duration: Motion.normal }
            }
        }
        // Scrolls when it is taller than the window (phones).
        contentItem: Flickable {
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            implicitHeight: Math.min(settingsColumn.implicitHeight, settingsPopup.sheet ? reader.height * 0.62 : reader.height - 110 - reader.insetTop - reader.insetBottom)
            contentHeight: settingsColumn.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollIndicator.vertical: ScrollIndicator {}
            Column {
                id: settingsColumn
                width: parent.width
                spacing: 16
                component Heading: Text { color: "#9a9aa2"; font.family: Theme.fontSans; font.pixelSize: Theme.textXs; font.capitalization: Font.AllUppercase; font.letterSpacing: 1 }
                component Label: Text { anchors.verticalCenter: parent.verticalCenter; color: "#d4d4d8"; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
                Heading { text: qsTranslate("PresetPicker", "Preset") }
                PresetPicker {
                    width: parent.width
                    preset: reader.preset
                    overruled: reader.seriesPrefs !== null
                    ink: "#d4d4d8"
                    onPicked: (id) => reader.usePreset(id)
                    onNamed: (name) => reader.newPreset(name)
                    onUpdateRequested: (id) => updateFrom(id, reader.snapshot())
                }
                Heading { text: qsTr("Layout") }
                Segmented {
                    width: parent.width
                    fill: true
                    options: [{ value: "strip", label: qsTr("Vertical"), icon: "move-vertical" }, { value: "paged", label: qsTr("Pages"), icon: "layers" }]
                    value: reader.mode
                    onPicked: (v) => reader.setMode(v)
                }
                Segmented {
                    width: parent.width
                    fill: true
                    visible: reader.mode === "paged"
                    options: [{ value: "ltr", label: qsTr("Left to right") }, { value: "rtl", label: qsTr("Right to left") }]
                    value: reader.direction
                    onPicked: (v) => reader.setDirection(v)
                }
                Segmented {
                    width: parent.width
                    fill: true
                    visible: reader.mode === "paged" && Theme.pairs
                    options: [{ value: "single", label: qsTr("One page") }, { value: "double", label: qsTr("Two pages") }]
                    value: reader.opt("readerSpread", "single")
                    onPicked: (v) => reader.setOpt("readerSpread", v)
                }
                Row {
                    visible: reader.mode === "paged" && Theme.pairs && reader.opt("readerSpread", "single") === "double"
                    spacing: 10
                    Toggle {
                        checked: reader.opt("readerFirstAlone", true) !== false
                        onToggled: reader.setOpt("readerFirstAlone", checked)
                    }
                    Label { text: qsTr("First page alone") }
                }
                Row {
                    visible: reader.turns
                    spacing: 10
                    Toggle {
                        checked: reader.sideways
                        onToggled: reader.setOpt("readerLandscape", checked)
                    }
                    Label { text: qsTr("Landscape") }
                }
                Row {
                    visible: reader.mode === "paged"
                    spacing: 10
                    Toggle {
                        checked: reader.crop
                        onToggled: reader.setOpt("readerCrop", checked)
                    }
                    Label { text: qsTr("Trim white or black borders") }
                }
                Row {
                    visible: reader.mode === "paged"
                    spacing: 10
                    Toggle {
                        checked: reader.splitWide
                        onToggled: reader.setOpt("readerSplitWide", checked)
                    }
                    Label { text: qsTr("Split wide pages in two") }
                }
                Row {
                    visible: reader.mode === "paged"
                    spacing: 10
                    Toggle {
                        checked: reader.guided
                        onToggled: reader.setOpt("readerGuided", checked)
                    }
                    Label { text: qsTr("Panel by panel") + reader.keyHint("reader.guided") }
                }
                Row {
                    visible: !App.mobile
                    spacing: 10
                    Toggle {
                        checked: reader.lensOn
                        onToggled: reader.lensOn = checked
                    }
                    Label { text: qsTr("Magnifying lens under the mouse (L)") }
                }
                Row {
                    visible: reader.mode === "strip"
                    spacing: 10
                    Toggle {
                        checked: reader.continuous
                        onToggled: reader.setOpt("readerContinuous", checked)
                    }
                    Label { text: qsTr("Run on into the next chapter") }
                }
                Row {
                    spacing: 10
                    Toggle {
                        checked: reader.autoScrolling
                        onToggled: reader.autoScrolling = checked
                    }
                    Label { text: reader.mode === "strip" ? qsTr("Auto-scroll") : qsTr("Turn the pages by themselves") }
                }
                Heading { text: reader.mode === "strip" ? qsTr("Auto-scroll speed · %1").arg(reader.autoSpeed) : qsTr("A page every %1 s").arg(22 - reader.autoSpeed) }
                ScSlider {
                    width: parent.width
                    from: 1
                    to: 20
                    stepSize: 1
                    value: reader.autoSpeed
                    onMoved: reader.setAutoSpeed(value)
                }
                Heading {
                    visible: reader.mode === "strip"
                    text: qsTr("Width · %1% · %2 px").arg(reader.effectivePercent).arg(reader.stripWidth)
                }
                Segmented {
                    visible: reader.mode === "strip"
                    width: parent.width
                    fill: true
                    readonly property int custom: [0, 67, 75, 100].includes(reader.widthPercent) ? 50 : reader.widthPercent
                    options: [{ value: 0, label: qsTr("Fixed") }, { value: custom, label: custom + "%" },
                              { value: 67, label: "67%" }, { value: 75, label: "75%" }, { value: 100, label: qsTr("Fit") }]
                    value: reader.widthPercent
                    onPicked: (v) => reader.resizeStrip(v)
                }
                ScSlider {
                    visible: reader.mode === "strip"
                    width: parent.width
                    from: reader.widthPercent ? 10 : 360
                    to: reader.widthPercent ? 100 : 2400
                    stepSize: reader.widthPercent ? 1 : 20
                    value: reader.widthPercent || reader.opt("readerWidth", 820)
                    onMoved: if (reader.widthPercent) reader.resizeStrip(value); else reader.resizeStrip(0, value)
                }
                Heading { visible: reader.mode === "strip"; text: qsTr("Gap between panels · %1 px").arg(reader.gap) }
                ScSlider {
                    visible: reader.mode === "strip"
                    width: parent.width
                    from: 0
                    to: 40
                    stepSize: 2
                    value: reader.gap
                    onMoved: reader.setOpt("readerGap", value)
                }

                Rectangle { width: parent.width; height: 1; color: "#2a2a30" }
                Heading { text: qsTr("Colour · brightness %1%").arg(Math.round(reader.brightness * 100)) }
                ScSlider {
                    width: parent.width
                    from: 0.2
                    to: 1
                    stepSize: 0.05
                    value: reader.brightness
                    onMoved: reader.setOpt("readerBrightness", value)
                }
                Heading { text: qsTr("Warmth · %1%").arg(Math.round(reader.warmth * 100)) }
                ScSlider {
                    width: parent.width
                    from: 0
                    to: 1
                    stepSize: 0.05
                    value: reader.warmth
                    onMoved: reader.setOpt("readerWarmth", value)
                }
                Row {
                    spacing: 10
                    Toggle {
                        checked: reader.opt("readerGrey", false) === true
                        onToggled: reader.setOpt("readerGrey", checked)
                    }
                    Label { text: qsTr("Greyscale") }
                }
                Row {
                    spacing: 10
                    Toggle {
                        checked: reader.opt("readerInvert", false) === true
                        onToggled: reader.setOpt("readerInvert", checked)
                    }
                    Label { text: qsTr("Invert colours") }
                }
                // Faded scans: darker lines on whiter paper.
                Heading { text: qsTr("Contrast") }
                Segmented {
                    width: parent.width
                    fill: true
                    options: [{ value: 0, label: qsTr("Off") }, { value: 1, label: qsTr("Light") }, { value: 2, label: qsTr("Strong") }]
                    value: Number(reader.opt("readerContrast", 0)) || 0
                    onPicked: (v) => reader.setOpt("readerContrast", v)
                }
                // Small scans, enlarged: sharper lines (resources/shaders/panel.frag).
                Heading { text: qsTr("Sharpen small scans") }
                Segmented {
                    width: parent.width
                    fill: true
                    options: [{ value: 0, label: qsTr("Off") }, { value: 0.35, label: qsTr("Light") }, { value: 0.75, label: qsTr("Strong") }]
                    value: reader.sharpen >= 0.6 ? 0.75 : reader.sharpen > 0 ? 0.35 : 0
                    onPicked: (v) => reader.setOpt("readerSharpen", v)
                }
                // Computers: downloads enlarged twice with waifu2x (OnDevice).
                Row {
                    id: upscaleRow
                    visible: OnDevice.available
                    spacing: 10
                    Toggle {
                        id: upscaleToggle
                        checked: reader.opt("readerUpscale", false) === true
                        onToggled: {
                            reader.setOpt("readerUpscale", checked)
                            if (checked && !OnDevice.upscalerInstalled()) {
                                upscaleInstall.task = OnDevice.installUpscaler()
                                Router.toast(qsTr("Downloading the upscaler (about 15 MB the first time)…"), "info")
                            }
                        }
                    }
                    Label {
                        width: upscaleRow.parent.width - upscaleToggle.width - upscaleRow.spacing
                        wrapMode: Text.Wrap
                        text: qsTr("Enlarge downloaded pages (sharper; slower downloads)")
                    }
                    Connections {
                        id: upscaleInstall
                        property var task: null
                        target: task
                        function onFinished() { Router.toast(qsTr("Chapters downloaded from now on are enlarged."), "success") }
                        function onFailed(error) { Router.toast(error, "error") }
                    }
                }

                Rectangle { width: parent.width; height: 1; color: "#2a2a30" }
                Heading { text: qsTr("Taps") }
                Select {
                    width: parent.width
                    Accessible.name: qsTr("Tap zones")
                    model: reader.tapZoneOptions
                    value: reader.tapZones
                    onPicked: (v) => reader.setOpt("readerTapZones", v)
                }
                Select {
                    width: parent.width
                    visible: reader.tapZones !== "off"
                    Accessible.name: qsTr("Flip the tap zones")
                    model: reader.tapInvertOptions
                    value: reader.tapInvert
                    onPicked: (v) => reader.setOpt("readerTapInvert", v)
                }
                Row {
                    visible: reader.mode === "strip" && reader.tapZones !== "off"
                    spacing: 10
                    Toggle {
                        checked: reader.stripTaps
                        onToggled: reader.setOpt("readerStripTaps", checked)
                    }
                    Label { text: qsTr("Tap zones in the vertical strip") }
                }
                Row {
                    visible: App.platform === "android"
                    spacing: 10
                    Toggle {
                        checked: reader.volumeKeys
                        onToggled: reader.setOpt("readerVolumeKeys", checked)
                    }
                    Label { text: qsTr("Volume keys turn pages") }
                }

                Rectangle { width: parent.width; height: 1; color: "#2a2a30" }
                Heading { text: qsTr("Page progress bar") }
                Segmented {
                    width: parent.width
                    fill: true
                    options: [{ value: true, label: qsTr("Always") }, { value: "controls", label: qsTr("With controls") }, { value: false, label: qsTr("Off") }]
                    value: rail.mode
                    onPicked: (v) => App.setSetting("readerProgressBar", v)
                }
                Segmented {
                    width: parent.width
                    fill: true
                    visible: rail.mode !== false
                    options: [{ value: 3, label: qsTr("Thin") }, { value: 6, label: qsTr("Medium") }, { value: 10, label: qsTr("Thick") }]
                    value: rail.thickness
                    onPicked: (v) => App.setSetting("readerProgressWidth", v)
                }
                Segmented {
                    width: parent.width
                    fill: true
                    visible: rail.mode !== false
                    options: [{ value: "segments", label: qsTr("Pages") }, { value: "line", label: qsTr("Line") }, { value: "floating", label: qsTr("Floating") }]
                    value: App.settings.readerProgressLook || "segments"
                    onPicked: (v) => App.setSetting("readerProgressLook", v)
                }
                Segmented {
                    width: parent.width
                    fill: true
                    visible: rail.mode !== false
                    options: [{ value: "left", label: qsTr("Left") }, { value: "right", label: qsTr("Right") }, { value: "bottom", label: qsTr("Bottom") }]
                    value: App.settings.readerProgressEdge || "left"
                    onPicked: (v) => App.setSetting("readerProgressEdge", v)
                }
                Row {
                    visible: reader.mode === "strip"
                    spacing: 10
                    Toggle {
                        checked: App.settings.readerStripBar !== false
                        onToggled: App.setSetting("readerStripBar", checked)
                    }
                    Label { text: qsTranslate("ReadingSettings", "Scroll bar in the vertical strip") }
                }
                Row {
                    spacing: 10
                    Toggle {
                        checked: fullScreen.fullScreen
                        onToggled: if (checked !== fullScreen.fullScreen) fullScreen.toggle()
                    }
                    Label { text: qsTr("Full screen") }
                }
                // Key profiles (Settings → Keyboard), once there are any.
                Rectangle { visible: keysSelect.visible; width: parent.width; height: 1; color: "#2a2a30" }
                Heading { visible: keysSelect.visible; text: qsTr("Keys") }
                Select {
                    id: keysSelect
                    visible: !!reader.series.id && Keymap.profileNames.length > 0
                    width: parent.width
                    Accessible.name: qsTr("Keys for this series")
                    model: [{ value: "", label: qsTr("Everyday keys") }].concat(Keymap.profileNames.map(n => ({ value: n, label: n })))
                    value: reader.keyProfile
                    onPicked: (v) => reader.setKeyProfile(v)
                }
                Rectangle { width: parent.width; height: 1; color: "#2a2a30" }
                Row {
                    visible: !!reader.series.id
                    spacing: 10
                    Toggle {
                        checked: reader.seriesPrefs !== null
                        onToggled: reader.setSeriesOnly(checked)
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text { text: qsTr("Only for this series"); color: "#d4d4d8"; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
                        Text { text: qsTr("Keeps these settings for %1 alone").arg(reader.series.title || qsTr("it")); width: 230; elide: Text.ElideRight; color: "#8a8a92"; font.family: Theme.fontSans; font.pixelSize: Theme.textXs + 1 }
                    }
                }
            }
        }
    }

    Rectangle {
        id: einkFlashCover
        anchors.fill: parent
        z: 1000
        color: "black"
        visible: einkFlash.running
    }
    Timer { id: einkFlash; interval: 120 }
    // Auto-scroll running: pause, slower and faster, by the thumb.
    Rectangle {
        id: autoPill
        z: 60
        visible: opacity > 0
        opacity: reader.autoScrolling || autoPause.running ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - 28 - reader.insetBottom - (reader.controlsShown ? 56 : 0)
        Behavior on y { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
        width: autoRow.width + 12
        height: 44
        radius: 22
        color: "#e6151517"
        border.width: 1
        border.color: "#2a2a30"
        // Paused from here: the pill stays a moment to start it again.
        Timer { id: autoPause; interval: 4000 }
        Row {
            id: autoRow
            anchors.centerIn: parent
            spacing: 2
            IconButton { iconName: "minus"; iconColor: "white"; tip: qsTr("Slower"); onClicked: reader.setAutoSpeed(reader.autoSpeed - 1) }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 34
                horizontalAlignment: Text.AlignHCenter
                text: reader.autoSpeed
                color: "#e4e4e7"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.DemiBold
            }
            IconButton { iconName: "plus"; iconColor: "white"; tip: qsTr("Faster"); onClicked: reader.setAutoSpeed(reader.autoSpeed + 1) }
            IconButton {
                iconName: reader.autoScrolling ? "pause" : "play"
                iconColor: "white"
                tip: reader.autoScrolling ? qsTr("Pause auto-scroll") : qsTr("Auto-scroll")
                onClicked: {
                    reader.autoScrolling = !reader.autoScrolling
                    if (!reader.autoScrolling) autoPause.restart()
                }
            }
        }
    }
}
