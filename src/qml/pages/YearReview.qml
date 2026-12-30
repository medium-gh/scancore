import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtQuick.Effects
import Scancore

// A year in SCANCORE on one card, to keep or share as a picture: what was
// read and watched, how much of it there was, and when.
Item {
    id: page
    property int year: new Date().getFullYear()
    property var task: Activity.year(year)
    property var stats: null
    readonly property Flickable scroller: flick
    onYearChanged: task = Activity.year(year)
    Connections {
        target: page.task
        function onFinished(result) { page.stats = result }
    }
    readonly property bool empty: stats !== null && stats.total.seconds < 60 && stats.total.units === 0
    readonly property bool ready: stats !== null && !empty

    function hours(seconds) {
        const h = Math.round(seconds / 3600)
        return seconds < 5400 ? qsTr("%1 min").arg(Math.round(seconds / 60)) : qsTr("%1 h").arg(h.toLocaleString(Router.locale, "f", 0))
    }
    function big(n) { return Number(n || 0).toLocaleString(Router.locale, "f", 0) }
    readonly property int busiest: {
        let best = -1, most = 0
        if (stats) stats.months.forEach((m, i) => { const v = m.seconds + m.units * 600; if (v > most) { most = v; best = i } })
        return best
    }
    // The six that say something about it.
    readonly property var figures: !stats ? [] : [
        { name: qsTr("Time"), value: stats.total.seconds, text: hours(stats.total.seconds) },
        { name: qsTr("Chapters"), value: stats.total.comic + stats.total.novel, text: big(stats.total.comic + stats.total.novel) },
        { name: qsTr("Episodes"), value: stats.total.anime, text: big(stats.total.anime) },
        { name: qsTr("Music"), value: stats.music?.seconds > 1800 && !(stats.total.anime && stats.total.comic + stats.total.novel) ? 1 : 0, text: hours(stats.music?.seconds || 0) },
        { name: qsTr("Days"), value: stats.activeDays, text: big(stats.activeDays) },
        { name: qsTr("Streak"), value: stats.longestStreak, text: stats.longestStreak === 1 ? qsTr("1 day") : qsTr("%1 days").arg(stats.longestStreak) },
        { name: qsTr("Busiest"), value: busiest + 1, text: busiest >= 0 ? Router.locale.standaloneMonthName(busiest, Locale.ShortFormat) : "" }].filter(f => f.value > 0).slice(0, 6)

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: body.height + 40

        Column {
            id: body
            y: Theme.compact ? 0 : 20
            width: flick.width
            TabHead {
                title: qsTr("Your year")
                showBack: true
                RoundButton { visible: Router.wrappedOut && page.ready; iconName: "sparkles"; tip: qsTr("Wrapped"); onClicked: Router.openWrapped(page.year) }
                RoundButton { iconName: "chevron-left"; tip: String(page.year - 1); onClicked: page.year -= 1 }
                RoundButton { visible: page.year < new Date().getFullYear(); iconName: "chevron-right"; tip: String(page.year + 1); onClicked: page.year += 1 }
                RoundButton {
                    visible: page.ready && page.figures.length > 0
                    iconName: "copy"
                    tip: qsTr("Copy text summary")
                    Accessible.name: tip
                    onClicked: {
                        const lines = [qsTr("SCANCORE %1 in Review").arg(page.year)]
                        for (let i = 0; i < page.figures.length; ++i) {
                            const f = page.figures[i]
                            lines.push(f.name + ": " + f.text)
                        }
                        App.copy(lines.join("\n"))
                        Router.toast(qsTr("Year summary copied"), "success")
                    }
                }
                RoundButton { visible: page.ready; iconName: "download"; tip: qsTr("Save picture"); onClicked: saveDialog.open() }
            }
            Item { width: 1; height: 14 }
            StateView {
                width: parent.width
                within: flick
                end: 40
                visible: !page.ready
                task: page.stats === null ? page.task : null
                empty: page.empty
                emptyTitle: qsTr("Nothing yet in ") + page.year
            }

            // The card that becomes the picture.
            Rectangle {
                id: card
                visible: page.ready
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property bool roomy: width >= 560
                readonly property int side: roomy ? 32 : 20
                readonly property var covers: Array.from(page.stats?.covers || page.stats?.top?.map(t => t.cover) || []).filter(Boolean)
                width: Math.min(parent.width - 2 * Theme.gutter, 640)
                height: inside.y + inside.height + 20
                radius: Math.round(26 * Theme.roundness)
                color: Theme.surface

                // What it was made of, laid at a slant behind the year.
                Item {
                    id: wall
                    width: parent.width
                    height: card.roomy ? 300 : 236
                    clip: true
                    // (Covers draw only where they are seen: the wall itself
                    // is what shows, cut to the card's corners.)
                    layer.enabled: card.visible
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: wallShape
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1
                    }
                    Row {
                        id: columns
                        readonly property real coverWidth: card.roomy ? 126 : 98
                        x: -14
                        y: -26
                        spacing: 8
                        rotation: -4
                        transformOrigin: Item.TopLeft
                        Repeater {
                            model: card.covers.length ? Math.ceil((wall.width + 40) / (columns.coverWidth + 8)) : 0
                            Column {
                                id: stack
                                required property int index
                                topPadding: [0, 42, -22, 24, 6, 34, -12][index % 7]
                                spacing: 8
                                Repeater {
                                    model: 3
                                    Cover {
                                        required property int index
                                        width: columns.coverWidth
                                        height: Math.round(width * 1.43)
                                        radius: 10
                                        source: card.covers[(stack.index * 3 + index) % card.covers.length] || ""
                                    }
                                }
                            }
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.alpha(card.color, 0.1) }
                            GradientStop { position: 0.45; color: Theme.alpha(card.color, 0.35) }
                            GradientStop { position: 0.96; color: card.color }
                        }
                    }
                }
                Item {
                    id: wallShape
                    width: wall.width
                    height: wall.height
                    visible: false
                    layer.enabled: card.visible
                    Rectangle { width: parent.width; height: parent.height + card.radius; radius: card.radius }
                }
                Text {
                    x: card.side
                    y: wall.height - height + 6
                    text: page.year
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: card.roomy ? 92 : 72
                    font.weight: Font.Bold
                    font.letterSpacing: -2.5
                }
                Column {
                    id: inside
                    x: card.side
                    y: wall.height + 14
                    width: parent.width - 2 * x
                    Grid {
                        id: numbers
                        width: parent.width
                        columns: 3
                        columnSpacing: 10
                        rowSpacing: 16
                        Repeater {
                            model: page.figures
                            Column {
                                required property var modelData
                                width: (numbers.width - 20) / 3
                                Text {
                                    width: parent.width
                                    text: parent.modelData.text
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: 14
                                    color: Theme.text
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: card.roomy ? 28 : 22
                                    font.weight: Font.DemiBold
                                }
                                Text { width: parent.width; text: parent.modelData.name; elide: Text.ElideRight; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 13 }
                            }
                        }
                    }
                    Item { width: 1; height: 20 }
                    // Month by month.
                    Row {
                        id: months
                        readonly property real most: Math.max(1, ...Array.from(page.stats?.months || [], m => m.seconds))
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: page.stats?.months || []
                            Column {
                                id: month
                                required property var modelData
                                required property int index
                                readonly property bool lit: index === page.busiest
                                width: (months.width - 66) / 12
                                spacing: 6
                                Item {
                                    width: parent.width
                                    height: card.roomy ? 84 : 64
                                    Rectangle {
                                        anchors.bottom: parent.bottom
                                        width: parent.width
                                        height: Math.max(3, Math.round(parent.height * month.modelData.seconds / months.most))
                                        radius: Math.min(5, height / 2)
                                        color: month.lit ? Theme.accent : Theme.mix(Theme.surface, Theme.text, 0.16)
                                    }
                                }
                                Text {
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: Router.locale.standaloneMonthName(month.index, Locale.NarrowFormat)
                                    color: month.lit ? Theme.text : Theme.textFaint
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                }
                            }
                        }
                    }
                    Item { width: 1; height: 18 }
                    // Media share bar (comic, novel, anime, music).
                    Column {
                        readonly property var parts: {
                            const s = page.stats
                            if (!s || !s.total) return []
                            const byMedia = s.total.byMedia || {}
                            const comic = Number(byMedia.comic || 0)
                            const novel = Number(byMedia.novel || 0)
                            const anime = Number(byMedia.anime || 0)
                            const music = Number((s.music && s.music.seconds) || 0)
                            const sum = comic + novel + anime + music
                            if (sum <= 0) return []
                            return [
                                { label: qsTr("Comics"), seconds: comic, color: Theme.accent },
                                { label: qsTr("Novels"), seconds: novel, color: Theme.mix(Theme.accent, "#34d399", 0.65) },
                                { label: qsTr("Shows"), seconds: anime, color: Theme.mix(Theme.accent, "#60a5fa", 0.65) },
                                { label: qsTr("Music"), seconds: music, color: Theme.mix(Theme.accent, "#fbbf24", 0.65) }
                            ].filter(p => p.seconds > 0).map(p => Object.assign(p, { share: p.seconds / sum }))
                        }
                        visible: parts.length > 0
                        width: parent.width
                        spacing: 6
                        Row {
                            id: mediaBar
                            width: parent.width
                            height: 10
                            spacing: 2
                            Repeater {
                                model: parent.parent.parts
                                Rectangle {
                                    required property var modelData
                                    height: mediaBar.height
                                    width: Math.max(6, (mediaBar.width - Math.max(0, mediaBar.parent.parts.length - 1) * 2) * modelData.share)
                                    radius: 5
                                    color: modelData.color
                                }
                            }
                        }
                        Flow {
                            width: parent.width
                            spacing: 12
                            Repeater {
                                model: parent.parent.parts
                                Row {
                                    required property var modelData
                                    spacing: 5
                                    Rectangle { width: 8; height: 8; radius: 4; color: modelData.color; anchors.verticalCenter: parent.verticalCenter }
                                    Text {
                                        text: modelData.label + " " + Math.round(modelData.share * 100) + "%"
                                        color: Theme.textMuted
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                    }
                                }
                            }
                        }
                    }
                    Item {
                        width: 1
                        height: ((page.stats?.genres || []).length > 0 || (page.stats?.author && page.stats.author.name)) ? 14 : 0
                    }
                    Flow {
                        visible: (page.stats?.genres || []).length > 0 || !!(page.stats?.author && page.stats.author.name)
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: Array.from(page.stats?.genres || []).slice(0, 5)
                            Rectangle {
                                required property var modelData
                                height: 24
                                width: genreLbl.implicitWidth + 16
                                radius: 12
                                color: Theme.mix(Theme.surface, Theme.text, 0.08)
                                Text {
                                    id: genreLbl
                                    anchors.centerIn: parent
                                    text: modelData.name || ""
                                    textFormat: Text.PlainText
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                            }
                        }
                        Rectangle {
                            visible: !!(page.stats?.author && page.stats.author.name)
                            height: 24
                            width: authorLbl.implicitWidth + 16
                            radius: 12
                            color: Theme.alpha(Theme.accent, 0.16)
                            Text {
                                id: authorLbl
                                anchors.centerIn: parent
                                text: qsTr("Author: %1").arg((page.stats?.author && page.stats.author.name) || "")
                                textFormat: Text.PlainText
                                color: Theme.accent
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                    Item { width: 1; height: 18 }
                    // Read and watched most.
                    Row {
                        id: most
                        readonly property var list: Array.from(page.stats?.top || []).slice(0, card.roomy ? 6 : 5)
                        width: parent.width
                        spacing: 10
                        Repeater {
                            model: most.list
                            Cover {
                                required property var modelData
                                width: (most.width - 10 * ((card.roomy ? 6 : 5) - 1)) / (card.roomy ? 6 : 5)
                                height: Math.round(width * 1.45)
                                radius: 9
                                source: modelData.cover || ""
                                title: modelData.title || ""
                                titleSize: 10
                                titleMargin: 6
                            }
                        }
                    }
                    Item { width: 1; height: 18 }
                    Item {
                        width: parent.width
                        height: brand.height
                        Text { id: brand; text: "SCANCORE"; color: Theme.mix(Theme.text, Theme.textMuted, 0.4); font.family: Theme.fontDisplay; font.pixelSize: 13; font.weight: Font.DemiBold; font.letterSpacing: 1.6 }
                        Text { anchors.right: parent.right; anchors.baseline: brand.baseline; text: Social.who; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: 13 }
                    }
                }
            }
        }
    }

    FileDialog {
        id: saveDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "png"
        nameFilters: [qsTr("PNG picture (*.png)")]
        selectedFile: "scancore-" + page.year + ".png"
        onAccepted: {
            const file = selectedFile
            // Twice the size on screen, so it stays sharp when shared.
            card.grabToImage((result) => {
                const saved = Activity.saveImage(result.image, file)
                Router.toast(saved ? qsTr("Picture saved") : qsTr("Could not save the picture"), saved ? "success" : "error")
            }, Qt.size(card.width * 2, card.height * 2))
        }
    }
}
