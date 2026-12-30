import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The extensions here, what needs doing first, and what the repositories
// offer in one language. The search looks through both; an extension opens
// in a sheet, with its sources and all that can be done with it.
Item {
    id: page
    // "installed" or "available"
    property string tab: "installed"
    property string query: ""
    property string media: ""
    property string repo: ""
    // Available: a language's name, "*" for all of them; its own from the
    // start.
    property string language: ""
    // Installed quick filter: "all" | "updates" | "untrusted" | "errors"
    property string statusFilter: "all"
    property bool searching: false
    readonly property Flickable scroller: list
    readonly property bool inUse: query.length > 0
    readonly property bool showStatusFiltered: tab === "installed" && statusFilter !== "all"
    function search(text) { head.field.text = text }

    property var runtimeTask: null
    property var updateTask: null
    property var refreshTask: null
    readonly property bool checking: !!refreshTask && refreshTask.loading

    readonly property var repositories: { App.dependOn(Extensions.revision); return Extensions.repositories() }
    readonly property var failing: repositories.filter(r => r.error)
    readonly property int installedCount: { App.dependOn(Extensions.revision); return Extensions.installedCount() }
    readonly property bool bare: repositories.length === 0 && installedCount === 0
    readonly property string checkedLabel: {
        App.dependOn(Extensions.revision)
        return Extensions.checkedAt > 0 ? qsTr("Last checked %1").arg(Router.ago(Extensions.checkedAt)) : ""
    }
    readonly property var statusRows: {
        App.dependOn(Extensions.revision)
        if (page.tab !== "installed" || page.statusFilter === "all") return []
        const kind = page.media === "comic" ? "mihon" : page.media === "novel" ? "lnreader"
            : page.media === "anime" ? "aniyomi" : page.media === "music" ? "music" : ""
        const all = Array.from(Extensions.installedBrief(kind, page.query) || [])
        return all.filter(function(item) {
            if (page.statusFilter === "updates") return !!item.update
            if (page.statusFilter === "untrusted") return item.trusted === false
            if (page.statusFilter === "errors") return !!item.problem || (item.brokenCount || 0) > 0
            return true
        })
    }
    readonly property var offers: {
        App.dependOn(Extensions.revision, App.settings.showNsfwSources)
        return page.repositories.length ? Extensions.availableSummary() : ({ count: 0, languages: [], own: "" })
    }
    readonly property string languageShown: tab !== "available" || language === "*" ? "" : language || offers.own || ""
    readonly property var kinds: {
        App.dependOn(Extensions.revision)
        const here = tab === "installed" ? Array.from(Extensions.installedKinds()) : repositories.map(r => r.media)
        return ["comic", "novel", "anime", "music"].filter(k => here.indexOf(k) >= 0)
    }
    onKindsChanged: if (media && kinds.indexOf(media) < 0) media = ""
    readonly property var kindLook: ({ comic: [qsTr("Comics"), "book-open"], novel: [qsTr("Novels"), "book-text"], anime: [qsTranslate("ShowsPage", "Shows"), "tv"], music: [qsTr("Music"), "music"] })

    // A phone has one column, a wide window three.
    readonly property int across: 28
    readonly property int columns: width >= 1080 ? 3 : width >= 680 ? 2 : 1
    readonly property real cellWidth: Math.floor((width - 2 * Theme.gutter - (columns - 1) * across) / columns)

    ExtensionRows { id: rows }
    readonly property var wanted: ({ tab: tab, query: query, media: media, repo: tab === "available" ? repo : "", language: languageShown, columns: columns })
    readonly property var changes: [wanted, Extensions.revision, App.settings.showNsfwSources]
    onChangesChanged: Qt.callLater(showRows)
    property string shown: ""
    function showRows() {
        rows.show(wanted)
        // Another list starts at its top (the head may have grown with it).
        const now = JSON.stringify(wanted)
        if (shown && shown !== now) Qt.callLater(list.positionViewAtBeginning)
        shown = now
    }
    Component.onCompleted: {
        // Nothing here yet, but something to pick from.
        if (installedCount === 0 && repositories.length > 0) tab = "available"
        showRows()
    }

    property int offerRevision: 0
    readonly property var setupOffer: { App.dependOn(Extensions.revision, page.offerRevision); return Extensions.setupOffer() }
    Connections {
        target: Extensions
        function onSetupOfferChanged() { page.offerRevision++ }
    }
    // (Novel plugins and Mana's sources run in SCANCORE itself.)
    readonly property bool needsRuntime: !App.mobile && Extensions.runtimeAvailable && !Extensions.runtimeInstalled
        && (repositories.length === 0 || repositories.some(r => !["lnreader", "music", "mana"].includes(r.kind)))

    function openRepository(url) {
        repo = url
        media = ""
        language = "*"
        tab = "available"
        list.positionViewAtBeginning()
    }
    function shareSetup() {
        const link = Extensions.setupLink()
        if (App.mobile && App.shareText(link, qsTr("My SCANCORE extensions"))) return
        App.copy(link)
        Router.toast(qsTr("Setup link copied. Opening it adds your repositories and extensions."), "success")
    }
    function formatInstalledList(list) {
        const rows = Array.from(list || [])
        if (rows.length === 0) return ""
        const lines = []
        for (let i = 0; i < rows.length; i++) {
            const e = rows[i]
            const ver = e.version ? " (v" + e.version + ")" : ""
            const kind = e.kind ? " [" + e.kind + "]" : ""
            const srcCount = Array.isArray(e.sources) ? e.sources.length : Number(e.sourceCount || 0)
            const tail = srcCount > 0 ? " — " + srcCount + (srcCount === 1 ? " source" : " sources") : ""
            lines.push((e.name || e.pkg || "") + ver + kind + tail)
        }
        return lines.join("\n")
    }
    function copyInstalledList() {
        const list = Extensions.installedBrief("", "")
        const text = formatInstalledList(list)
        if (!text) {
            Router.toast(qsTr("Nothing installed yet."), "info")
            return
        }
        App.copy(text)
        const n = Array.from(list || []).length
        Router.toast(n === 1 ? qsTr("Copied 1 installed extension") : qsTr("Copied %1 installed extensions").arg(n), "success")
    }
    function openImportSetup() {
        const d = importSetup.get()
        d.value = ""
        d.open()
    }
    function applySetupLink(rawText) {
        const parsed = Extensions.readSetupLink(String(rawText || "").trim())
        if (!parsed || (!parsed.repos?.length && !parsed.packages?.length)) {
            Router.toast(qsTr("That is not a valid SCANCORE setup link."), "error")
            return
        }
        Router.openExtensionSetup(parsed, "link")
    }
    function check() {
        const task = Extensions.refreshRepositories()
        refreshTask = task
        task.finished.connect(n => Router.toast(n === 1 ? qsTr("1 update ready") : n > 1 ? qsTr("%1 updates ready").arg(n) : qsTr("Everything is up to date"), "success"))
        task.failed.connect(e => Router.toast(e, "error"))
    }
    function updateAll() {
        const task = Extensions.updateAll()
        updateTask = task
        task.finished.connect(r => Router.toast(r.installed === 1 ? qsTr("1 extension updated") : qsTr("%1 extensions updated").arg(r.installed), "success"))
        task.failed.connect(e => Router.toast(e, "error"))
    }
    function installing(id) { return Extensions.installing.indexOf(id) >= 0 }
    function install(item) {
        const task = Extensions.install(item.kind, item.pkg)
        // Says where its titles now are, with a way straight there.
        task.finished.connect(r => {
            if (!r.trusted) return askTrust({ kind: r.kind, pkg: r.pkg, name: r.name, signer: r.signer })
            const section = (kindLook[r.media])[0]
            Router.toast(qsTr("%1 installed, under %2 → Sources").arg(r.name).arg(section), "success",
                         r.source ? { label: qsTr("Browse"), run: () => Router.openSource(r.source) } : undefined)
        })
        task.failed.connect(e => Router.toast(e, "error"))
    }
    function askTrust(item) { const d = trust.get(); d.item = item; d.open() }
    function askRemove(item) { const d = remove.get(); d.item = item; d.open() }
    function openExtension(item) { sheet.get().show(item) }

    LazyPanel {
        id: remove
        ConfirmDialog {
            property var item: null
            heading: item ? qsTr("Remove %1?").arg(item.name) : ""
            message: qsTr("Its sources go. Your series stay.")
            confirmText: qsTr("Remove")
            destructive: true
            onConfirmed: Extensions.uninstall(item.kind, item.pkg)
        }
    }
    LazyPanel {
        id: trust
        ConfirmDialog {
            property var item: null
            heading: item ? qsTr("Trust %1?").arg(item.name) : ""
            message: item ? qsTr("It is not signed by a repository you added (key %1…). Extensions run code from the internet on this device; trust only ones you know.").arg(item.signer) : ""
            confirmText: qsTr("Trust")
            onConfirmed: Extensions.trust(item.kind, item.pkg)
        }
    }
    LazyPanel {
        id: importSetup
        ConfirmDialog {
            heading: qsTr("Import setup link")
            message: qsTr("Review repositories and extensions before installing.")
            asksText: true
            textLimit: 65537
            placeholder: qsTr("scancore://setup/...")
            confirmText: qsTr("Review")
            onConfirmed: page.applySetupLink(value)
        }
    }
    LazyPanel { id: sheet; ExtensionSheet { owner: page } }
    LazyPanel { id: repos; RepositoriesSheet { owner: page } }

    // Something to do before the rest: a line with its button.
    component Strip: Rectangle {
        id: strip
        property string iconName
        property string name
        property string detail
        property string action
        property bool busy: false
        property bool ready: true
        // How far along (below 0: not said).
        property real part: -1
        // An x that puts it away.
        property bool closes: false
        signal acted()
        signal closed()
        x: Theme.gutter
        width: list.width - 2 * Theme.gutter
        height: visible ? Math.max(60, says.implicitHeight + 24) : 0
        radius: Theme.radiusLg
        color: Theme.surface2
        clip: part >= 0
        Icon { id: mark; x: 16; anchors.verticalCenter: parent.verticalCenter; name: strip.iconName; size: 20; color: Theme.text }
        Column {
            id: says
            anchors.left: mark.right
            anchors.leftMargin: 14
            anchors.right: button.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text {
                width: parent.width
                text: strip.name
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: strip.detail
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
        ScButton {
            id: button
            anchors.right: strip.closes ? close.left : parent.right
            anchors.rightMargin: strip.closes ? 4 : 12
            anchors.verticalCenter: parent.verticalCenter
            compact: true
            variant: strip.part >= 0 ? "secondary" : "primary"
            text: strip.action
            loading: strip.busy
            enabled: strip.ready
            onClicked: strip.acted()
        }
        IconButton {
            id: close
            visible: strip.closes
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            iconName: "x"
            tip: qsTranslate("ExtensionSetupDialog", "Not now")
            onClicked: strip.closed()
        }
        Rectangle {
            visible: strip.part >= 0
            anchors.bottom: parent.bottom
            height: 3
            color: Theme.accent
            width: parent.width * Math.max(0, strip.part)
            Behavior on width { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
        }
    }

    Arrive { id: comes }
    ListView {
        id: list
        anchors.fill: parent
        model: page.showStatusFiltered ? null : rows
        clip: true
        keyNavigationEnabled: !App.tv
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        boundsBehavior: Flickable.StopAtBounds
        bottomMargin: 40 + GlassScene.clearance
        cacheBuffer: Math.max(0, Math.round(height * 0.6))
        reuseItems: true
        ScrollBar.vertical: ScScrollBar {}
        WheelScroll {}
        Component.onCompleted: GlassScene.track(list)
        header: Column {
            width: list.width
            Item { width: 1; height: head.above + head.height + 6 }
            Item {
                visible: !page.bare && !page.query
                width: parent.width
                height: words.height
                PageWords {
                    id: words
                    width: tools.x - x - 8
                    arrive: comes
                    options: [{ value: "installed", label: qsTr("Installed") }, { value: "available", label: qsTr("Available") }]
                    value: page.tab
                    onPicked: value => page.tab = value
                }
                Row {
                    id: tools
                    readonly property real most: list.width - 2 * Theme.gutter - words.wide - 14
                    x: parent.width - width - Theme.gutter + 6
                    height: parent.height
                    Pick {
                        visible: page.tab === "available" && page.offers.languages.length > 1
                        most: tools.most - (kindPick.visible ? kindPick.width : 0)
                        text: page.languageShown || qsTr("All languages")
                        options: [{ text: qsTr("All languages"), checked: !page.languageShown, run: () => page.language = "*" }]
                            .concat(Array.from(page.offers.languages).map(l => ({ text: l, checked: page.languageShown === l, run: () => page.language = l })))
                    }
                    Pick {
                        id: kindPick
                        visible: page.kinds.length > 1
                        iconName: page.media ? page.kindLook[page.media][1] : "layers"
                        text: page.media ? page.kindLook[page.media][0] : qsTr("All kinds")
                        iconOnly: Theme.compact
                        options: [{ text: qsTr("All kinds"), icon: "layers", checked: !page.media, run: () => page.media = "" }]
                            .concat(page.kinds.map(k => ({ text: page.kindLook[k][0], icon: page.kindLook[k][1], checked: page.media === k, run: () => page.media = k })))
                    }
                }
            }
            Item {
                visible: !page.bare && page.tab === "installed" && page.installedCount > 0
                width: parent.width
                height: visible ? statusChips.height + 12 : 0
                ChipRow {
                    id: statusChips
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - (checkedText.visible ? checkedText.implicitWidth + Theme.gutter + 12 : 0)
                    Chip {
                        text: qsTr("All")
                        selected: page.statusFilter === "all"
                        onClicked: page.statusFilter = "all"
                    }
                    Chip {
                        text: qsTr("Updates")
                        detail: Extensions.updateCount > 0 ? String(Extensions.updateCount) : ""
                        selected: page.statusFilter === "updates"
                        onClicked: page.statusFilter = "updates"
                    }
                    Chip {
                        text: qsTr("Untrusted")
                        selected: page.statusFilter === "untrusted"
                        onClicked: page.statusFilter = "untrusted"
                    }
                    Chip {
                        text: qsTr("Errors")
                        selected: page.statusFilter === "errors"
                        onClicked: page.statusFilter = "errors"
                    }
                }
                Text {
                    id: checkedText
                    visible: !Theme.compact && page.checkedLabel.length > 0
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gutter
                    anchors.verticalCenter: parent.verticalCenter
                    text: page.checkedLabel
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                }
            }
            Text {
                visible: !page.bare && Theme.compact && page.checkedLabel.length > 0 && page.tab === "installed"
                x: Theme.gutter
                text: page.checkedLabel
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                bottomPadding: 4
            }
            Column {
                visible: page.showStatusFiltered
                width: parent.width
                spacing: 6
                bottomPadding: 12
                Repeater {
                    model: page.statusRows
                    AbstractButton {
                        id: sRow
                        required property var modelData
                        x: Theme.gutter
                        width: list.width - 2 * Theme.gutter
                        height: 60
                        hoverEnabled: !Theme.touch
                        onClicked: page.openExtension(modelData)
                        background: Rectangle {
                            radius: Theme.radiusLg
                            color: sRow.hovered || sRow.pressed ? Theme.surface3 : Theme.surface2
                            border.width: sRow.visualFocus ? 2 : 0
                            border.color: Theme.accent
                        }
                        contentItem: Item {
                            Icon {
                                id: sIcon
                                x: 14
                                anchors.verticalCenter: parent.verticalCenter
                                name: page.kindLook[sRow.modelData.media]?.[1] || "puzzle"
                                size: 20
                                color: sRow.modelData.problem || (sRow.modelData.brokenCount || 0) > 0 ? Theme.danger
                                    : sRow.modelData.trusted === false ? Theme.warning : Theme.text
                            }
                            Column {
                                anchors.left: sIcon.right
                                anchors.leftMargin: 12
                                anchors.right: sBtn.left
                                anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Text {
                                    width: parent.width
                                    text: sRow.modelData.name || ""
                                    textFormat: Text.PlainText
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textMd
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    text: sRow.modelData.problem ? sRow.modelData.problem
                                        : sRow.modelData.trusted === false ? qsTr("Not trusted")
                                        : sRow.modelData.update ? qsTr("Update available · v%1").arg(sRow.modelData.version || "")
                                        : (sRow.modelData.brokenCount || 0) > 0 ? qsTr("%n failing source(s)", "", sRow.modelData.brokenCount)
                                        : ("v" + (sRow.modelData.version || ""))
                                    textFormat: Text.PlainText
                                    color: sRow.modelData.problem || (sRow.modelData.brokenCount || 0) > 0 ? Theme.danger
                                        : sRow.modelData.trusted === false ? Theme.warning : Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textXs
                                    elide: Text.ElideRight
                                }
                            }
                            ScButton {
                                id: sBtn
                                anchors.right: parent.right
                                anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                compact: true
                                variant: sRow.modelData.update || sRow.modelData.trusted === false ? "primary" : "secondary"
                                text: sRow.modelData.trusted === false ? qsTr("Trust")
                                    : sRow.modelData.update ? qsTr("Update") : qsTr("Open")
                                onClicked: {
                                    if (sRow.modelData.trusted === false) page.askTrust(sRow.modelData)
                                    else if (sRow.modelData.update) page.install(sRow.modelData)
                                    else page.openExtension(sRow.modelData)
                                }
                            }
                        }
                    }
                }
                StateView {
                    width: list.width
                    visible: page.showStatusFiltered && page.statusRows.length === 0
                    empty: visible
                    emptyTitle: qsTr("No extensions match this filter.")
                    actionText: qsTr("Show all")
                    onActed: page.statusFilter = "all"
                }
            }
            Item { width: 1; height: page.query || page.bare ? 4 : 10 }
            Column {
                id: strips
                visible: !page.query
                width: parent.width
                spacing: 8
                bottomPadding: implicitHeight > 0 ? 8 : 0
                readonly property bool any: offer.visible || runtime.visible || queue.visible || stale.visible || only.visible
                // Extensions the account's other devices have, or the
                // library's series come from, that are not here.
                Strip {
                    id: offer
                    readonly property int many: (page.setupOffer.packages || []).length
                    visible: many > 0 || (page.setupOffer.repos || []).length > 0
                    iconName: "puzzle"
                    name: many === 0 ? qsTr("Repositories from your other devices") : many === 1 ? qsTr("1 extension to set up") : qsTr("%1 extensions to set up").arg(many)
                    detail: [(page.setupOffer.devices || []).length ? qsTr("From %1").arg(page.setupOffer.devices.join(", ")) : "",
                             (page.setupOffer.series || 0) > 0 ? qsTr("for %n series in your library", "", page.setupOffer.series) : ""].filter(t => t).join(" · ")
                    action: qsTr("Review")
                    onActed: Router.openExtensionSetup(page.setupOffer, "account")
                    closes: true
                    onClosed: Extensions.dismissSetupOffer(page.setupOffer)
                }
                // Computers: extensions run in a separate download.
                Strip {
                    id: runtime
                    visible: page.needsRuntime
                    iconName: "package"
                    name: qsTr("Extensions runtime")
                    detail: Extensions.status || qsTr("About 100 MB")
                    action: qsTr("Install")
                    busy: Extensions.busyWith === "runtime"
                    ready: !Extensions.busy
                    onActed: page.runtimeTask = Extensions.installRuntime()
                }
                Strip {
                    id: queue
                    visible: Extensions.queueTotal > 0
                    iconName: "download"
                    name: qsTr("Installing %1 of %2").arg(Math.min(Extensions.queueDone + 1, Extensions.queueTotal)).arg(Extensions.queueTotal)
                    part: Extensions.queueDone / Math.max(1, Extensions.queueTotal)
                    action: qsTr("Stop")
                    onActed: Extensions.stopInstalls()
                }
                Strip {
                    id: stale
                    visible: page.tab === "available" && page.failing.length > 0
                    iconName: "wifi-off"
                    name: page.failing.length === 1 ? qsTr("%1 can't be reached").arg(page.failing[0].name) : qsTr("%1 repositories can't be reached").arg(page.failing.length)
                    detail: page.failing.length === 1 ? page.failing[0].error : page.failing.map(r => r.name).join(", ")
                    action: qsTr("Retry")
                    busy: page.checking
                    onActed: page.check()
                }
                // One repository's extensions.
                Item {
                    id: only
                    visible: page.tab === "available" && page.repo.length > 0
                    width: parent.width
                    height: visible ? 40 : 0
                    Chip {
                        x: Theme.gutter
                        roomy: true
                        selected: true
                        text: (page.repositories.find(r => r.url === page.repo) || {}).name || page.repo
                        trailingIcon: "x"
                        onClicked: { page.repo = ""; page.language = "" }
                    }
                }
            }

            // Nothing added yet: a place to paste a link, and nothing else.
            PageMiddle {
                id: middle
                visible: page.bare
                x: Theme.gutter
                width: list.width - 2 * Theme.gutter
                within: list
                least: bareRows.height + 48
                Column {
                    id: bareRows
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: middle.lean
                    width: parent.width
                    spacing: 14
                    Loader { anchors.horizontalCenter: parent.horizontalCenter; active: middle.visible; visible: active; sourceComponent: BlankCover {} }
                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("No repositories yet")
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.textLg
                        font.weight: Font.DemiBold
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 8
                        InlineField {
                            id: pasteField
                            width: Math.min(340, list.width - 2 * Theme.gutter - addButton.width - 8)
                            placeholderText: qsTr("Repository link")
                            inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                            onAccepted: Router.addRepository(text)
                        }
                        ScButton { id: addButton; text: qsTr("Add"); variant: "primary"; onClicked: Router.addRepository(pasteField.text) }
                    }
                }
            }
            StateView {
                width: list.width
                within: list
                visible: !page.bare && !page.showStatusFiltered && rows.count === 0
                empty: visible
                emptyTitle: page.query ? qsTr("No extension matches.") : page.tab === "installed" ? qsTr("Nothing installed yet.")
                    : page.offers.count > 0 ? qsTr("Nothing here in %1").arg(page.languageShown) : qsTr("Every extension is installed.")
                actionText: page.query ? "" : page.tab === "installed" && page.repositories.length ? qsTr("Available") : page.tab === "available" && page.languageShown && page.offers.count > 0 ? qsTr("All languages") : ""
                onActed: if (page.tab === "installed") words.pick("available"); else page.language = "*"
            }
        }
        delegate: ExtensionRow { width: list.width; owner: page; arrive: comes }
    }

    // A word that opens a choice; on a phone the kind is only its picture.
    component Pick: Item {
        id: pick
        property string text
        property string iconName
        property bool iconOnly: false
        property real most: 400
        property var options: []
        width: visible ? Math.min(implicitWidth, most) : 0
        implicitWidth: button.implicitWidth
        height: parent ? parent.height : 44
        AbstractButton {
            id: button
            anchors.fill: parent
            implicitWidth: (glyph.visible ? 24 : label.implicitWidth) + 34
            hoverEnabled: !Theme.touch
            focusPolicy: Qt.TabFocus
            Accessible.name: pick.text
            Accessible.role: Accessible.ButtonMenu
            property bool wasUp: false
            onPressed: wasUp = menu.visible || Date.now() - menu.hidAt < 150
            onClicked: if (!wasUp) menu.openAt(pick, pick.width - menu.implicitWidth, pick.height, pick.options)
            background: Rectangle {
                anchors.fill: parent
                anchors.topMargin: 3
                anchors.bottomMargin: 3
                radius: Theme.pill(height)
                color: Theme.alpha(Theme.text, button.pressed || menu.visible ? 0.12 : button.hovered ? 0.07 : 0)
                border.width: button.visualFocus ? 2 : 0
                border.color: Theme.accent
            }
            contentItem: Item {
                Icon {
                    id: glyph
                    visible: pick.iconOnly
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    name: pick.iconName
                    size: 20
                    color: button.hovered || menu.visible ? Theme.text : Theme.textMuted
                }
                Text {
                    id: label
                    visible: !pick.iconOnly
                    x: 8
                    width: parent.width - 34
                    anchors.verticalCenter: parent.verticalCenter
                    text: pick.text
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: button.hovered || menu.visible ? Theme.text : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Math.round(15 * Theme.textScale)
                    font.weight: Font.DemiBold
                }
                Icon {
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron-down"
                    size: 16
                    color: label.color
                    rotation: menu.opened ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                }
            }
        }
        ActionMenu {
            id: menu
            roomy: true
            property real hidAt: 0
            onAboutToHide: hidAt = Date.now()
        }
    }

    // (Not inside the list: its field would lose the keyboard whenever the
    // rows change. It moves with the list all the same.)
    TabHead {
        id: head
        readonly property int above: Theme.compact ? 0 : 20
        y: above + (list.headerItem ? list.headerItem.y : 0) - list.contentY
        visible: y + height > 0
        title: qsTr("Extensions")
        showBack: true
        searches: !page.bare
        hint: qsTr("Find an extension or site")
        fieldWidth: 320
        searchOpen: page.searching || page.query.length > 0
        moreCount: page.failing.length > 0 ? -1 : 0
        moreFor: () => [
            { text: qsTr("Repositories"), icon: "package", detail: page.repositories.length ? String(page.repositories.length) : "", run: () => repos.open() },
            page.repositories.length && { text: qsTr("Check for updates"), icon: "refresh-cw", enabled: !page.checking,
                detail: Extensions.checkedAt > 0 ? Router.ago(Extensions.checkedAt) : "", run: () => page.check() },
            !Profiles.restricted && { text: qsTr("18+"), icon: "eye", checked: App.settings.showNsfwSources === true, run: () => App.setSetting("showNsfwSources", App.settings.showNsfwSources !== true) },
            page.installedCount > 0 && { text: qsTr("Share this setup"), icon: "share-2", run: () => page.shareSetup() },
            !Profiles.restricted && { text: qsTr("Import setup link"), icon: "download", run: () => page.openImportSetup() },
            { text: qsTranslate("AddonsPage", "Add-ons"), icon: "puzzle", run: () => Router.openAddons("") },
            { text: qsTranslate("SourcesSettings", "Your servers"), icon: "server", run: () => Router.openSettings("sources") },
            page.installedCount > 0 && { text: qsTr("Copy installed list"), icon: "copy", run: () => page.copyInstalledList() },
            { text: qsTr("Diagnostics"), icon: "gauge", run: () => Router.openExtensionsDiagnostics() }].filter(Boolean)
        Component.onCompleted: field.text = page.query
        Connections {
            target: head.field
            function onTextChanged() { page.query = head.field.text.trim() }
            function onActiveFocusChanged() { if (!head.field.activeFocus) page.searching = false }
        }
        RoundButton {
            visible: head.barSearches && head.searches && !head.fieldRow
            iconName: "search"
            tip: qsTr("Find an extension or site")
            onClicked: { page.searching = true; head.field.forceActiveFocus() }
        }
        RoundButton { visible: !page.bare; iconName: "plus"; tip: qsTr("Add repository"); onClicked: Router.addRepository("") }
    }
    BackToTop { flick: list }
}
