import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Per-section navigation stack. Pages slide a little and hand over: the old
// one fades out before the new one fades in. In the Retro
// mode pages turn like a door about the screen's left edge instead
// (Windows Phone's turnstile): the old one swings away, the new one in.
StackView {
    id: stack
    property string initial
    // A page whose picture goes up under the status bar (`overTop`); the
    // others keep to their place.
    readonly property bool reaching: !!currentItem && currentItem.overTop === true
    clip: !reaching

    // Pushing a URL in onCompleted builds the entire first page in that
    // frame, even inside an asynchronous section loader. Incubate the
    // page itself for later phone tabs. The stack retains its root page.
    property bool deferInitial: false
    readonly property bool initialLoading: firstPage.status === Loader.Loading
    Loader {
        id: firstPage
        anchors.fill: parent
        asynchronous: true
        onLoaded: stack.push(item, {}, StackView.Immediate)
    }
    Component.onCompleted: {
        if (!initial) return
        const url = Qt.resolvedUrl("../" + initial)
        if (deferInitial) firstPage.source = url
        else push(url, {}, StackView.Immediate)
    }

    // A TV's remote: a page that opens takes the focus (its main action,
    // else its first control), and going back gives it to the control
    // that opened the page. Qt left it on the page that went, and the
    // remote did nothing.
    property int tvDepth: 0
    property var tvOpeners: []
    function tvShown() {
        if (!App.tv) return
        // (The page has taken the focus by now: the control it came from.)
        if (depth > tvDepth && Router.shell) tvOpeners[depth - 2] = Router.shell.lastControl()
        else if (depth < tvDepth) tvOpeners.length = Math.max(0, depth - 1)
        tvDepth = depth
        tvFocus.tries = 0
        tvFocus.restart()
    }
    Timer {
        id: tvFocus
        interval: tries === 0 ? Motion.normal + 80 : 250
        // Watched for about three seconds: a page still being built (a TV
        // builds its buttons a moment later), or one that rebuilds them as
        // its data comes (the series page's header took the focus along).
        property int tries: 0
        onTriggered: {
            if (stack.busy) { restart(); return }
            if (!Router.shell || !stack.currentItem) return
            Router.shell.focusPage(stack, stack.currentItem, tries === 0 ? stack.tvOpeners[stack.depth - 1] || null : null)
            if (++tries < 12) restart()
        }
    }

    // The turnstile's doors. A transition only animates its item's own
    // properties, so each page gets one as a transform while it turns. The
    // page comes from the transition itself (ViewTransition.item): StackView
    // starts the transitions before it changes currentItem, so a door hung
    // from currentItem went on the page before (2.12.x: the old page jumped
    // to the end angle and the new one appeared flat, a single frame).
    Rotation { id: inTurn; origin.x: 0; origin.y: stack.height / 2; axis { x: 0; y: 1; z: 0 } }
    Rotation { id: outTurn; origin.x: 0; origin.y: stack.height / 2; axis { x: 0; y: 1; z: 0 } }
    function hinge(item, door, angle) {
        door.angle = angle
        if (item) item.transform = [door]
    }
    // Once nothing moves, every page is flat and the current one shown,
    // however the turns ended (finished, or cut short by the next push).
    function settle() {
        for (let i = 0; i < depth; ++i) {
            const item = get(i, StackView.DontLoad)
            if (item) item.transform = []
        }
        if (currentItem) { currentItem.opacity = 1; currentItem.y = 0; currentItem.z = 0; currentItem.scale = 1 }
        grower.visible = false
        inTurn.angle = 0
        outTurn.angle = 0
    }
    // Back pressed before a page had finished coming in: it leaves from where
    // it is, instead of jumping to its place first.
    property bool midway: false
    function goBack() {
        midway = busy
        pop()
    }
    onBusyChanged: if (!busy) { settle(); midway = false; pruneOrigins() }
    // Immediate changes run no transition (and busy never changes).
    onCurrentItemChanged: {
        if (!busy) { settle(); pruneOrigins() }
        tvShown()
    }

    // Forward: the old page swings away into the screen, the new one comes
    // in from the other side. Back: the other way round.
    Transition {
        id: turnForwardIn
        SequentialAnimation {
            ScriptAction { script: stack.hinge(turnForwardIn.ViewTransition.item, inTurn, -80) }
            PropertyAction { property: "opacity"; value: 0 }
            PauseAnimation { duration: Motion.fast }
            PropertyAction { property: "opacity"; value: 1 }
            NumberAnimation { target: inTurn; property: "angle"; from: -80; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic }
        }
    }
    Transition {
        id: turnForwardOut
        SequentialAnimation {
            ScriptAction { script: stack.hinge(turnForwardOut.ViewTransition.item, outTurn, 0) }
            NumberAnimation { target: outTurn; property: "angle"; from: 0; to: 60; duration: Motion.fast; easing.type: Easing.InCubic }
            PropertyAction { property: "opacity"; value: 0 }
        }
    }
    Transition {
        id: turnBackIn
        SequentialAnimation {
            ScriptAction { script: stack.hinge(turnBackIn.ViewTransition.item, inTurn, 60) }
            PropertyAction { property: "opacity"; value: 0 }
            PauseAnimation { duration: Motion.fast }
            PropertyAction { property: "opacity"; value: 1 }
            NumberAnimation { target: inTurn; property: "angle"; from: 60; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic }
        }
    }
    Transition {
        id: turnBackOut
        SequentialAnimation {
            ScriptAction { script: stack.hinge(turnBackOut.ViewTransition.item, outTurn, 0) }
            NumberAnimation { target: outTurn; property: "angle"; from: 0; to: -80; duration: Motion.fast; easing.type: Easing.InCubic }
            PropertyAction { property: "opacity"; value: 0 }
        }
    }

    Transition {
        id: slideIn
        ParallelAnimation {
            SequentialAnimation {
                PropertyAction { property: "opacity"; value: 0 }
                PauseAnimation { duration: Motion.arriveDelay }
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.arrive; easing.type: Easing.OutCubic }
            }
            NumberAnimation { property: "x"; from: 48; to: 0; duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
        }
    }
    Transition {
        id: slideOut
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Motion.leave }
            NumberAnimation { property: "x"; from: 0; to: -28; duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
        }
    }
    Transition {
        id: slideBackIn
        SequentialAnimation {
            ScriptAction {
                script: {
                    const page = slideBackIn.ViewTransition.item
                    if (stack.midway || !page) return
                    page.opacity = 0
                    page.x = -28
                }
            }
            ParallelAnimation {
                SequentialAnimation {
                    PauseAnimation { duration: Motion.arriveDelay }
                    NumberAnimation { property: "opacity"; to: 1; duration: Motion.arrive; easing.type: Easing.OutCubic }
                }
                NumberAnimation { property: "x"; to: 0; duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
            }
        }
    }
    Transition {
        id: slideBackOut
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0; duration: Motion.leave }
            NumberAnimation { property: "x"; to: 48; duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.accelerate }
        }
    }
    Transition {
        id: fadeIn
        SequentialAnimation {
            PropertyAction { property: "x"; value: 0 }
            PropertyAction { property: "opacity"; value: 0 }
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.arrive; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.smoothFadeIn }
        }
    }
    Transition {
        id: fadeOut
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Motion.leave; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.smoothFadeOut }
    }
    Transition {
        id: minimalIn
        SequentialAnimation {
            PropertyAction { property: "x"; value: 0 }
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast; easing.type: Easing.OutQuad }
        }
    }
    Transition {
        id: minimalOut
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Math.round(Motion.fast * 0.6); easing.type: Easing.InQuad }
    }
    Transition {
        id: fadeBackIn
        SequentialAnimation {
            ScriptAction {
                script: {
                    const item = fadeBackIn.ViewTransition.item
                    if (stack.midway || !item) return
                    item.x = 0
                    item.opacity = 0
                }
            }
            NumberAnimation { property: "opacity"; to: 1; duration: Motion.arrive; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.smoothFadeIn }
        }
    }
    Transition {
        id: fadeBackOut
        NumberAnimation { property: "opacity"; to: 0; duration: Motion.leave; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.smoothFadeOut }
    }
    Transition {
        id: minimalBackIn
        SequentialAnimation {
            ScriptAction {
                script: {
                    const item = minimalBackIn.ViewTransition.item
                    if (stack.midway || !item) return
                    item.x = 0
                    item.opacity = 0
                }
            }
            NumberAnimation { property: "opacity"; to: 1; duration: Motion.fast; easing.type: Easing.OutQuad }
        }
    }
    Transition {
        id: minimalBackOut
        NumberAnimation { property: "opacity"; to: 0; duration: Math.round(Motion.fast * 0.6); easing.type: Easing.InQuad }
    }
    Transition {
        id: scaleIn
        ParallelAnimation {
            PropertyAction { property: "x"; value: 0 }
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.arrive; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
        }
    }
    Transition {
        id: scaleOut
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 1; to: 0; duration: Motion.leave; easing.type: Easing.InQuad }
            NumberAnimation { property: "scale"; from: 1; to: 1.02; duration: Motion.leave; easing.type: Easing.InQuad }
        }
    }
    Transition {
        id: scaleBackIn
        SequentialAnimation {
            ScriptAction {
                script: {
                    const item = scaleBackIn.ViewTransition.item
                    if (stack.midway || !item) return
                    item.x = 0
                    item.opacity = 0
                    item.scale = 1.02
                }
            }
            ParallelAnimation {
                NumberAnimation { property: "opacity"; to: 1; duration: Motion.arrive; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
            }
        }
    }
    Transition {
        id: scaleBackOut
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0; duration: Motion.leave; easing.type: Easing.InQuad }
            NumberAnimation { property: "scale"; to: 0.96; duration: Motion.leave; easing.type: Easing.InQuad }
        }
    }
    Transition {
        id: noneIn
        SequentialAnimation {
            PropertyAction { property: "x"; value: 0 }
            PropertyAction { property: "scale"; value: 1 }
            PropertyAction { property: "opacity"; value: 1 }
        }
    }
    Transition {
        id: noneOut
        PropertyAction { property: "opacity"; value: 0 }
    }
    Transition {
        id: noneBackIn
        SequentialAnimation {
            PropertyAction { property: "x"; value: 0 }
            PropertyAction { property: "scale"; value: 1 }
            PropertyAction { property: "opacity"; value: 1 }
        }
    }
    Transition {
        id: noneBackOut
        PropertyAction { property: "opacity"; value: 0 }
    }

    // ------------------------------------------------------------ back swipe
    // The page follows the finger and shows the one it came from behind it.
    // Over a flat background it moves aside on a sheet of its own; over a
    // picture or glass, which both pages are clear to, it fades out as the
    // other comes (neither is ever seen through the other).
    readonly property bool canPeek: depth > 1 && !busy && !turnstile && !Motion.reduced && !letting.running
    property bool peeking: false
    readonly property bool peekSolid: !Theme.glass && !Theme.layered
    // iPhone: it goes all the way with the finger, as pages do there.
    readonly property bool peekWhole: App.platform === "ios"
    // How much of it is gone, 0 to 1.
    readonly property real peekGone: peekWhole ? peekAt + (1 - peekAt) * peekOut : peekOut
    property Item peekPage: null
    property Item peekUnder: null
    property int peekSide: 1
    property real peekAt: 0
    // Let go: the rest of the way out.
    property real peekOut: 0
    function peekStart(fromRight) {
        if (!canPeek) return false
        letting.stop()
        peekSide = fromRight ? -1 : 1
        peekPage = currentItem
        peekUnder = get(depth - 2)
        peekAt = 0
        peekOut = 0
        peeking = true
        if (peekSolid) { peekPage.z = 3; peekUnder.opacity = 1 }
        peekUnder.visible = true
        peekPlace()
        return true
    }
    function peekPlace() {
        if (!peeking || !peekPage || !peekUnder) return
        const p = peekAt
        if (peekSolid && peekWhole) {
            const q = p + (1 - p) * peekOut
            peekPage.x = peekSide * width * q
            peekUnder.x = -peekSide * width * 0.3 * (1 - q)
        } else if (peekSolid) {
            peekPage.scale = 1 - 0.08 * p
            peekPage.x = peekSide * width * (0.16 * p + 0.84 * peekOut)
            peekPage.opacity = 1 - peekOut
            peekUnder.x = -peekSide * width * 0.06 * (1 - Math.max(p, peekOut))
        } else {
            const q = Math.max(p, peekOut)
            peekPage.x = peekSide * 48 * q
            peekPage.opacity = Math.max(0, 1 - q * 2.2)
            peekUnder.x = -peekSide * 28 * (1 - q)
            peekUnder.opacity = Math.max(0, (q - 0.45) / 0.55)
        }
    }
    onPeekAtChanged: peekPlace()
    onPeekOutChanged: peekPlace()
    // Taken back: the page returns. Let go: it leaves, and is gone.
    function peekEnd(leave) {
        if (!peeking) return
        letting.leave = leave
        letting.restart()
    }
    function peekClear() {
        letting.stop()
        if (!peeking) return
        const page = peekPage, under = peekUnder
        peeking = false
        peekPage = null
        peekUnder = null
        if (page) { page.x = 0; page.scale = 1; page.opacity = 1; page.z = 0 }
        if (under && under !== currentItem) { under.visible = false; under.opacity = 0 }
        if (under) under.x = 0
        pruneOrigins()
    }
    ParallelAnimation {
        id: letting
        property bool leave: false
        NumberAnimation { target: stack; property: "peekAt"; to: letting.leave ? 1 : 0; duration: Motion.normal; easing.type: Easing.OutCubic }
        NumberAnimation { target: stack; property: "peekOut"; to: letting.leave ? 1 : 0; duration: Motion.normal; easing.type: Easing.OutCubic }
        onFinished: {
            const page = stack.peekPage, gone = leave && !!page && page === stack.currentItem
            if (gone) {
                // (Not drawn once more in its old place on its way out.)
                stack.peeking = false
                stack.peekPage = null
                page.visible = false
                const under = stack.peekUnder
                stack.peekUnder = null
                stack.pop(StackView.Immediate)
                stack.pruneOrigins()
                if (under) { under.x = 0; under.opacity = 1; under.visible = true }
            } else {
                stack.peekClear()
            }
        }
    }
    // The page behind, dimmed; and the sheet the moving one is on.
    Rectangle {
        visible: stack.peeking && stack.peekSolid
        z: 1
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, (Theme.dark ? 0.4 : 0.16) * (1 - stack.peekGone))
    }
    Rectangle {
        visible: stack.peeking && stack.peekSolid
        z: 2
        x: stack.peekPage ? stack.peekPage.x - 1 : 0
        width: parent.width + 2
        height: parent.height
        scale: stack.peekPage ? stack.peekPage.scale : 1
        opacity: stack.peekPage ? stack.peekPage.opacity : 0
        color: Theme.bg
        border.width: 1
        border.color: Theme.border
    }

    // ------------------------------------------------------------ grow
    // A page opened from a control (Settings' categories on a phone) grows
    // out of it: the control's card stretches to the whole page while the
    // page fades in over it, and going back folds it into the card again.
    // Only the card's outline moves (one rectangle), so it costs next to
    // nothing; the pages themselves only fade.
    property Item growFrom: null
    // Each grown page's control (pages that slid in have none).
    property var originOf: new Map()
    property int growRevision: 0
    function pruneOrigins() {
        if (originOf.size === 0) return
        const alive = new Set()
        for (let i = 0; i < depth; ++i) {
            const it = get(i, StackView.DontLoad)
            if (it) alive.add(it)
        }
        let removed = false
        originOf.forEach((_origin, item) => {
            if (!alive.has(item)) {
                originOf.delete(item)
                removed = true
            }
        })
        if (removed) growRevision++
    }
    function pushFrom(origin, url, props) {
        growFrom = growing && origin && origin.visible ? origin : null
        grower.origin = growFrom
        const item = push(url, props || {})
        if (item && growFrom) originOf.set(item, growFrom)
        growFrom = null
        growRevision++
    }
    readonly property bool growing: !Theme.retro && !Motion.reduced && Motion.transitionStyle !== "none"
    // The page shown grew from a control still there: back folds it in.
    readonly property Item growBack: {
        growRevision
        const o = growing && currentItem ? originOf.get(currentItem) : null
        return o && o.width > 0 ? o : null
    }
    function growStart(origin, item, opening) {
        if (!origin || !(origin.width > 0)) return
        const r = origin.mapToItem(stack, 0, 0, origin.width, origin.height)
        // Half open: it closes from there.
        const half = !opening && midway && grower.visible
        grower.from = r
        grower.fromRadius = origin.radius !== undefined ? origin.radius : 22
        grower.fromColor = origin.growColor !== undefined ? origin.growColor : Theme.surface
        grower.border.width = Theme.glass ? 0 : 1
        if (opening) {
            grower.x = r.x; grower.y = r.y; grower.width = r.width; grower.height = r.height
            grower.radius = grower.fromRadius
            // Clear at first: the tile's own face fades under it.
            grower.color = Theme.alpha(grower.fromColor, 0)
        } else if (!half) {
            grower.x = 0; grower.y = 0; grower.width = stack.width; grower.height = stack.height
            grower.radius = 0
            grower.color = Theme.alpha(grower.fromColor, 0)
        }
        // The page over the card, the card over the page left behind.
        grower.z = 1
        if (item) item.z = 2
        grower.opacity = 1
        grower.visible = true
    }
    function growEnd(item, closing) {
        grower.visible = false
        if (item) item.z = 0
        if (closing && item) { originOf.delete(item); growRevision++ }
    }
    Rectangle {
        id: grower
        visible: false
        property Item origin: null
        property rect from
        property real fromRadius: 22
        property color fromColor: Theme.surface
        // The border goes with the card's fill (no frame left round the page).
        border.color: Qt.rgba(Theme.border.r, Theme.border.g, Theme.border.b, Theme.border.a * (fromColor.a > 0 ? Math.min(1, color.a / fromColor.a) : 0))
        border.width: 1
    }
    readonly property int growLength: Motion.ms(460)
    Transition {
        id: growIn
        SequentialAnimation {
            ScriptAction { script: stack.growStart(grower.origin, growIn.ViewTransition.item, true) }
            ParallelAnimation {
                NumberAnimation { target: grower; property: "x"; to: 0; duration: stack.growLength; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                NumberAnimation { target: grower; property: "y"; to: 0; duration: stack.growLength; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                NumberAnimation { target: grower; property: "width"; to: stack.width; duration: stack.growLength; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                NumberAnimation { target: grower; property: "height"; to: stack.height; duration: stack.growLength; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                NumberAnimation { target: grower; property: "radius"; to: 0; duration: stack.growLength; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                SequentialAnimation {
                    ColorAnimation { target: grower; property: "color"; to: grower.fromColor; duration: stack.growLength * 0.2; easing.type: Easing.OutCubic }
                    PauseAnimation { duration: stack.growLength * 0.15 }
                    ColorAnimation { target: grower; property: "color"; to: Theme.alpha(grower.fromColor, 0); duration: stack.growLength * 0.65; easing.type: Easing.InOutQuad }
                }
                SequentialAnimation {
                    PropertyAction { property: "opacity"; value: 0 }
                    PauseAnimation { duration: stack.growLength * 0.22 }
                    NumberAnimation { property: "opacity"; to: 1; duration: stack.growLength * 0.6; easing.type: Easing.OutCubic }
                }
                NumberAnimation { property: "y"; from: 36; to: 0; duration: stack.growLength; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
            }
            ScriptAction { script: stack.growEnd(growIn.ViewTransition.item) }
        }
    }
    // The page left behind stays while the card grows over it, then goes.
    Transition {
        id: growUnder
        SequentialAnimation {
            PauseAnimation { duration: stack.growLength * 0.3 }
            NumberAnimation { property: "opacity"; to: 0; duration: stack.growLength * 0.45; easing.type: Easing.OutCubic }
        }
    }
    Transition {
        id: shrinkOut
        SequentialAnimation {
            ScriptAction { script: stack.growStart(stack.originOf.get(shrinkOut.ViewTransition.item), shrinkOut.ViewTransition.item, false) }
            ParallelAnimation {
                NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast; easing.type: Easing.OutCubic }
                NumberAnimation { property: "y"; to: 28; duration: stack.growLength * 0.7; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                NumberAnimation { target: grower; property: "x"; to: grower.from.x; duration: stack.growLength * 0.8; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                NumberAnimation { target: grower; property: "y"; to: grower.from.y; duration: stack.growLength * 0.8; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                NumberAnimation { target: grower; property: "width"; to: grower.from.width; duration: stack.growLength * 0.8; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                NumberAnimation { target: grower; property: "height"; to: grower.from.height; duration: stack.growLength * 0.8; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                NumberAnimation { target: grower; property: "radius"; to: grower.fromRadius; duration: stack.growLength * 0.8; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                // Settled on the tile: the card clears and the tile's face shows again.
                SequentialAnimation {
                    ColorAnimation { target: grower; property: "color"; to: grower.fromColor; duration: stack.growLength * 0.4; easing.type: Easing.OutCubic }
                    PauseAnimation { duration: stack.growLength * 0.25 }
                    NumberAnimation { target: grower; property: "opacity"; to: 0; duration: stack.growLength * 0.25; easing.type: Easing.InOutQuad }
                }
            }
            ScriptAction { script: stack.growEnd(shrinkOut.ViewTransition.item, true) }
        }
    }
    Transition {
        id: growReturn
        SequentialAnimation {
            ScriptAction { script: if (!stack.midway && growReturn.ViewTransition.item) growReturn.ViewTransition.item.opacity = 0 }
            PauseAnimation { duration: Motion.fast * 0.5 }
            NumberAnimation { property: "opacity"; to: 1; duration: stack.growLength * 0.45; easing.type: Easing.OutCubic }
        }
    }

    readonly property bool turnstile: Theme.retro && !Motion.reduced
    pushEnter: turnstile ? turnForwardIn : growFrom ? growIn : Motion.transitionStyle === "none" ? noneIn : Motion.transitionStyle === "scale" ? scaleIn : Motion.transitionStyle === "fade" ? fadeIn : Motion.transitionStyle === "minimal" ? minimalIn : slideIn
    pushExit: turnstile ? turnForwardOut : growFrom ? growUnder : Motion.transitionStyle === "none" ? noneOut : Motion.transitionStyle === "scale" ? scaleOut : Motion.transitionStyle === "fade" ? fadeOut : Motion.transitionStyle === "minimal" ? minimalOut : slideOut
    popEnter: turnstile ? turnBackIn : growBack ? growReturn : Motion.transitionStyle === "none" ? noneBackIn : Motion.transitionStyle === "scale" ? scaleBackIn : Motion.transitionStyle === "fade" ? fadeBackIn : Motion.transitionStyle === "minimal" ? minimalBackIn : slideBackIn
    popExit: turnstile ? turnBackOut : growBack ? shrinkOut : Motion.transitionStyle === "none" ? noneBackOut : Motion.transitionStyle === "scale" ? scaleBackOut : Motion.transitionStyle === "fade" ? fadeBackOut : Motion.transitionStyle === "minimal" ? minimalBackOut : slideBackOut
    replaceEnter: pushEnter
    replaceExit: pushExit
}
