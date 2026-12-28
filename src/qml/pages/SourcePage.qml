import QtQuick
import QtQuick.Controls.Basic
import Scancore

// One source by itself: its popular and latest lists, and searches with its
// own filters, a page at a time as the list scrolls. Comics' and anime's
// extensions and novels' plugins alike.
SourceFeed {
    id: page
    onFresh: flick.scrollTo(0)
    Component.onCompleted: if (query) field.text = query

    FilterSheet { id: filterSheet; onFiltersApplied: (states) => page.setFilters(states) }
    LazyPanel { id: settingsDialog; SourceSettingsDialog {} }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60
        // The next page loads before the end comes into view.
        onContentYChanged: if (contentY + height > contentHeight - 1200 && page.items.length) page.more()

        Column {
            id: column
            width: parent.width
            spacing: 20

            PageHeader {
                title: page.info.label || ""
                subtitle: [page.info.languageName, (page.info.base || "").replace(/^https?:\/\//, "")].filter(s => s).join(" · ")
                showBack: true
                Row {
                    spacing: 4
                    IconButton {
                        iconName: page.info.pinned ? "pin-off" : "pin"
                        active: page.info.pinned === true
                        tip: page.info.pinned ? qsTr("Unpin") : qsTr("Pin")
                        onClicked: Extensions.setPinned(page.sourceKey, page.info.pinned !== true)
                    }
                    IconButton {
                        visible: page.sourceKey === "aniyomi:local"
                        iconName: "list-checks"
                        active: OwnVideos.open > 0
                        tip: qsTr("What was found")
                        onClicked: Router.openVideoMatches()
                    }
                    IconButton {
                        iconName: "eye-off"
                        tip: qsTr("Hide source")
                        visible: page.sourceKey !== "local"
                        onClicked: {
                            const hidden = Object.assign({}, App.settings.hiddenSources || {})
                            hidden[page.sourceKey] = page.info.label
                            App.setSetting("hiddenSources", hidden)
                            Router.back()
                        }
                    }
                    IconButton {
                        visible: page.info.extension === true
                        iconName: "sliders-horizontal"
                        tip: qsTr("Source settings")
                        onClicked: settingsDialog.get().start(page.sourceKey, page.info.label)
                    }
                    IconButton {
                        visible: !!page.info.base && (App.embeddedBrowser || App.platform === "android" || Qt.platform.os === "ios")
                                 && /^https?:\/\//i.test(page.info.base) && !App.protectedSite(page.info.base)
                        iconName: "globe"
                        tip: qsTr("Open in WebView")
                        onClicked: Router.openSiteCheck(page.info.base, true)
                    }
                    IconButton {
                        visible: !!page.info.base
                        iconName: "external-link"
                        tip: qsTr("Open in browser")
                        onClicked: App.openUrl(page.info.base)
                    }
                }
            }

            Flow {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 10
                ScButton {
                    visible: page.wtr
                    iconName: "search"
                    text: qsTr("Search WTR-LAB")
                    onClicked: Router.openWtr("https://wtr-lab.com/en/novel-list#search")
                }
                Segmented {
                    visible: !page.wtr
                    options: page.info.browseLatest
                        ? [{ value: "popular", label: qsTr("Popular") }, { value: "latest", label: qsTr("Latest") }]
                        : [{ value: "popular", label: qsTr("Popular") }]
                    value: page.listing === "search" ? "" : page.listing
                    onPicked: (v) => {
                        field.text = ""
                        page.show(v)
                    }
                }
                SearchField {
                    id: field
                    visible: !page.wtr
                    width: Math.min(420, parent.width - (Theme.compact ? 0 : 360))
                    placeholderText: qsTr("Search ") + (page.info.label || "")
                    onSubmitted: (text) => page.search(text)
                }
                ScButton {
                    visible: page.filterDefaults.length > 0
                    text: page.filterCount ? qsTr("Filters (") + page.filterCount + ")" : qsTr("Filters")
                    iconName: "funnel"
                    variant: page.filterCount ? "primary" : "secondary"
                    onClicked: filterSheet.start(page.filterDefaults, page.filterStates)
                }
            }

            Text {
                x: Theme.gutter
                width: parent.width - 2 * x
                visible: page.cached
                color: Theme.textMuted
                wrapMode: Text.Wrap
                text: page.task?.loading ? qsTr("Showing saved results while refreshing…")
                    : qsTr("Showing saved results. %1").arg(page.task?.error || "")
            }
            ScButton {
                x: Theme.gutter
                visible: page.timedOut && page.canChooseSection && !page.query
                text: qsTr("Choose another section")
                onClicked: filterSheet.start(page.filterDefaults, page.filterStates)
            }
            Select {
                x: Theme.gutter
                visible: page.alternativeSources.length > 0
                model: page.alternativeSources
                title: qsTr("Try another source")
                displayText: title
                onPicked: key => Router.openSource(key, page.query ? "search" : "popular", page.query, page.mediaKind)
            }
            CoverGrid {
                items: page.shownItems
                onOpened: (it, cover) => Router.openSeries(it, cover)
            }

            StateView {
                width: parent.width
                within: flick
                end: 60
                visible: page.shownItems.length === 0
                task: page.task
                error: page.problem
                empty: page.task !== null && page.task.ok && page.shownItems.length === 0
                emptyTitle: qsTr("Nothing here")
                emptyText: page.listing === "search" ? qsTr("Try other words or fewer filters.") : ""
                onRetry: page.reload()
            }

            // The next page.
            Item {
                width: parent.width
                height: 60
                visible: (page.cached && page.shownItems.length > 0) ||
                    (page.items.length > 0 && (page.hasNext || (page.task && !page.task.ok && !page.task.loading)))
                Spinner { anchors.centerIn: parent; size: 20; visible: page.task !== null && page.task.loading }
                ScButton {
                    anchors.centerIn: parent
                    visible: page.hasNext && page.task && page.task.ok && (page.wtr || (!!page.mediaKind && page.shownItems.length === 0))
                    text: qsTranslate("AnimeBrowse", "Load more")
                    onClicked: page.more()
                }
                ScButton {
                    anchors.centerIn: parent
                    visible: page.task !== null && !page.task.loading && !page.task.ok
                    text: qsTr("Try again")
                    onClicked: page.more(true)
                }
            }
        }
    }

    BackToTop { flick: flick }
}
