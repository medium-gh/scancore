import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

// First-run welcome, five steps:
//   welcome  what the reader reads, watches and hears (the mark puts itself
//            together over the covers and goes to its corner);
//   look     layout, theme, accent and how comics open, beside the app itself;
//   library  a backup, an AniList name or a repository's link, and covers to
//            start with, picked with a tap;
//   account  the scancore.onl account, Google or email right there. "Not
//            now" skips it;
//   ready    what was chosen, the optional extras, and Start.
// Swipe, the bar at the top, the arrow keys and Back move between steps; a
// TV's D-pad moves between controls. Settings can show it again.
Rectangle {
    id: root
    property int step: Math.max(0, Math.min(steps - 1, App.startAction.onboardingStep || 0))
    readonly property var stepKeys: App.tv ? ["welcome", "library", "account", "ready"] : ["welcome", "look", "library", "account", "ready"]
    readonly property var stepNames: App.tv ? [qsTr("Welcome"), qsTr("Library"), qsTr("Account"), qsTr("Ready")]
                                            : [qsTr("Welcome"), qsTr("Look"), qsTr("Library"), qsTr("Account"), qsTr("Ready")]
    readonly property int steps: stepKeys.length
    readonly property int accountStep: stepKeys.indexOf("account")
    readonly property string key: stepKeys[step]
    signal finished()
    // The app behind this, for the look step: the window's background, its
    // pages, and whether they are there (Main).
    property Item ground
    property Item pages
    property bool pagesReady: false
    // The app is wanted now: once the look step has slid in.
    property bool showsApp: false
    Timer {
        running: root.key === "look" && root.settled
        interval: Motion.page + 80
        onTriggered: { root.applyMedia(); root.showsApp = true }
    }

    color: Theme.base
    focus: true

    // Layout: phones in portrait are compact; phones on their side low.
    readonly property bool wide: width >= 720
    readonly property bool low: height < 520
    readonly property int gutter: wide ? Math.round(Math.max(32, Math.min(80, width * 0.058))) : 20
    readonly property real columnWidth: Math.min(width - 2 * gutter, 1180)
    readonly property real topInset: parent ? parent.SafeArea.margins.top : 0
    readonly property real bottomInset: parent ? parent.SafeArea.margins.bottom : 0
    readonly property color strong: Theme.retro ? Theme.tile : Theme.text
    readonly property color strongInk: Theme.retro ? Theme.tileInk : Theme.base
    readonly property color mark: Theme.retro ? Theme.tile : Theme.accent

    // ------------------------------------------------------------ steps
    function go(next) {
        if (next < 0 || next >= steps || next === step) return
        step = next
    }
    // Back (Android's Back, Alt+Left): the previous step; false on the first.
    function back() {
        if (leave.running) return true
        if (step === 0) return false
        go(step - 1)
        return true
    }
    // The tabs and Home rebuild for the media chosen (~60 ms on a laptop):
    // once, as the welcome goes, never while a step slides (FrameTimes).
    function finish() {
        applyMedia()
        applyPicks()
        App.setSetting("onboarded", true)
        leave.start()
    }

    // ------------------------------------------------------------ media
    // What the reader reads and watches: the tabs, Home and Retro's hub
    // follow; Settings → Interface brings any back.
    property var media: {
        const shown = Array.from(App.settings.shownMedia || [])
        return shown.length ? shown : ["comic", "novel", "anime"]
    }
    // Music is apart from the three (a section of its own, off until chosen).
    property bool music: App.settings.musicSection === true
    function hasMedia(kind) { return kind === "music" ? music : media.indexOf(kind) >= 0 }
    function toggleMedia(kind) {
        if (kind === "music") { music = !music; return }
        const next = media.filter(m => m !== kind)
        if (next.length === media.length) next.push(kind)
        if (next.length === 0) return  // one stays
        media = ["comic", "novel", "anime"].filter(m => next.indexOf(m) >= 0)
    }
    function applyMedia() {
        Router.setShownMedia(media)
        Router.setMusicShown(music)
    }
    readonly property var mediaNames: ({ comic: qsTr("Comics"), novel: qsTr("Novels"), anime: qsTranslate("ShowsPage", "Shows"), music: qsTr("Music") })

    // ------------------------------------------------------------ library
    // Titles to start with, by their key: {kind, title, cover, item}. Shows
    // are saved as the step is left; comics and novels wait for a source.
    property var picks: ({})
    property var pickedBefore: ({})
    readonly property int pickCount: Object.keys(picks).length
    function togglePick(entry) {
        const next = Object.assign({}, picks)
        if (next[entry.key]) delete next[entry.key]
        else next[entry.key] = entry
        picks = next
    }
    function applyPicks() {
        const waiting = []
        for (const key in picks) {
            const it = picks[key]
            if (pickedBefore[key]) continue
            if (it.kind === "anime") Library.save(Anime.seriesFor(it.item))
            else waiting.push(Object.assign({}, it.item, { media: it.kind }))
        }
        for (const key in pickedBefore) {
            const it = pickedBefore[key]
            if (picks[key]) continue
            if (it.kind === "anime") Library.remove(Anime.seriesFor(it.item).id)
            else Importer.forget(it.title)
        }
        if (waiting.length) Importer.expect(waiting)
        pickedBefore = picks
    }

    // What the chosen file is: "mihon" (a comic and anime backup),
    // "lnreader" (a novel backup) or "mal" (MyAnimeList's export).
    property string from: ""
    readonly property bool backup: from.length > 0
    readonly property alias downloads: mihonFolder
    readonly property alias covers: coverSource
    function chooseBackup() { backupDialog.open() }
    function importAniList(name) { from = ""; importTask = Importer.importAniList(name) }
    property var importTask: null
    readonly property var importResult: importTask && importTask.ok ? importTask.result : null
    readonly property var preview: mihonImport.preview
    readonly property bool previewing: mihonImport.task !== null && mihonImport.task.loading
    readonly property bool importing: importTask !== null && importTask.loading
    function importSummary(r) {
        if (!r) return ""
        const parts = [r.imported === 1 ? qsTr("1 series added") : qsTr("%1 series added").arg(r.imported)]
        if (r.progress > 0) parts.push(qsTr("%1 chapters and episodes marked").arg(r.progress))
        if (r.extensionsInstalled > 0) parts.push(qsTr("%1 extensions installed").arg(r.extensionsInstalled))
        if (r.downloadsLinked > 0) parts.push(qsTr("%1 downloaded chapters linked").arg(r.downloadsLinked))
        if (r.unmatched > 0) parts.push(qsTr("%1 waiting to be found").arg(r.unmatched))
        return parts.join(" · ")
    }
    function importFile(file) {
        importTask = null
        from = Importer.kindOf(file)
        if (from === "lnreader") importTask = Importer.importLNReader(file)
        else if (from === "mal") importTask = Importer.importMal(file)
        else { from = "mihon"; mihonImport.start(file) }
    }
    readonly property string importStatus: importing ? qsTr("Bringing your library over…")
        : importResult ? importSummary(importResult) : previewing ? qsTr("Reading the backup…") : ""

    MihonImportDialog {
        id: mihonImport
        onImportStarted: (task) => root.importTask = task
    }
    MihonFolderPicker { id: mihonFolder; quiet: true }
    FileDialog {
        id: backupDialog
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Backups (*.tachibk *.proto.gz *.zip *.xml *.xml.gz)"), qsTr("All files (*)")]
        onAccepted: root.importFile(selectedFile)
    }
    Connections {
        target: root.importTask
        function onFailed(error) { Router.toast(error, "error") }
    }

    // ------------------------------------------------------------ covers
    WelcomeCoverSource { id: coverSource; active: root.visible }

    // Nothing behind the welcome (the tabs, the page) takes taps or wheels.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: (wheel) => wheel.accepted = true
    }

    // ------------------------------------------------------------ opening
    // The mark puts itself together out of its own bars, and as its halves
    // part from the middle the covers open up behind it. Then it goes to its
    // place in the corner, the covers sink back to a quiet wall, and the
    // first step comes. A tap or a key goes straight there.
    property bool settled: Motion.reduced || step !== 0
    readonly property bool landed: settled && !glideOff.running
    readonly property alias opening: intro

    Item {
        width: parent.width
        height: root.settled ? parent.height : Math.round(parent.height * introMark.way(240, 760) / 2) * 2
        anchors.verticalCenter: parent.verticalCenter
        clip: height < root.height
        WelcomeWall {
            id: wall
            width: root.width
            height: root.height
            anchors.centerIn: parent
            covers: coverSource
            moving: root.step === 0
            visible: opacity > 0.01
            opacity: root.step !== 0 ? 0 : root.settled ? 0.16 : 0.5
            Behavior on opacity { NumberAnimation { duration: Motion.slow } }
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: wall.visible
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.alpha(Theme.base, root.settled ? 0.4 : 0.55) }
            GradientStop { position: 0.75; color: Theme.alpha(Theme.base, root.settled ? 0.92 : 0.6) }
            GradientStop { position: 1; color: Theme.alpha(Theme.base, root.settled ? 1 : 0.6) }
        }
    }

    MarkBuild {
        id: introMark
        width: root.wide ? 300 : 220
        reach: root.width / 2
        color: Theme.text
        visible: !root.landed
        z: 5
        // To the corner's own mark, as it settles.
        property real gone: 0
        readonly property real small: 30 / width
        transformOrigin: Item.TopLeft
        scale: 1 + (small - 1) * gone
        x: (root.width - width) / 2 * (1 - gone) + root.gutter * gone
        y: (root.height - height) / 2 * (1 - gone) + (topBar.y + (topBar.height - height * small) / 2) * gone
    }
    MouseArea {
        anchors.fill: parent
        enabled: !root.settled
        visible: enabled
        z: 6
        onClicked: { intro.stop(); root.settled = true }
    }
    SequentialAnimation {
        id: intro
        running: !root.settled
        PauseAnimation { duration: 120 }
        NumberAnimation { target: introMark; property: "t"; from: 0; to: introMark.length; duration: introMark.length }
        PauseAnimation { duration: 60 }
        ScriptAction { script: root.settled = true }
    }
    onSettledChanged: if (settled && step === 0 && !Motion.reduced) { introMark.t = introMark.length; glideOff.start() }
    NumberAnimation {
        id: glideOff
        target: introMark
        property: "gone"
        from: 0; to: 1
        duration: 480
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.emphasized
    }

    // ------------------------------------------------------------ top bar
    // The mark, where you are in the five steps (each a tap away), and the
    // language; "Not now" on the account step.
    Item {
        id: topBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: root.topInset
        height: root.wide && !root.low ? 76 : 56
        opacity: root.settled ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Motion.slow } }

        Row {
            id: brand
            visible: root.wide || root.step === 0
            x: root.gutter
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            // The mark is twice as wide as it is tall.
            Icon {
                id: corner
                anchors.verticalCenter: parent.verticalCenter
                name: "scancore-mark"
                size: 30
                height: 15
                sourceSize: Qt.size(60 * Screen.devicePixelRatio, 30 * Screen.devicePixelRatio)
                fillMode: Image.PreserveAspectFit
                color: Theme.text
                opacity: root.landed ? 1 : 0
            }
            Text {
                visible: root.width >= 400
                anchors.verticalCenter: parent.verticalCenter
                text: Theme.retro ? "scancore" : "SCANCORE"
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: 14
                font.weight: Theme.retro ? Font.Normal : Font.DemiBold
                font.letterSpacing: Theme.retro ? 0 : 3
            }
        }

        // The steps: labelled on laptops, a thin bar on phones.
        Row {
            id: progress
            visible: root.wide || root.step > 0
            readonly property bool labelled: root.wide && root.width >= 940
            readonly property real segment: labelled ? 96 : root.wide ? 44
                : (parent.width - 2 * root.gutter - (rightControls.visible ? rightControls.width + 16 : 0) - 4 * spacing) / 5
            x: root.wide ? (parent.width - width) / 2 : root.gutter
            anchors.verticalCenter: parent.verticalCenter
            spacing: root.wide ? 8 : 6
            Repeater {
                model: root.steps
                AbstractButton {
                    id: seg
                    required property int index
                    width: progress.segment
                    height: progress.labelled ? 34 : 28
                    focusPolicy: App.tv ? Qt.NoFocus : Qt.TabFocus
                    hoverEnabled: true
                    Accessible.name: qsTr("Step %1 of %2: %3").arg(index + 1).arg(root.steps).arg(root.stepNames[index])
                    onClicked: root.go(index)
                    background: null
                    contentItem: Item {
                        Rectangle {
                            y: progress.labelled ? 4 : (parent.height - height) / 2
                            width: parent.width
                            height: 3
                            radius: Theme.retro ? 0 : 2
                            color: seg.index <= root.step ? root.mark : Theme.alpha(Theme.text, seg.hovered ? 0.3 : 0.14)
                            Behavior on color { ColorAnimation { duration: Motion.normal } }
                        }
                        Text {
                            visible: progress.labelled
                            y: 14
                            text: root.stepNames[seg.index]
                            color: seg.index <= root.step ? Theme.text : Theme.textFaint
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs
                            font.weight: Font.DemiBold
                            font.capitalization: Theme.retro ? Font.AllLowercase : Font.MixedCase
                        }
                    }
                }
            }
        }

        Row {
            id: rightControls
            // From the conditions, not the children: a child of a hidden row
            // reads as hidden, so the row would never show again.
            // (Phones: where Continue is on the other steps.)
            readonly property bool notNowShown: root.wide && root.step === root.accountStep && !Account.signedIn
            readonly property bool languageShown: root.wide ? !notNowShown : root.step === 0
            visible: notNowShown || languageShown
            anchors.right: parent.right
            anchors.rightMargin: root.gutter - 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            // The interface language first, so the rest is in it.
            Select {
                id: language
                visible: rightControls.languageShown
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(160, root.width * 0.4)
                implicitHeight: 36
                Accessible.name: qsTr("Language")
                model: [{ value: "system", label: qsTr("System") }].concat(Customize.languages)
                value: Customize.language
                onPicked: (v) => Customize.setLanguage(v)
            }
            ScButton {
                id: notNow
                visible: rightControls.notNowShown
                anchors.verticalCenter: parent.verticalCenter
                variant: "plain"
                text: Theme.retro ? qsTr("not now") : qsTr("Not now")
                onClicked: root.go(root.accountStep + 1)
            }
        }
    }

    // ------------------------------------------------------------ stage
    Item {
        id: stage
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: topBar.bottom
        anchors.bottom: footer.top
        opacity: root.settled ? 1 : 0
        Behavior on opacity { SequentialAnimation { PauseAnimation { duration: glideOff.duration * 0.55 } NumberAnimation { duration: Motion.slow } } }
        // The finger's pull while swiping between steps.
        property real pull: 0
        readonly property bool pulling: swipe.active

        Repeater {
            model: root.stepKeys
            delegate: Loader {
                id: page
                required property string modelData
                required property int index
                readonly property bool current: root.step === index
                width: stage.width
                height: stage.height
                active: Math.abs(root.step - index) <= 1
                // A step made ready beside the current one is built a bit
                // at a time, so a swipe never waits on it (FrameTimes).
                asynchronous: !current
                visible: active && (Motion.reduced ? opacity > 0.01 : Math.abs(x) < stage.width)
                enabled: current
                sourceComponent: ({ welcome: welcomeStep, look: lookStep, library: libraryStep,
                                    account: accountStepView, ready: readyStep })[modelData]
                // Slides with the finger and settles; reduce motion fades.
                x: Motion.reduced ? 0 : (index - root.step) * stage.width + stage.pull
                opacity: Motion.reduced ? (current ? 1 : 0) : 1
                Behavior on x {
                    enabled: !stage.pulling && !Motion.reduced
                    NumberAnimation { duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                }
                Behavior on opacity { NumberAnimation { duration: Motion.normal } }
            }
        }

        // Swipe between steps on touch screens (mice use the buttons).
        DragHandler {
            id: swipe
            target: null
            enabled: !Motion.reduced
            xAxis.enabled: true
            yAxis.enabled: false
            acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Stylus
            property real last: 0
            onTranslationChanged: {
                last = translation.x
                const atEnd = (translation.x > 0 && root.step === 0) || (translation.x < 0 && root.step === root.steps - 1)
                // A rubber band at either end.
                stage.pull = atEnd ? translation.x * 0.3 : translation.x
            }
            onActiveChanged: {
                if (active) return
                const moved = last
                const speed = centroid.velocity.x
                stage.pull = 0
                if ((moved < -stage.width * 0.22 || speed < -700) && root.step < root.steps - 1) root.go(root.step + 1)
                else if ((moved > stage.width * 0.22 || speed > 700) && root.step > 0) root.go(root.step - 1)
                last = 0
            }
        }
    }

    // ------------------------------------------------------------ footer
    // Back and Continue. The account step's own buttons are on it (Continue
    // comes once signed in); the last step's Start is on it on laptops.
    Item {
        id: footer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.bottomInset
        height: root.low ? 68 : root.wide ? 88 : 80
        opacity: root.settled ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.slow } }
        readonly property bool showNext: root.key === "ready" ? !root.wide
            : root.key === "account" ? Account.signedIn : true
        readonly property string nextLabel: root.key === "welcome" ? (Theme.retro ? qsTr("get started") : qsTr("Get started"))
            : root.key === "ready" ? (Theme.retro ? qsTr("start reading") : qsTr("Start reading"))
            : Theme.retro ? qsTr("continue") : qsTr("Continue")
        function next() {
            if (root.key === "ready") root.finish()
            else root.go(root.step + 1)
        }

        // Laptops: Back and Continue at the right.
        Row {
            visible: root.wide
            anchors.right: parent.right
            anchors.rightMargin: root.gutter
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: root.low ? 0 : -6
            spacing: 12
            Pill {
                visible: root.step > 0 && root.key !== "ready"
                primary: false
                text: Theme.retro ? qsTr("back") : qsTr("Back")
                onClicked: root.go(root.step - 1)
            }
            Pill {
                visible: footer.showNext
                text: footer.nextLabel
                iconName: "chevron-right"
                iconAfter: true
                onClicked: footer.next()
            }
        }
        // Phones: a round Back and a wide Continue.
        Row {
            visible: !root.wide
            x: root.gutter
            width: parent.width - 2 * root.gutter
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            AbstractButton {
                id: roundBack
                visible: root.step > 0
                width: 52; height: 52
                focusPolicy: Qt.TabFocus
                Accessible.name: qsTr("Back")
                onClicked: root.go(root.step - 1)
                background: Rectangle {
                    radius: Theme.retro ? 0 : width / 2
                    color: roundBack.pressed ? Theme.surface2 : "transparent"
                    border.width: 1
                    border.color: Theme.borderStrong
                }
                contentItem: Item { Icon { anchors.centerIn: parent; name: "chevron-left"; size: 20; color: Theme.text } }
            }
            Pill {
                readonly property bool skips: root.key === "account" && !Account.signedIn
                visible: footer.showNext || skips
                primary: !skips
                width: parent.width - (roundBack.visible ? roundBack.width + parent.spacing : 0)
                text: skips ? (Theme.retro ? qsTr("not now") : qsTr("Not now")) : footer.nextLabel
                // Where a TV's remote lands on the last step.
                readonly property bool remoteFirst: root.key === "ready"
                onClicked: footer.next()
            }
        }
    }

    // ------------------------------------------------------------ keys
    // Arrows between steps (not while typing); a TV's D-pad between
    // controls, Select presses.
    Keys.onPressed: (event) => {
        if (!settled) { intro.stop(); settled = true; event.accepted = true; return }
        if (App.tv) {
            const dirs = { [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down" }
            if (dirs[event.key] !== undefined) event.accepted = spatial.move(dirs[event.key])
            else if (event.key === Qt.Key_Select || event.key === Qt.Key_Enter || event.key === Qt.Key_Return) event.accepted = spatial.activate()
            return
        }
        const focused = Window.activeFocusItem
        if (focused && focused instanceof TextInput) return
        if (event.key === Qt.Key_Right) { root.go(root.step + 1); event.accepted = true }
        else if (event.key === Qt.Key_Left) { root.go(root.step - 1); event.accepted = true }
        else if (event.key === Qt.Key_Escape && root.step > 0) { root.go(root.step - 1); event.accepted = true }
    }
    // The shell hands its remote to this one while the welcome shows.
    readonly property alias remote: spatial
    SpatialFocus {
        id: spatial
        scope: root
        // The step's own controls first, not the language at the top.
        start: stage
    }
    property string before: key
    onStepChanged: {
        if (before === "library") applyPicks()
        before = stepKeys[step]
        if (App.tv) stepFocus.restart()
    }
    Timer {
        id: stepFocus
        interval: Motion.page + 50
        onTriggered: if (spatial.lost()) spatial.focusStart()
    }
    Timer {
        // A TV starts with the focus on the step's first control.
        running: App.tv && root.settled
        interval: 400
        onTriggered: if (!spatial.current || !spatial.isStop(spatial.current)) spatial.focusFirst(stage) || spatial.move("down")
    }

    // ------------------------------------------------------------ pieces
    // The big round button: filled (Continue, Start) or outlined (Back).
    component Pill: AbstractButton {
        id: pill
        property bool primary: true
        property string iconName
        property string imageSource
        property bool iconAfter: false
        property bool loading: false
        property real tall: root.wide && !root.low ? 48 : 52
        readonly property color ink: primary ? root.strongInk : Theme.text
        implicitHeight: tall
        implicitWidth: Math.max(implicitHeight, pillRow.implicitWidth + 52)
        focusPolicy: Qt.TabFocus
        hoverEnabled: true
        opacity: enabled ? 1 : 0.45
        font.family: Theme.fontSans
        font.pixelSize: tall >= 56 ? Theme.textLg : Theme.textMd
        font.weight: Font.Bold
        font.capitalization: Theme.retro ? Font.AllLowercase : Font.MixedCase
        background: Rectangle {
            radius: Theme.retro ? 0 : height / 2
            color: pill.primary ? root.strong : "transparent"
            border.width: pill.primary ? 0 : 1
            border.color: Theme.borderStrong
            scale: pill.pressed ? 0.97 : 1
            Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: pill.primary ? root.strongInk : Theme.text
                opacity: pill.pressed ? 0.12 : pill.hovered ? 0.06 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            }
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: parent.radius
                color: "transparent"
                border.width: 1.5
                border.color: pill.primary ? Theme.alpha(root.strongInk, 0.7) : Theme.alpha(Theme.text, 0.55)
                visible: pill.visualFocus
            }
        }
        contentItem: Item {
            implicitWidth: pillRow.implicitWidth
            implicitHeight: pillRow.implicitHeight
            Row {
                id: pillRow
                anchors.centerIn: parent
                spacing: 10
                layoutDirection: pill.iconAfter ? Qt.RightToLeft : Qt.LeftToRight
                Spinner { visible: pill.loading; size: 16; color: pill.ink; anchors.verticalCenter: parent.verticalCenter }
                Image {
                    visible: pill.imageSource.length > 0 && !pill.loading
                    anchors.verticalCenter: parent.verticalCenter
                    source: pill.imageSource
                    width: 18; height: 18
                    sourceSize: Qt.size(36, 36)
                }
                Icon {
                    visible: pill.iconName.length > 0 && !pill.loading && pill.imageSource.length === 0
                    anchors.verticalCenter: parent.verticalCenter
                    name: pill.iconName
                    size: 17
                    color: pill.ink
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: pill.text
                    font: pill.font
                    color: pill.ink
                }
            }
        }
    }
    component Title: Text {
        property real big: root.wide ? 48 : 36
        color: Theme.text
        font.family: Theme.fontDisplay
        font.pixelSize: root.low ? Math.min(big, 30) : big
        font.weight: Theme.retro ? Font.Light : Font.Bold
        font.letterSpacing: Theme.retro ? 0 : -big / 30
        font.capitalization: Theme.retro ? Font.AllLowercase : Font.MixedCase
        wrapMode: Text.Wrap
        lineHeight: Theme.retro ? 0.95 : 0.92
        Accessible.role: Accessible.Heading
    }
    component Body: Text {
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: root.wide ? Theme.textLg : Theme.textMd
        wrapMode: Text.Wrap
        lineHeight: 1.3
    }
    // A label above a control.
    component Label: Text {
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textSm
        font.weight: Font.DemiBold
        font.capitalization: Theme.retro ? Font.AllLowercase : Font.MixedCase
    }
    // A scrolling column, centred in its height when it fits.
    component Page: Flickable {
        id: pageFlick
        default property alias content: column.data
        property real columnWidth: Math.min(width - 2 * root.gutter, root.columnWidth)
        property bool centred: root.wide
        property real gap: root.wide && !root.low ? 26 : 18
        contentHeight: Math.max(height, column.height + (root.wide ? 32 : 24))
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        WheelScroll {}
        Column {
            id: column
            x: Math.max(0, (pageFlick.width - width) / 2)
            y: pageFlick.centred ? Math.max(16, (pageFlick.height - height) / 2 - 8) : 12
            width: pageFlick.columnWidth
            spacing: pageFlick.gap
        }
    }
    // A round-cornered panel.
    component Panel: Rectangle {
        radius: Theme.retro ? 0 : 22
        color: Theme.retro ? Theme.surface2 : Theme.surface
        border.width: Theme.retro ? 0 : 1
        border.color: Theme.border
    }
    // A coloured square with an icon (a choice, an extra).
    component IconTile: Rectangle {
        property string iconName
        property color tint: Theme.surface2
        property color ink: Theme.text
        width: 44; height: 44
        radius: Theme.retro ? 0 : 14
        color: Theme.retro ? Theme.tile : tint
        Icon { anchors.centerIn: parent; name: parent.iconName; size: 20; color: Theme.retro ? Theme.tileInk : parent.ink }
    }
    // A filled pill when chosen, outlined when not (theme, a summary).
    component Choice: AbstractButton {
        id: choice
        property bool on: false
        implicitHeight: 40
        implicitWidth: choiceText.implicitWidth + 32
        focusPolicy: Qt.TabFocus
        hoverEnabled: true
        Accessible.role: Accessible.RadioButton
        Accessible.checked: on
        background: Rectangle {
            radius: Theme.retro ? 0 : height / 2
            color: choice.on ? root.strong : choice.hovered ? Theme.surface2 : "transparent"
            border.width: choice.on ? 0 : 1
            border.color: Theme.borderStrong
        }
        contentItem: Text {
            id: choiceText
            text: choice.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: choice.on ? root.strongInk : Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.weight: Font.DemiBold
            font.capitalization: Theme.retro ? Font.AllLowercase : Font.MixedCase
        }
    }
    // SCANCORE as it looks now, in small.
    component Live: WelcomeApp {
        ground: root.ground
        pages: root.pages
        ready: root.showsApp && root.pagesReady
    }
    // A small grey pill with an icon.
    component Tag: Rectangle {
        property string text
        property string iconName
        implicitWidth: tagRow.implicitWidth + 26
        height: 34
        radius: Theme.retro ? 0 : 17
        color: Theme.surface2
        Row {
            id: tagRow
            anchors.centerIn: parent
            spacing: 8
            Icon { anchors.verticalCenter: parent.verticalCenter; name: parent.parent.iconName; size: 14; color: root.mark }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: parent.parent.text
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.DemiBold
            }
        }
    }
    // A round avatar with the first letter.
    component Avatar: Rectangle {
        property string name
        width: 44; height: 44
        radius: Theme.retro ? 0 : width / 2
        color: root.mark
        Text {
            anchors.centerIn: parent
            text: String(parent.name || "?").charAt(0).toUpperCase()
            color: Theme.retro ? Theme.tileInk : Theme.accentInk
            font.family: Theme.fontDisplay
            font.pixelSize: parent.width * 0.42
            font.weight: Font.Bold
        }
    }

    // ------------------------------------------------------------ 1. welcome
    Component {
        id: welcomeStep
        Item {
            id: welcome
            readonly property var kinds: [
                { kind: "comic", icon: "book-open", label: qsTr("Comics"), detail: qsTr("Manhwa, manga and webtoons") },
                { kind: "novel", icon: "book-text", label: qsTr("Novels"), detail: qsTr("Web novels and your EPUB books") },
                { kind: "anime", icon: "tv", label: qsTranslate("ShowsPage", "Shows"), detail: qsTr("Episodes that resume where you stopped") },
                { kind: "music", icon: "music", label: qsTr("Music"), detail: qsTr("Songs and albums, with lyrics") }]
            readonly property string signInLink: (Theme.retro ? qsTr("used scancore before?") : qsTr("Used SCANCORE before?"))
                + " <a href=\"signin\">" + (Theme.retro ? qsTr("sign in") : qsTr("Sign in")) + "</a>"

            // Laptops: the words at the left, the four media as a 2×2 grid.
            Item {
                visible: root.wide
                anchors.fill: parent
                Column {
                    id: words
                    x: root.gutter
                    width: Math.min(420, parent.width * 0.34)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 20
                    Title { width: parent.width; big: 56; text: qsTr("Everything you read, watch and hear.") }
                    Body { width: parent.width; text: qsTr("Pick what you're into. Change it any time.") }
                    Text {
                        topPadding: 6
                        text: welcome.signInLink
                        textFormat: Text.StyledText
                        linkColor: Theme.text
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        onLinkActivated: root.go(root.accountStep)
                        HoverHandler { cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
                    }
                }
                Grid {
                    id: grid
                    x: words.x + words.width + Math.min(64, parent.width * 0.045)
                    width: parent.width - x - root.gutter
                    readonly property real cell: (width - columnSpacing) / 2
                    readonly property real cellHeight: Math.min(250, (parent.height - 24 - rowSpacing) / 2)
                    anchors.verticalCenter: parent.verticalCenter
                    columns: 2
                    columnSpacing: 16
                    rowSpacing: 16
                    Repeater {
                        model: welcome.kinds
                        WelcomeMedia {
                            required property var modelData
                            width: grid.cell
                            height: grid.cellHeight
                            kind: modelData.kind
                            iconName: modelData.icon
                            text: modelData.label
                            detail: modelData.detail
                            covers: coverSource
                            on: root.hasMedia(modelData.kind)
                            onClicked: root.toggleMedia(modelData.kind)
                        }
                    }
                }
            }

            // Phones: the words, then four rows.
            Page {
                visible: !root.wide
                anchors.fill: parent
                centred: false
                Title { id: welcomeTitle; width: parent.width; big: 38; text: qsTr("Everything you read, watch and hear.") }
                Column {
                    width: parent.width
                    spacing: 10
                    // What the words and the link leave, so all of it fits.
                    readonly property real each: (stage.height - welcomeTitle.height - welcomeLink.height - 90) / 4
                    Repeater {
                        model: welcome.kinds
                        WelcomeMedia {
                            required property var modelData
                            width: parent.width
                            height: Math.max(72, Math.min(112, parent.each))
                            kind: modelData.kind
                            iconName: modelData.icon
                            text: modelData.label
                            detail: modelData.detail
                            covers: coverSource
                            on: root.hasMedia(modelData.kind)
                            onClicked: root.toggleMedia(modelData.kind)
                        }
                    }
                }
                Text {
                    id: welcomeLink
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: welcome.signInLink
                    textFormat: Text.StyledText
                    linkColor: Theme.text
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    onLinkActivated: root.go(root.accountStep)
                }
            }
        }
    }

    // ------------------------------------------------------------ 2. look
    Component {
        id: lookStep
        Item {
            id: look
            readonly property bool besides: root.wide
            readonly property var styles: [{ v: "standard", l: qsTr("Classic") }, { v: "glass", l: qsTr("Glass") }, { v: "retro", l: qsTr("Retro tiles") }]
            readonly property string style: Theme.retro ? "retro" : Theme.glass ? "glass" : "standard"
            readonly property var themes: [{ v: "system", l: qsTr("System") }, { v: "light", l: qsTr("Light") }, { v: "dark", l: qsTr("Dark") }, { v: "black", l: qsTr("Black") }]
            readonly property string theme: App.settings.theme || "system"
            // Wide: the whole window in small beside the choices.
            Loader {
                active: look.besides
                readonly property real room: look.width - choices.x - choices.width - Math.min(56, look.width * 0.04) - root.gutter
                readonly property real shape: root.width / Math.max(1, root.height)
                width: Math.min(room, 980, (look.height - 32) * shape)
                height: width / shape
                x: look.width - root.gutter - room + (room - width) / 2
                y: (look.height - height) / 2 - 8
                sourceComponent: Live {}
            }
            Page {
                id: choices
                x: look.besides ? root.gutter : 0
                width: look.besides ? Math.min(400, look.width * (root.low ? 0.5 : 0.34)) : look.width
                height: look.height
                columnWidth: look.besides ? width : width - 2 * root.gutter
                gap: root.wide && !root.low ? 24 : 16
                Title { width: parent.width; text: qsTr("Make it yours.") }
                // Phones: the app beside the layout and the theme.
                Row {
                    visible: !look.besides
                    width: parent.width
                    spacing: 16
                    Loader {
                        id: phonePreview
                        active: !look.besides
                        height: phoneChoices.height
                        width: Math.min(parent.width * 0.48, height * root.width / Math.max(1, root.height))
                        sourceComponent: Live { corner: Theme.retro ? 0 : 16 }
                    }
                    Column {
                        id: phoneChoices
                        width: parent.width - phonePreview.width - parent.spacing
                        spacing: 8
                        Label { text: qsTr("Style") }
                        Repeater {
                            model: look.styles
                            Choice {
                                required property var modelData
                                width: parent.width
                                text: modelData.l
                                on: modelData.v === look.style
                                onClicked: App.setSetting("uiMode", modelData.v)
                            }
                        }
                        Label { topPadding: 8; text: qsTr("Theme") }
                        Grid {
                            width: parent.width
                            columns: 2
                            spacing: 8
                            Repeater {
                                model: look.themes
                                Choice {
                                    required property var modelData
                                    width: (parent.width - 8) / 2
                                    text: modelData.l
                                    on: modelData.v === look.theme
                                    onClicked: App.setSetting("theme", modelData.v)
                                }
                            }
                        }
                    }
                }
                Column {
                    visible: look.besides
                    width: parent.width
                    spacing: 10
                    Label { text: qsTr("Style") }
                    Row {
                        width: parent.width
                        spacing: 8
                        Repeater {
                            model: look.styles
                            Choice {
                                required property var modelData
                                width: (parent.width - 16) / 3
                                text: modelData.l
                                on: modelData.v === look.style
                                onClicked: App.setSetting("uiMode", modelData.v)
                            }
                        }
                    }
                }
                Column {
                    visible: look.besides
                    width: parent.width
                    spacing: 10
                    Label { text: qsTr("Theme") }
                    Row {
                        width: parent.width
                        spacing: 8
                        Repeater {
                            model: look.themes
                            Choice {
                                required property var modelData
                                width: (parent.width - 24) / 4
                                text: modelData.l
                                on: modelData.v === look.theme
                                onClicked: App.setSetting("theme", modelData.v)
                            }
                        }
                    }
                }
                // Accent: Retro's own colours in Retro.
                Column {
                    width: parent.width
                    spacing: 10
                    Label { text: qsTr("Accent") }
                    Row {
                        id: accents
                        width: parent.width
                        readonly property real dot: Math.min(34, (width - 7 * 8) / 8)
                        spacing: Math.min(14, (width - 8 * dot) / 7)
                        Repeater {
                            model: Theme.retro ? ["retro-lime", "retro-cyan", "retro-cobalt", "retro-violet", "retro-magenta", "retro-red", "retro-orange", "retro-amber"]
                                               : ["mono", "violet", "indigo", "sky", "emerald", "amber", "ember", "rose"]
                            AbstractButton {
                                id: accentDot
                                required property string modelData
                                readonly property bool on: App.settings.accent === modelData || (!App.settings.accent && modelData === "mono")
                                width: accents.dot
                                height: width
                                focusPolicy: Qt.TabFocus
                                Accessible.name: Router.shade(modelData)
                                Accessible.role: Accessible.RadioButton
                                Accessible.checked: on
                                onClicked: App.setSetting("accent", modelData)
                                background: Rectangle {
                                    radius: Theme.retro ? 0 : width / 2
                                    color: Theme.retro ? Theme.retroAccents[accentDot.modelData]
                                         : (Theme.dark ? Theme.accents[accentDot.modelData].dark : Theme.accents[accentDot.modelData].light)
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.margins: -4
                                        radius: Theme.retro ? 0 : width / 2
                                        color: "transparent"
                                        border.width: 2
                                        border.color: Theme.text
                                        visible: accentDot.on
                                    }
                                }
                            }
                        }
                    }
                }
                Column {
                    visible: root.hasMedia("comic")
                    width: parent.width
                    spacing: 10
                    Label { text: qsTr("Comics open as") }
                    Segmented {
                        width: parent.width
                        fill: true
                        implicitHeight: 40
                        options: [{ value: "auto", label: qsTr("Automatic") }, { value: "strip", label: qsTr("Vertical strip") }, { value: "paged", label: qsTr("Pages") }]
                        value: ["strip", "paged"].indexOf(App.settings.readerMode) < 0 ? "auto" : App.settings.readerMode
                        onPicked: (v) => App.setSetting("readerMode", v)
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ 3. library
    Component {
        id: libraryStep
        Item {
            WelcomeLibrary { anchors.fill: parent; intro: root }
            // A backup dropped on it (computers).
            DropArea {
                id: drop
                anchors.fill: parent
                keys: ["text/uri-list"]
                onDropped: (event) => { if (event.hasUrls && event.urls.length) root.importFile(event.urls[0]) }
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 10
                    visible: drop.containsDrag
                    radius: Theme.retro ? 0 : 22
                    color: Theme.alpha(root.mark, 0.08)
                    border.width: 2
                    border.color: root.mark
                }
            }
        }
    }

    // ------------------------------------------------------------ 4. account
    // The scancore.onl account: your covers, and Google or email right there. "Not now" (top right) skips it; everything works without.
    Component {
        id: accountStepView
        Item {
            id: account
            property bool opened: false
            readonly property bool google: form.signupRules.google === true
            readonly property bool signedIn: Account.signedIn
            readonly property string who: Account.user.username || Account.user.email || ""
            // A sign in carries on to the next step by itself.
            Timer { id: onward; interval: 1100; onTriggered: if (root.key === "account") root.go(root.accountStep + 1) }
            Connections {
                target: Account
                function onChanged() { if (Account.signedIn && root.key === "account") onward.restart() }
            }
            function withGoogle() {
                opened = true
                form.continueInBrowser()
            }
            function withEmail() {
                opened = true
                form.go("signin")
            }

            WelcomeDeck {
                id: scene
                visible: root.wide || (!account.opened && !account.signedIn && !root.low)
                covers: coverSource
                own: Object.values(root.picks).map(p => p.cover)
                open: root.key === "account"
                x: root.gutter
                y: root.wide ? (account.height - height) / 2 : 8
                width: root.wide ? account.width - 2 * root.gutter - side.width - Math.min(64, account.width * 0.045) : account.width - 2 * root.gutter
                height: root.wide ? Math.min(420, account.height - 24) : Math.min(230, account.height * 0.34)
            }

            // The words and the ways in.
            Page {
                id: side
                x: root.wide ? account.width - root.gutter - width : 0
                y: root.wide ? 0 : (scene.visible ? scene.height + 8 : 0)
                width: root.wide ? Math.min(440, account.width * 0.4) : account.width
                height: account.height - y
                columnWidth: root.wide ? width : width - 2 * root.gutter
                gap: 20
                Column {
                    width: parent.width
                    spacing: 12
                    Title {
                        width: parent.width
                        text: account.signedIn ? qsTr("You're signed in.") : qsTr("Your shelf, everywhere.")
                    }
                    Body {
                        width: parent.width
                        text: account.signedIn ? qsTr("Your library syncs from now on.") : qsTr("Pick up on any device. Read with friends.")
                    }
                }
                Flow {
                    visible: !account.signedIn && !account.opened
                    width: parent.width
                    spacing: 8
                    Tag { iconName: "refresh-cw"; text: qsTr("Sync") }
                    Tag { iconName: "users"; text: qsTr("Friends") }
                    Tag { iconName: "message-circle"; text: qsTr("Comments") }
                }
                // Signed in: who.
                Row {
                    visible: account.signedIn
                    spacing: 14
                    Avatar { name: account.who; width: 52; height: 52 }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            text: account.who
                            color: Theme.text
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.textLg
                            font.weight: Font.DemiBold
                        }
                        Row {
                            spacing: 6
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "check"; size: 14; color: Theme.success }
                            Text { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Syncing"); color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
                        }
                    }
                }
                // Two big ways in.
                Column {
                    visible: !account.signedIn && !account.opened
                    width: parent.width
                    spacing: 10
                    Pill {
                        visible: account.google
                        width: parent.width
                        tall: 54
                        imageSource: "qrc:/branding/google.svg"
                        text: qsTr("Continue with Google")
                        onClicked: account.withGoogle()
                    }
                    Pill {
                        width: parent.width
                        tall: 54
                        primary: !account.google
                        iconName: "mail"
                        text: qsTr("Continue with email")
                        onClicked: account.withEmail()
                    }
                }
                // The form, once asked for.
                AuthForm {
                    id: form
                    visible: account.opened && !account.signedIn
                    width: parent.width
                    offerGoogle: false
                }
                ScButton {
                    visible: account.opened && !account.signedIn && form.mode !== "browser"
                    anchors.horizontalCenter: parent.horizontalCenter
                    variant: "plain"
                    text: qsTr("Other ways")
                    onClicked: account.opened = false
                }
                Text {
                    visible: !account.signedIn
                    width: parent.width
                    text: qsTr("Your library stays on this device too.")
                    wrapMode: Text.Wrap
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                }
            }
        }
    }

    // ------------------------------------------------------------ 5. ready
    Component {
        id: readyStep
        Item {
            id: ready
            readonly property var trackers: Trackers.services.filter(t => ["anilist", "mal", "mangabaka"].indexOf(t.key) >= 0)
            readonly property bool allowed: { App.dependOn(Qt.application.state); return Notifications.systemAllowed() }
            readonly property bool alerts: App.settings.notifyUpdates !== false && allowed
            readonly property string who: Account.user.username || Account.user.email || ""
            readonly property var summary: {
                const out = []
                out.push({ text: [Theme.retro ? qsTr("Retro tiles") : Theme.glass ? qsTr("Glass") : qsTr("Classic"),
                                  ({ system: qsTr("System"), light: qsTr("Light"), dark: qsTr("Dark"), black: qsTr("Black") })[App.settings.theme || "system"] || ""]
                                  .filter(s => s).join(" · ") })
                out.push({ text: root.media.concat(root.music ? ["music"] : []).map(m => root.mediaNames[m]).join(", ") })
                if (root.pickCount > 0) out.push({ text: root.pickCount === 1 ? qsTr("1 title picked") : qsTr("%1 titles picked").arg(root.pickCount) })
                if (root.importResult)
                    out.push({ text: root.importResult.imported === 1 ? qsTr("1 series added") : qsTr("%1 series added").arg(root.importResult.imported) })
                if (Account.signedIn) out.push({ text: qsTr("Sync on") })
                return out
            }

            // Laptops: the words and Start at the left, the extras at the right.
            Column {
                id: readyWords
                visible: root.wide
                x: root.gutter
                width: ready.width - 2 * root.gutter - extras.width - Math.min(72, ready.width * 0.05)
                anchors.verticalCenter: parent.verticalCenter
                spacing: 24
                Row {
                    visible: Account.signedIn
                    spacing: 14
                    Avatar { name: ready.who }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Signed in as %1").arg(ready.who)
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.DemiBold
                    }
                }
                Title { width: parent.width; big: 64; text: qsTr("You're all set.") }
                Flow {
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: ready.summary
                        Tag { required property var modelData; text: modelData.text; iconName: "check" }
                    }
                }
                Row {
                    spacing: 12
                    topPadding: 8
                    Pill {
                        tall: 60
                        text: Theme.retro ? qsTr("start reading") : qsTr("Start reading")
                        iconName: "chevron-right"
                        iconAfter: true
                        // Where a TV's remote lands on this step.
                        readonly property bool remoteFirst: true
                        onClicked: root.finish()
                    }
                    Pill {
                        visible: !!root.importResult && root.importResult.imported > 0
                        tall: 60
                        primary: false
                        text: qsTr("Open your library")
                        onClicked: { root.finish(); Router.go("library") }
                    }
                }
            }

            Page {
                id: extras
                x: root.wide ? ready.width - root.gutter - width : 0
                width: root.wide ? Math.min(460, ready.width * 0.4) : ready.width
                height: ready.height
                columnWidth: root.wide ? width : width - 2 * root.gutter
                gap: 12
                // Phones: the words above the extras (Start is at the bottom).
                Column {
                    visible: !root.wide
                    width: parent.width
                    spacing: 16
                    bottomPadding: 8
                    Title { width: parent.width; big: 44; text: qsTr("You're all set.") }
                    Flow {
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: ready.summary
                            Tag { required property var modelData; text: modelData.text; iconName: "check" }
                        }
                    }
                }
                Label { text: qsTr("Optional") }
                // New chapter alerts (and the system's permission with it).
                Panel {
                    width: parent.width
                    height: 76
                    IconTile { x: 18; anchors.verticalCenter: parent.verticalCenter; width: 40; height: 40; iconName: "bell" }
                    Text {
                        x: 72
                        width: parent.width - x - alertsToggle.width - 36
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("New chapter alerts")
                        elide: Text.ElideRight
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.DemiBold
                    }
                    Toggle {
                        id: alertsToggle
                        anchors.right: parent.right
                        anchors.rightMargin: 18
                        anchors.verticalCenter: parent.verticalCenter
                        checked: ready.alerts
                        Accessible.name: qsTr("New chapter alerts")
                        onToggled: {
                            App.setSetting("notifyUpdates", checked)
                            if (checked && !ready.allowed) {
                                App.setSetting("notificationsAsked", true)
                                Notifications.askPermission()
                                // On once the system says so.
                                checked = Qt.binding(() => ready.alerts)
                            }
                        }
                    }
                }
                // Trackers.
                Panel {
                    visible: ready.trackers.length > 0
                    width: parent.width
                    height: trackerColumn.implicitHeight + 36
                    Column {
                        id: trackerColumn
                        x: 18; y: 18
                        width: parent.width - 36
                        spacing: 10
                        Row {
                            spacing: 14
                            IconTile { width: 40; height: 40; iconName: "link" }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: qsTr("Connect a tracker")
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textMd
                                font.weight: Font.DemiBold
                            }
                        }
                        Repeater {
                            model: ready.trackers.map(t => ({ service: t.key }))
                            Item {
                                required property var modelData
                                width: parent.width
                                height: Math.max(40, connector.height)
                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 54
                                    anchors.right: connector.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: connector.label
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textMd
                                    elide: Text.ElideRight
                                }
                                TrackerConnect {
                                    id: connector
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    service: modelData.service
                                }
                            }
                        }
                    }
                }
                // Where music comes from (when music was picked).
                Panel {
                    id: musicPanel
                    visible: root.music
                    width: parent.width
                    // Narrow: the choice goes under its name.
                    readonly property bool stacked: width < 420
                    readonly property var options: [{ value: "sources", label: qsTr("Sources") }, { value: "ytm", label: qsTr("YouTube Music") }]
                    readonly property string mode: App.settings.musicMode === "ytm" ? "ytm" : "sources"
                    height: stacked ? 128 : 76
                    IconTile { x: 18; y: 18; width: 40; height: 40; iconName: "volume-2" }
                    Text {
                        x: 72
                        y: 18
                        height: 40
                        width: parent.width - x - (musicPanel.stacked ? 18 : musicFrom.width + 36)
                        verticalAlignment: Text.AlignVCenter
                        text: qsTr("Music from")
                        elide: Text.ElideRight
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.DemiBold
                    }
                    Segmented {
                        id: musicFrom
                        visible: !musicPanel.stacked
                        anchors.right: parent.right
                        anchors.rightMargin: 18
                        y: 18 + (40 - height) / 2
                        options: musicPanel.options
                        value: musicPanel.mode
                        onPicked: (v) => App.setSetting("musicMode", v)
                    }
                    Segmented {
                        visible: musicPanel.stacked
                        x: 18
                        y: 72
                        width: parent.width - 36
                        fill: true
                        options: musicPanel.options
                        value: musicPanel.mode
                        onPicked: (v) => App.setSetting("musicMode", v)
                    }
                }
            }
        }
    }

    ParallelAnimation {
        id: leave
        NumberAnimation { target: root; property: "opacity"; to: 0; duration: Motion.slow; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "scale"; to: 1.04; duration: Motion.slow; easing.type: Easing.OutCubic }
        onFinished: root.finished()
    }
}
