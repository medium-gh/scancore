import QtCore
import QtQuick
import QtQuick.Dialogs
import Scancore

// A list as one picture to send: its name and its first titles in the order
// they stand, numbered or not. Drawn and saved on this device.
SheetDialog {
    id: sheet
    property string name: ""
    // Library entries, or anything with a title and a cover.
    property var items: []
    property int most: 10
    property bool numbers: true
    readonly property var shown: items.slice(0, most)
    readonly property bool shares: App.platform === "android"
    panelWidth: 520
    heading: qsTr("List as a picture")

    function show(title, entries) {
        name = title
        items = Array.from(entries).slice(0, 20)
        most = items.length > 6 ? 10 : 6
        open()
    }
    function picture(done) { card.grabToImage((shot) => done(shot), Qt.size(card.width, card.height)) }
    function share() {
        picture((shot) => {
            const file = App.sharedPath("list", "png")
            if (!App.savePicture(shot.image, Qt.resolvedUrl("file://" + file)) || !App.shareFile(file, "image/png", sheet.name))
                Router.toast(qsTranslate("NativePlayer", "The picture could not be saved"), "error")
        })
    }

    Item {
        width: parent.width
        height: Math.round(card.height * card.scale)
        // Laid out at the size it is saved in, shown smaller.
        Rectangle {
            id: card
            readonly property int side: 72
            readonly property int columns: sheet.shown.length > 6 ? 5 : 3
            width: 1080
            height: rows.height + 2 * side
            scale: parent.width / width
            transformOrigin: Item.TopLeft
            color: Theme.base
            Column {
                id: rows
                x: card.side
                y: card.side - 10
                width: parent.width - 2 * x
                Text {
                    width: parent.width
                    text: sheet.name
                    textFormat: Text.PlainText
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: 84
                    font.weight: Font.Bold
                    font.letterSpacing: -2
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                Item { width: 1; height: 44 }
                Grid {
                    id: grid
                    width: parent.width
                    columns: card.columns
                    columnSpacing: card.columns > 3 ? 22 : 30
                    rowSpacing: card.columns > 3 ? 30 : 38
                    Repeater {
                        model: sheet.visible ? sheet.shown : []
                        Column {
                            id: title
                            required property var modelData
                            required property int index
                            width: Math.floor((grid.width - (grid.columns - 1) * grid.columnSpacing) / grid.columns)
                            spacing: 12
                            Cover {
                                width: parent.width
                                height: Math.round(width * 1.45)
                                radius: 18
                                source: title.modelData.cover || ""
                                referer: Router.refererOf(title.modelData)
                                title: title.modelData.title || ""
                                titleSize: 24
                                titleMargin: 14
                            }
                            Row {
                                width: parent.width
                                spacing: 10
                                Text {
                                    id: place
                                    visible: sheet.numbers
                                    text: title.index + 1
                                    color: Theme.text
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: card.columns > 3 ? 26 : 32
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    anchors.baseline: sheet.numbers ? place.baseline : undefined
                                    width: parent.width - (sheet.numbers ? place.width + 10 : 0)
                                    text: title.modelData.title || ""
                                    textFormat: Text.PlainText
                                    color: Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: card.columns > 3 ? 22 : 27
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
                Item { width: 1; height: 46 }
                Text { text: "SCANCORE"; color: Theme.textMuted; font.family: Theme.fontDisplay; font.pixelSize: 28; font.weight: Font.DemiBold; font.letterSpacing: 3.4 }
            }
        }
    }
    SheetChips {
        options: [6, 10, 20].filter((n, i, all) => i === 0 || sheet.items.length > all[i - 1]).map(n => ({ text: String(Math.min(n, sheet.items.length)), on: sheet.most === n, run: () => sheet.most = n }))
            .concat([{ text: qsTranslate("AnimeDetails", "Numbers"), on: sheet.numbers, run: () => sheet.numbers = !sheet.numbers }])
    }

    actions: [
        ScButton {
            visible: sheet.shares
            text: qsTranslate("CrashReportsDialog", "Share")
            iconName: "share-2"
            variant: "primary"
            onClicked: sheet.share()
        },
        ScButton {
            text: qsTranslate("YearReview", "Save picture")
            iconName: "download"
            variant: sheet.shares ? "secondary" : "primary"
            onClicked: saver.ask()
        }
    ]
    FileDialog {
        id: saver
        fileMode: FileDialog.SaveFile
        defaultSuffix: "png"
        nameFilters: [qsTranslate("YearReview", "PNG picture (*.png)")]
        currentFolder: App.mobile ? "" : StandardPaths.writableLocation(StandardPaths.PicturesLocation)
        function ask() {
            const file = ("SCANCORE " + sheet.name).replace(/[\\/:*?"<>|]+/g, " ").trim() + ".png", folder = String(currentFolder || "")
            selectedFile = folder ? folder + "/" + encodeURIComponent(file) : file
            open()
        }
        onAccepted: {
            const file = selectedFile
            sheet.picture((shot) => {
                const ok = App.savePicture(shot.image, file)
                Router.toast(ok ? qsTranslate("NativePlayer", "Picture saved") : qsTranslate("NativePlayer", "The picture could not be saved"), ok ? "success" : "error")
            })
        }
    }
}
