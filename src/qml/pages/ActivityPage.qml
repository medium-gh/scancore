import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The time spent here on every synced device, and what it went to: a week in
// seven bars, a month as its calendar or a year of small months, one day of
// it at a touch, one kind at a touch of its tile, and the titles (or songs)
// most of it went to.
Item {
    id: page
    // "week", "month" or "year": the one with `day` in it ("" for now).
    property string span: "week"
    property string day: ""
    // "", "comic", "novel", "anime" or "music".
    property string kind: ""
    // A day of it on its own.
    property string picked: ""
    property bool allTitles: false
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: false
    readonly property Flickable scroller: flick
    readonly property var keeps: ["span", "day", "kind"]
    // Time, or chapters and episodes.
    readonly property bool byTime: App.settings.activityMetric !== "units"

    // ------------------------------------------------ what is shown
    // (The last answer stays until the next is there.)
    property var look: null
    property var dayLook: null
    property var task: null
    property var dayTask: null
    readonly property var now: picked && dayLook && dayLook.start === picked ? dayLook : look
    readonly property bool ready: look !== null
    readonly property bool nothingEver: ready && look.ever.seconds < 60 && look.ever.units === 0
    function ask() {
        task = Activity.look(span, day)
        if (picked) dayTask = Activity.look("day", picked)
    }
    function pick(key) {
        picked = picked === key ? "" : key
        if (picked) dayTask = Activity.look("day", picked)
    }
    onSpanChanged: { picked = ""; Qt.callLater(ask) }
    onDayChanged: { picked = ""; Qt.callLater(ask) }
    onKindChanged: allTitles = false
    Component.onCompleted: ask()
    Connections {
        target: page.task
        function onFinished(result) { page.look = result }
    }
    Connections {
        target: page.dayTask
        function onFinished(result) { page.dayLook = result }
    }
    // It counts on while the app is open: only what goes on now is asked
    // for again, and only while the page is seen.
    property bool stale: false
    onVisibleChanged: if (visible && stale) { stale = false; ask() }
    readonly property int activityRevision: {
        App.dependOn(Activity.revision)
        return Activity.revision
    }
    onActivityRevisionChanged: {
        if (!page.visible) page.stale = true
        else if (!page.look || page.look.now) refresh.restart()
    }
    Timer { id: refresh; interval: 1500; onTriggered: page.ask() }

    readonly property var kinds: [
        { key: "comic", name: qsTr("Comics"), icon: "book-open" }, { key: "anime", name: qsTranslate("ShowsPage", "Shows"), icon: "tv" },
        { key: "music", name: qsTr("Music"), icon: "music" }, { key: "novel", name: qsTr("Novels"), icon: "book-text" }]
    // One kind of a day or a span; and all that is looked at. (Songs are
    // time, but nothing that is finished as a chapter is.)
    // (Less than a minute is nothing yet.)
    function part(one, key) { return !one ? 0 : !byTime ? one[key].units : one[key].seconds >= 60 ? one[key].seconds : 0 }
    function worth(one) {
        if (!one) return 0
        if (kind) return part(one, kind)
        let sum = 0
        for (const k of kinds) if (byTime || k.key !== "music") sum += part(one, k.key)
        return sum
    }
    readonly property var shown: now ? now.total : null
    readonly property var days: look ? look.days : []
    readonly property string today: isoDay(new Date())

    // ------------------------------------------------ words
    function isoDay(d) { return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0") }
    function dateOf(key) { const p = key.split("-"); return new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2])) }
    function count(n) { return Number(n).toLocaleString(Router.locale, "f", 0) }
    function duration(seconds) {
        const all = Math.round(Math.max(0, seconds || 0) / 60), h = Math.floor(all / 60), m = all % 60
        return h >= 100 || (h > 0 && m === 0) ? qsTr("%1 h").arg(count(h)) : h > 0 ? qsTr("%1 h %2 m").arg(h).arg(m) : qsTr("%1 m").arg(m)
    }
    function chapters(n) { return n === 1 ? qsTr("1 chapter") : qsTr("%1 chapters").arg(count(n)) }
    function episodes(n) { return n === 1 ? qsTr("1 episode") : qsTr("%1 episodes").arg(count(n)) }
    function songs(n) { return n === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(count(n)) }
    function units(key, n) { return !n ? "" : key === "anime" ? episodes(n) : key === "music" ? songs(n) : chapters(n) }
    function valueText(one) { const v = worth(one); return byTime ? duration(v) : count(v) }
    function dayName(key) {
        if (key === today) return qsTr("Today")
        const d = dateOf(key)
        return Router.dayText(d, "w")
    }
    readonly property string when: {
        if (!look) return ""
        if (now.span === "day") return dayName(now.start)
        const a = dateOf(look.start), b = dateOf(look.end), l = Router.locale, here = new Date().getFullYear()
        if (look.span === "year") return String(a.getFullYear())
        if (look.span === "month") return l.standaloneMonthName(a.getMonth()) + (a.getFullYear() === here ? "" : " " + a.getFullYear())
        // "21 – 27 December", where the day comes first.
        const end = Router.dayText(b)
        return (a.getMonth() === b.getMonth() && /^\d+\D*(\d{4}\D*)?$/.test(end) ? String(a.getDate()) : Router.dayText(a)) + " – " + end
    }
    readonly property string under: {
        if (!shown) return ""
        const parts = []
        if (byTime) {
            if (!kind) parts.push(units("comic", shown.comic.units + shown.novel.units), units("anime", shown.anime.units))
            else parts.push(units(kind, shown[kind].units))
        } else {
            if (!kind) parts.push(units("comic", shown.comic.units + shown.novel.units), units("anime", shown.anime.units))
            const s = kind ? shown[kind].seconds : shown.comic.seconds + shown.novel.seconds + shown.anime.seconds
            if (s >= 60) parts.push(duration(s))
        }
        if (now.span === "day" && worth(shown) === 0) return qsTr("Nothing that day")
        if (look.span === "year" && now.span !== "day" && shown.days > 0) parts.push(shown.days === 1 ? qsTr("1 day") : qsTr("%1 days").arg(shown.days))
        if (change) parts.push(change)
        return parts.filter(Boolean).join(" · ")
    }
    // Beside the span before it, as far as that had come by now.
    readonly property string change: {
        if (!look || now.span === "day" || !look.before) return ""
        const was = worth(look.before), by = worth(look.total) - was
        if (was <= 0 || Math.abs(by) < (byTime ? 60 : 1)) return ""
        const much = !byTime ? count(Math.abs(by)) : Math.abs(by) >= 3600 ? qsTr("%1 h").arg(count(Math.round(Math.abs(by) / 3600))) : duration(Math.abs(by))
        if (look.span === "week") {
            if (look.now) return (by > 0 ? qsTr("%1 more than last week") : qsTr("%1 less than last week")).arg(much)
            return (by > 0 ? qsTr("%1 more than the week before") : qsTr("%1 less than the week before")).arg(much)
        }
        const a = dateOf(look.start)
        return (by > 0 ? qsTr("%1 more than %2") : qsTr("%1 less than %2")).arg(much)
            .arg(look.span === "year" ? a.getFullYear() - 1 : Router.locale.standaloneMonthName((a.getMonth() + 11) % 12))
    }

    // ------------------------------------------------ going through time
    function step(way) {
        if (!look || (way > 0 ? look.now : !look.earlier)) return
        const a = dateOf(look.start)
        const to = span === "week" ? new Date(a.getFullYear(), a.getMonth(), a.getDate() + 7 * way)
            : span === "month" ? new Date(a.getFullYear(), a.getMonth() + way, 1) : new Date(a.getFullYear() + way, 0, 1)
        arrive.side(way)
        day = isoDay(to)
    }
    // Five greys (or the reader's own colour), split at the quarters of the
    // days that had something.
    readonly property var steps: {
        if (!look || look.span === "week") return [1, 2, 3]
        const values = Array.from(days, worth).filter(v => v > 0).sort((a, b) => a - b)
        if (!values.length) return [1, 2, 3]
        const q = (f) => values[Math.min(values.length - 1, Math.floor(values.length * f))]
        return [q(0.25), q(0.5), q(0.75)]
    }
    function level(v) { return v <= 0 ? 0 : v <= steps[0] ? 1 : v <= steps[1] ? 2 : v <= steps[2] ? 3 : 4 }
    readonly property var tones: [Theme.alpha(Theme.text, 0.045), Theme.alpha(Theme.accent, 0.15), Theme.alpha(Theme.accent, 0.3), Theme.alpha(Theme.accent, 0.57), Theme.accent]

    readonly property bool wide: width >= 880
    readonly property real gutter: Theme.gutter
    readonly property real room: width - 2 * gutter
    readonly property real side: wide ? Math.min(596, Math.round((room - 36) * 0.61)) : room

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: board.height + 40 + GlassScene.clearance

        Item {
            id: board
            width: flick.width
            height: page.nothingEver ? empty.y + empty.height
                : (page.wide ? most.y + most.height : figures.y + figures.height)

            TabHead {
                id: head
                y: Theme.compact ? 0 : 20
                title: qsTr("Activity")
                RoundButton {
                    iconName: "copy"
                    tip: qsTr("Copy summary stats")
                    Accessible.name: tip
                    visible: page.ready && !page.nothingEver
                    onClicked: {
                        const t = page.shown || ({})
                        const comic = t.comic || ({})
                        const novel = t.novel || ({})
                        const anime = t.anime || ({})
                        const music = t.music || ({})
                        const cSec = Number(comic.seconds || 0)
                        const nSec = Number(novel.seconds || 0)
                        const aSec = Number(anime.seconds || 0)
                        const mSec = Number(music.seconds || 0)
                        const totalSeconds = cSec + nSec + aSec + mSec
                        const totalUnits = Number(comic.units || 0) + Number(novel.units || 0) + Number(anime.units || 0)
                        const ever = (page.look && page.look.ever) ? page.look.ever : ({})
                        const lines = [
                            qsTr("SCANCORE Activity (%1)").arg(page.when || page.span),
                            qsTr("Time: %1").arg(page.duration(totalSeconds)),
                            qsTr("Units: %1").arg(page.count(Math.round(totalUnits)))
                        ]
                        if (cSec >= 60 || Number(comic.units || 0) > 0) lines.push(qsTr("Comics: %1").arg(page.duration(cSec)))
                        if (aSec >= 60 || Number(anime.units || 0) > 0) lines.push(qsTranslate("ShowsPage", "Shows") + ": " + page.duration(aSec))
                        if (mSec >= 60 || Number(music.units || 0) > 0) lines.push(qsTr("Music: %1").arg(page.duration(mSec)))
                        if (nSec >= 60 || Number(novel.units || 0) > 0) lines.push(qsTr("Novels: %1").arg(page.duration(nSec)))
                        lines.push(qsTr("Streak: %1 days (best %2)").arg(Number(ever.streak || 0)).arg(Number(ever.longest || 0)))
                        App.copy(lines.join("\n"))
                        Router.toast(qsTr("Activity summary copied"), "success")
                    }
                }
                RoundButton {
                    iconName: "sparkles"
                    tip: qsTr("Wrapped")
                    Accessible.name: tip
                    onClicked: Router.openWrapped(new Date().getFullYear())
                }
                RoundButton {
                    iconName: "users"
                    tip: qsTr("Friends")
                    Accessible.name: tip
                    count: Social.waiting
                    onClicked: Router.openFriends()
                }
                RoundButton {
                    iconName: "gift"
                    tip: qsTr("Your ") + new Date().getFullYear()
                    Accessible.name: tip
                    onClicked: Router.push("pages/YearReview.qml", { year: new Date().getFullYear() })
                }
            }
            StateView {
                id: empty
                y: head.y + head.height
                width: parent.width
                within: flick
                end: 40
                task: page.look ? null : page.task
                empty: page.nothingEver
                emptyTitle: qsTr("Nothing yet")
                onRetry: page.ask()
            }

            // --------------------------------------------- the time itself
            Item {
                id: left
                x: page.gutter
                y: head.y + head.height + 8
                width: page.side
                height: frame.y + frame.height
                visible: page.ready && !page.nothingEver

                TitleWords {
                    id: words
                    width: Math.min(implicitWidth, parent.width - arrows.width - 8)
                    height: Math.round(44 * Math.max(1, Theme.textScale))
                    size: Math.round(20 * Theme.textScale)
                    options: [{ value: "week", label: qsTr("Week") }, { value: "month", label: qsTr("Month") }, { value: "year", label: qsTr("Year") }]
                    value: page.span
                    onPicked: (value) => { page.span = value; arrive.rise() }
                }
                Row {
                    id: arrows
                    anchors.right: parent.right
                    anchors.rightMargin: -10
                    anchors.verticalCenter: words.verticalCenter
                    IconButton {
                        diameter: 44
                        iconName: "chevron-left"
                        tip: qsTr("Earlier")
                        Accessible.name: tip
                        enabled: page.ready && page.look.earlier
                        opacity: enabled ? 1 : 0.35
                        onClicked: page.step(-1)
                    }
                    IconButton {
                        diameter: 44
                        iconName: "chevron-right"
                        tip: qsTr("Later")
                        Accessible.name: tip
                        enabled: page.ready && !page.look.now
                        opacity: enabled ? 1 : 0.35
                        onClicked: page.step(1)
                    }
                }

                Column {
                    id: hero
                    y: words.height + 12
                    width: parent.width
                    Text {
                        width: parent.width
                        text: page.when
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        elide: Text.ElideRight
                    }
                    // (Letters that stand above their line, as Hindi's do, keep clear of the one before.)
                    Item { width: 1; height: 4 + Math.max(0, Math.ceil(-inked.tightBoundingRect.y - figure.baselineOffset + 2)) }
                    TextMetrics { id: inked; font: figure.font; text: figure.text.replace(/[\d\s.,]+/g, "") }
                    Text {
                        id: figure
                        width: parent.width - way.width - 10
                        // It runs to what it is next.
                        property real value: page.worth(page.shown)
                        Behavior on value { enabled: page.ready && !Motion.reduced; NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
                        text: page.byTime ? page.duration(value) : page.count(Math.round(value))
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Math.round((page.wide ? 56 : 48) * Theme.textScale)
                        font.weight: Font.DemiBold
                        font.letterSpacing: -1
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 28
                    }
                    Item { width: 1; height: 5 }
                    Text {
                        width: parent.width
                        text: page.under
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        wrapMode: Text.Wrap
                        // (Its line is kept while it says nothing.)
                        height: Math.max(implicitHeight, Math.round(18 * Theme.textScale))
                    }
                    Item { width: 1; height: 10 }
                    Column {
                        id: dailyGoalBox
                        width: parent.width
                        spacing: 6
                        readonly property int goalMin: {
                            const v = Number(App.settings.activityGoalMin)
                            return isNaN(v) || v < 0 ? 0 : Math.min(480, Math.round(v))
                        }
                        readonly property int todaySec: {
                            if (!page.look || !page.look.days) return 0
                            const todayKey = Qt.formatDate(new Date(), "yyyy-MM-dd")
                            const arr = Array.from(page.look.days)
                            const hit = arr.find(d => d && d.key === todayKey)
                            if (!hit) return 0
                            const part = (k) => hit[k] ? Number(hit[k].seconds || 0) : 0
                            return part("comic") + part("novel") + part("anime") + part("music")
                        }
                        readonly property real ratio: goalMin > 0 ? Math.min(1, todaySec / (goalMin * 60)) : 0
                        Row {
                            width: parent.width
                            spacing: 6
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(80, parent.width - goalBtns.width - 6)
                                text: dailyGoalBox.goalMin > 0
                                    ? qsTr("Daily goal: %1 / %2 min").arg(Math.floor(dailyGoalBox.todaySec / 60)).arg(dailyGoalBox.goalMin)
                                    : qsTr("Daily goal: off")
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs
                                elide: Text.ElideRight
                            }
                            Row {
                                id: goalBtns
                                spacing: 2
                                IconButton {
                                    diameter: 26
                                    iconName: "minus"
                                    tip: qsTr("Decrease daily goal")
                                    enabled: dailyGoalBox.goalMin > 0
                                    onClicked: App.setSetting("activityGoalMin", Math.max(0, dailyGoalBox.goalMin - 15))
                                }
                                IconButton {
                                    diameter: 26
                                    iconName: "plus"
                                    tip: qsTr("Increase daily goal")
                                    enabled: dailyGoalBox.goalMin < 480
                                    onClicked: App.setSetting("activityGoalMin", Math.min(480, dailyGoalBox.goalMin + 15))
                                }
                            }
                        }
                        Rectangle {
                            visible: dailyGoalBox.goalMin > 0
                            width: parent.width
                            height: 6
                            radius: 3
                            color: Theme.mix(Theme.surface, Theme.text, 0.12)
                            Rectangle {
                                height: parent.height
                                width: Math.round(parent.width * dailyGoalBox.ratio)
                                radius: 3
                                color: dailyGoalBox.ratio >= 1 ? Theme.success : Theme.accent
                                Behavior on width { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                }
                // Time, or what was finished.
                Segmented {
                    id: way
                    anchors.right: parent.right
                    y: hero.y + figure.y + Math.round((figure.height - height) / 2)
                    options: [{ value: "time", icon: "clock", tip: qsTr("Time") }, { value: "units", icon: "check-check", tip: qsTr("Chapters and episodes") }]
                    value: page.byTime ? "time" : "units"
                    onPicked: (v) => App.setSetting("activityMetric", v)
                }

                // The chart. Its height goes from one kind to the other, and
                // what is under it with it.
                Item {
                    id: frame
                    y: hero.y + hero.height + 20
                    width: parent.width
                    height: chart.item ? chart.item.implicitHeight : 0
                    Behavior on height { enabled: page.ready && chart.settled && !Motion.reduced; NumberAnimation { duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
                    Arrive { id: arrive }
                    Loader {
                        id: chart
                        property bool settled: false
                        width: parent.width
                        opacity: arrive.shown
                        transform: Translate { x: arrive.dx + pull.by * 0.35; y: arrive.dy }
                        sourceComponent: !page.look ? null : page.look.span === "week" ? weekView : page.look.span === "month" ? monthView : yearView
                        onLoaded: Qt.callLater(() => chart.settled = true)
                    }
                    // A swipe across it goes on in time.
                    DragHandler {
                        id: pull
                        target: null
                        acceptedDevices: PointerDevice.TouchScreen
                        yAxis.enabled: false
                        property real by: 0
                        property real last: 0
                        onTranslationChanged: if (active) { last = translation.x; by = last }
                        onActiveChanged: {
                            if (active) { last = 0; back.stop(); return }
                            const far = last
                            back.start()
                            if (Math.abs(far) > 48) page.step(far < 0 ? 1 : -1)
                        }
                    }
                    NumberAnimation { id: back; target: pull; property: "by"; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic }
                }
            }

            // --------------------------------------------- what it went to
            Grid {
                id: tiles
                visible: left.visible
                x: page.wide ? page.gutter + page.side + 36 : page.gutter
                y: page.wide ? left.y + 6 : left.y + left.height + 24
                width: page.wide ? page.room - page.side - 36 : page.room
                columns: page.wide ? 1 : width >= 700 ? 4 : 2
                spacing: 10
                readonly property real each: (width - spacing * (columns - 1)) / columns
                readonly property real whole: {
                    let sum = 0
                    if (page.shown) for (const k of page.kinds) if (page.byTime || k.key !== "music") sum += page.part(page.shown, k.key)
                    return sum
                }
                Repeater {
                    model: page.kinds
                    AbstractButton {
                        id: tile
                        required property var modelData
                        readonly property bool on: page.kind === modelData.key
                        readonly property var one: page.shown ? page.shown[modelData.key] : null
                        readonly property real share: !one || tiles.whole <= 0 || (!page.byTime && modelData.key === "music") ? 0
                            : page.part(page.shown, modelData.key) / tiles.whole
                        readonly property int radius: Theme.radiusLg
                        width: tiles.each
                        height: Math.round(64 * Math.max(1, Theme.textScale))
                        hoverEnabled: !Theme.touch
                        focusPolicy: Qt.TabFocus
                        checkable: false
                        Accessible.role: Accessible.CheckBox
                        Accessible.checked: on
                        Accessible.name: modelData.name + ", " + line.text
                        onClicked: page.kind = on ? "" : modelData.key
                        scale: pressed ? 0.98 : 1
                        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                        opacity: page.kind && !on ? 0.6 : 1
                        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                        background: Rectangle {
                            radius: tile.radius
                            color: Theme.glass ? "transparent" : tile.hovered || tile.pressed ? Theme.surface2 : Theme.surface
                            GlassCard { radius: parent.radius; hovered: tile.hovered || tile.pressed }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            // As much of it as its share, from the left.
                            Item {
                                height: parent.height
                                width: parent.width * tile.share
                                clip: true
                                Behavior on width { enabled: !Motion.reduced; NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
                                Rectangle { width: tile.width; height: tile.height; radius: tile.radius; color: Theme.glass ? Theme.alpha(Theme.text, 0.14) : Theme.surface3 }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: "transparent"
                                border.width: tile.on || tile.visualFocus ? 2 : 0
                                border.color: Theme.accent
                            }
                        }
                        contentItem: Item {
                            Icon { id: sign; x: 14; anchors.verticalCenter: parent.verticalCenter; name: tile.modelData.icon; size: 20; color: Theme.text }
                            Column {
                                anchors.left: sign.right
                                anchors.leftMargin: 12
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Text {
                                    width: parent.width
                                    text: tile.modelData.name
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textMd
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    id: line
                                    width: parent.width
                                    text: {
                                        if (!tile.one) return ""
                                        const time = tile.one.seconds >= 60 ? page.duration(tile.one.seconds) : "", much = page.units(tile.modelData.key, tile.one.units)
                                        return (page.byTime ? [time, much] : [much, time]).filter(Boolean).join(" · ") || "–"
                                    }
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Math.max(12, Theme.textSm - 0.5)
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }

            // --------------------------------------------- the titles
            Column {
                id: most
                visible: left.visible && lines.count > 0
                y: page.wide ? Math.max(left.y + left.height, figures.y + figures.height) + 28 : tiles.y + tiles.height + 26
                width: parent.width
                height: visible ? implicitHeight : 0
                readonly property bool ofSongs: page.kind === "music"
                readonly property var list: {
                    if (!page.now) return []
                    if (ofSongs) return page.now.songs
                    const by = page.byTime ? (t) => t.seconds : (t) => t.units
                    return Array.from(page.now.titles).filter(t => (!page.kind || t.media === page.kind) && by(t) > 0).sort((a, b) => by(b) - by(a) || b.units - a.units)
                }
                readonly property int columns: page.wide ? 3 : page.room >= 700 ? 2 : 1
                readonly property int few: columns === 1 ? 5 : columns * 2
                ShelfHead {
                    title: most.ofSongs ? qsTr("Most played") : page.byTime ? qsTr("Most time on") : qsTr("Most of")
                    more: !page.allTitles && most.list.length > most.few ? qsTr("Show all") : ""
                    onAction: page.allTitles = true
                }
                Grid {
                    x: page.gutter
                    width: page.room
                    columns: most.columns
                    columnSpacing: 32
                    Repeater {
                        id: lines
                        model: Math.min(page.allTitles ? 60 : most.few, most.list.length)
                        DayLine {
                            required property int index
                            readonly property var one: most.list[index] || ({})
                            item: one
                            width: (page.room - 32 * (most.columns - 1)) / most.columns
                            square: most.ofSongs
                            hasMenu: !most.ofSongs
                            strong: true
                            detail: most.ofSongs ? one.artist || "" : page.byTime ? page.units(one.media, one.units) : one.seconds >= 60 ? page.duration(one.seconds) : ""
                            tail: page.byTime || most.ofSongs ? (one.seconds >= 60 ? page.duration(one.seconds) : "") : page.count(one.units || 0)
                            onOpened: (it, picture) => {
                                if (!most.ofSongs) { Router.openSeries(it, picture); return }
                                MusicQueue.playSong({ id: it.song, source: ":find", title: it.title, artists: String(it.artist || "").split(", ").filter(Boolean), cover: it.cover })
                            }
                        }
                    }
                }
            }

            // --------------------------------------------- all of it
            Column {
                id: figures
                visible: left.visible
                x: tiles.x
                y: page.wide ? tiles.y + tiles.height + 20 : (most.visible ? most.y + most.height + 22 : tiles.y + tiles.height + 22)
                width: tiles.width
                spacing: 10
                Rectangle {
                    width: parent.width
                    height: Math.round(76 * Math.max(1, Theme.textScale))
                    radius: Math.round(18 * Theme.roundness)
                    color: Theme.glass ? "transparent" : Theme.surface
                    GlassCard { radius: parent.radius }
                    Row {
                        id: facts
                        anchors.fill: parent
                        readonly property var list: {
                            const e = page.look?.ever
                            if (!e) return []
                            const since = e.since ? dateOf(e.since) : null
                            const dayText = (n) => n === 1 ? qsTr("1 day") : qsTr("%1 days").arg(page.count(n))
                            return [{ value: dayText(e.streak), label: qsTr("Streak"), icon: "flame", lit: e.streak > 0 }, { value: dayText(e.longest), label: qsTr("Longest") },
                                    { value: page.byTime ? page.duration(e.seconds >= 360000 ? e.seconds : Math.round(e.seconds / 60) * 60) : page.count(e.units),
                                      label: !since ? "" : qsTr("Since %1").arg(since.getFullYear() === new Date().getFullYear() ? Router.locale.monthName(since.getMonth()) : since.getFullYear()) }]
                        }
                        function dateOf(key) { return page.dateOf(key) }
                        Repeater {
                            model: facts.list
                            Item {
                                id: fact
                                required property var modelData
                                required property int index
                                width: facts.width / 3
                                height: facts.height
                                Rectangle { visible: fact.index > 0; width: 1; height: parent.height - 32; y: 16; color: Theme.border }
                                Column {
                                    x: 16
                                    width: parent.width - 22
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    Text {
                                        width: parent.width
                                        text: fact.modelData.value
                                        color: Theme.text
                                        font.family: Theme.fontDisplay
                                        font.pixelSize: Math.round(20 * Theme.textScale)
                                        font.weight: Font.DemiBold
                                        fontSizeMode: Text.HorizontalFit
                                        minimumPixelSize: 13
                                    }
                                    Row {
                                        spacing: 5
                                        Icon { visible: !!fact.modelData.icon; anchors.verticalCenter: parent.verticalCenter; name: fact.modelData.icon || ""; size: 14; color: fact.modelData.lit ? Theme.accent : Theme.textFaint }
                                        Text {
                                            width: fact.width - 22 - (fact.modelData.icon ? 19 : 0)
                                            text: fact.modelData.label
                                            color: Theme.textMuted
                                            font.family: Theme.fontSans
                                            font.pixelSize: Theme.textSm
                                            fontSizeMode: Text.HorizontalFit
                                            minimumPixelSize: 10
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                // What went to neither: finding the next thing.
                Text {
                    visible: page.byTime && !page.kind && page.shown !== null && page.shown.app.seconds >= 60
                    x: 16
                    text: page.shown ? qsTr("%1 looking around").arg(page.duration(page.shown.app.seconds)) : ""
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                }
            }
        }
    }

    // ------------------------------------------------ a week
    Component {
        id: weekView
        Item {
            id: week
            readonly property real tall: page.wide ? 208 : 168
            readonly property real gap: page.side >= 560 ? 16 : 10
            // A day of a few minutes is a small bar, however quiet the week.
            readonly property real most: Math.max(page.byTime ? 1800 : 4, ...Array.from(page.days, page.worth))
            property bool grown: false
            Component.onCompleted: Qt.callLater(() => { if (week) week.grown = true })
            implicitHeight: tall + 9 + Math.round(18 * Theme.textScale)
            Row {
                spacing: week.gap
                Repeater {
                    model: 7
                    AbstractButton {
                        id: bar
                        required property int index
                        readonly property var one: page.look && page.look.span === "week" ? page.days[index] ?? null : null
                        readonly property string key: one ? one.key : ""
                        readonly property bool ahead: key > page.today
                        readonly property bool on: page.picked ? page.picked === key : key === page.today
                        readonly property real worth: page.worth(one)
                        width: (week.width - 6 * week.gap) / 7
                        height: week.implicitHeight
                        enabled: !ahead
                        hoverEnabled: !Theme.touch
                        focusPolicy: Qt.TabFocus
                        Accessible.name: one ? page.dayName(key) + ", " + page.valueText(one) : ""
                        onClicked: page.pick(key)
                        background: null
                        contentItem: Item {
                            Rectangle {
                                width: parent.width
                                y: week.tall - height
                                height: !week.grown ? 4 : bar.worth > 0 ? Math.max(8, Math.round(week.tall * bar.worth / week.most)) : 4
                                Behavior on height {
                                    enabled: !Motion.reduced
                                    SequentialAnimation {
                                        PauseAnimation { duration: bar.index * 18 }
                                        NumberAnimation { duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
                                    }
                                }
                                radius: Math.min(height / 2, Math.round(3 * Theme.roundness))
                                topLeftRadius: Math.min(height / 2, Math.round(9 * Theme.roundness))
                                topRightRadius: topLeftRadius
                                color: bar.on ? Theme.accent : Theme.alpha(Theme.text, bar.ahead ? 0.07 : bar.hovered ? 0.28 : 0.18)
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                            }
                            Text {
                                width: parent.width
                                y: week.tall + 9
                                horizontalAlignment: Text.AlignHCenter
                                text: bar.key ? Router.locale.standaloneDayName((bar.index + 1) % 7, Locale.ShortFormat) : ""
                                color: bar.on ? Theme.text : bar.ahead ? Theme.textFaint : Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Math.max(12, Theme.textSm - 0.5)
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                visible: bar.visualFocus
                                anchors.fill: parent
                                anchors.margins: -4
                                radius: Math.round(12 * Theme.roundness)
                                color: "transparent"
                                border.width: 2
                                border.color: Theme.accent
                            }
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------ a month
    Component {
        id: monthView
        Item {
            id: month
            readonly property real gap: 8
            readonly property real cell: (width - 6 * gap) / 7
            readonly property real tall: page.wide ? 44 : Math.round(Math.min(cell, 64) * 0.96)
            readonly property real heads: 24
            readonly property int lead: page.look ? (page.dateOf(page.look.start).getDay() + 6) % 7 : 0
            readonly property int rows: Math.ceil((lead + page.days.length) / 7)
            implicitHeight: heads + rows * (tall + gap) - gap
            Repeater {
                model: 7
                Text {
                    required property int index
                    x: index * (month.cell + month.gap)
                    width: month.cell
                    horizontalAlignment: Text.AlignHCenter
                    text: Router.locale.standaloneDayName((index + 1) % 7, Locale.NarrowFormat)
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Math.max(12, Theme.textSm - 0.5)
                    font.weight: Font.DemiBold
                }
            }
            Repeater {
                model: 31
                AbstractButton {
                    id: box
                    required property int index
                    readonly property var one: page.look && page.look.span === "month" ? page.days[index] ?? null : null
                    readonly property string key: one ? one.key : ""
                    readonly property bool ahead: key > page.today
                    readonly property bool on: page.picked ? page.picked === key : key === page.today
                    readonly property int step: ahead ? -1 : page.level(page.worth(one))
                    visible: one !== null
                    x: (month.lead + index) % 7 * (month.cell + month.gap)
                    y: month.heads + Math.floor((month.lead + index) / 7) * (month.tall + month.gap)
                    width: month.cell
                    height: month.tall
                    enabled: !ahead
                    hoverEnabled: !Theme.touch
                    focusPolicy: Qt.TabFocus
                    Accessible.name: one ? page.dayName(key) + ", " + page.valueText(one) : ""
                    onClicked: page.pick(key)
                    scale: pressed ? 0.94 : 1
                    Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                    background: Rectangle {
                        radius: Theme.radiusCover
                        color: box.step < 0 ? "transparent" : page.tones[box.step]
                        Behavior on color { ColorAnimation { duration: Motion.normal } }
                        Rectangle {
                            visible: box.on || box.visualFocus || box.hovered
                            anchors.fill: parent
                            anchors.margins: -3.5
                            radius: parent.radius + 3
                            color: "transparent"
                            border.width: 1.5
                            border.color: box.on || box.visualFocus ? Theme.accent : Theme.borderStrong
                        }
                    }
                    contentItem: Text {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: box.index + 1
                        color: box.step > 3 ? Theme.accentInk : box.step > 2 ? Theme.base : box.step > 0 ? Theme.text : Theme.textFaint
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        font.weight: Font.DemiBold
                    }
                }
            }
        }
    }

    // ------------------------------------------------ a year
    Component {
        id: yearView
        Item {
            id: year
            readonly property int columns: page.wide ? 6 : page.side >= 620 ? 4 : 3
            readonly property real between: page.wide ? 22 : 20
            readonly property real cell: (width - between * (columns - 1)) / columns
            readonly property real gap: Math.max(2, Math.round(cell * 0.032 * 2) / 2)
            readonly property real dot: (cell - 6 * gap) / 7
            readonly property real heads: Math.round(22 * Math.max(1, Theme.textScale))
            readonly property real tall: heads + 6 * dot + 5 * gap
            readonly property int at: page.look ? page.dateOf(page.look.start).getFullYear() : 2026
            implicitHeight: Math.ceil(12 / columns) * (tall + 14) - 14
            Repeater {
                model: 12
                AbstractButton {
                    id: small
                    required property int index
                    readonly property date first: new Date(year.at, index, 1)
                    readonly property int offset: Math.round((Date.UTC(year.at, index, 1) - Date.UTC(year.at, 0, 1)) / 86400000)
                    readonly property int length: new Date(year.at, index + 1, 0).getDate()
                    readonly property int lead: (first.getDay() + 6) % 7
                    readonly property bool ahead: page.isoDay(first) > page.today
                    readonly property real worth: {
                        if (!page.look || page.look.span !== "year") return 0
                        let sum = 0
                        for (let i = 0; i < length; ++i) sum += page.worth(page.days[offset + i] ?? null)
                        return sum
                    }
                    x: index % year.columns * (year.cell + year.between)
                    y: Math.floor(index / year.columns) * (year.tall + 14)
                    width: year.cell
                    height: year.tall
                    enabled: !ahead
                    hoverEnabled: !Theme.touch
                    focusPolicy: Qt.TabFocus
                    Accessible.name: Router.locale.standaloneMonthName(index) + ", " + (page.byTime ? page.duration(worth) : page.count(worth))
                    onClicked: { page.day = page.isoDay(first); page.span = "month"; arrive.rise() }
                    background: Rectangle {
                        anchors.fill: parent
                        anchors.margins: -7
                        radius: Theme.radiusCover
                        color: small.hovered || small.pressed ? Theme.alpha(Theme.text, 0.05) : "transparent"
                        border.width: small.visualFocus ? 2 : 0
                        border.color: Theme.accent
                    }
                    contentItem: Item {
                        Text {
                            id: monthName
                            text: Router.locale.standaloneMonthName(small.index, Locale.ShortFormat)
                            color: small.worth > 0 ? Theme.text : Theme.textFaint
                            font.family: Theme.fontSans
                            font.pixelSize: Math.round(13.5 * Theme.textScale)
                            font.weight: Font.DemiBold
                        }
                        Text {
                            anchors.right: parent.right
                            anchors.baseline: monthName.baseline
                            visible: small.worth > 0 && implicitWidth + monthName.implicitWidth + 4 < parent.width
                            text: !page.byTime ? page.count(small.worth) : small.worth >= 3600 ? qsTr("%1 h").arg(page.count(Math.round(small.worth / 3600))) : page.duration(small.worth)
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs + 1
                        }
                        Repeater {
                            model: small.length
                            Rectangle {
                                required property int index
                                readonly property int at: small.lead + index
                                x: at % 7 * (year.dot + year.gap)
                                y: year.heads + Math.floor(at / 7) * (year.dot + year.gap)
                                width: year.dot
                                height: year.dot
                                radius: Math.round(width * 0.3 * Theme.roundness)
                                color: page.tones[page.look && page.look.span === "year" ? page.level(page.worth(page.days[small.offset + index] ?? null)) : 0]
                            }
                        }
                    }
                }
            }
        }
    }

    BackToTop { flick: flick }
}
