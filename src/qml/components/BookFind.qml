import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Finding words in a book: in every chapter that is here (a book on this
// device, a chapter saved or read lately), each place with the words round
// it. Computers keep it open beside the text.
Popup {
    id: find
    required property string seriesId
    required property var chapters
    // The chapter being read.
    required property int at
    // {chapter, block, start, end, quote}
    signal picked(var place)
    property var task: null
    property var places: []
    property int looked: 0
    property string asked: ""
    readonly property bool busy: !!task && task.loading
    // As high as what it holds, up to this.
    property real most: 600
    property EasedHeight grown: EasedHeight { of: Math.min(find.most, find.topPadding + find.bottomPadding + field.height + (list.contentHeight > 0 ? 6 + list.contentHeight : 0)); shown: find.visible }
    height: Math.min(most, grown.height)
    enter: Motion.popIn
    exit: Motion.popOut
    padding: 6
    onOpened: {
        field.forceActiveFocus(Qt.TabFocusReason)
        field.selectAll()
        if (Theme.touch) Qt.inputMethod.show()
    }
    onAboutToHide: if (Theme.touch) Qt.inputMethod.hide()

    function ask(text) {
        // (One sign says something in Chinese or Japanese.)
        const q = text.length > 1 || /[\u3040-\u9fff\uac00-\ud7af]/.test(text) ? text : ""
        if (q === asked) return
        asked = q
        if (task) task.cancel()
        task = null
        places = []
        looked = 0
        list.currentIndex = -1
        if (!q) return
        const t = Novels.find(seriesId, chapters.map(c => String(c.url || "")), q)
        task = t
        const show = r => { if (find.task === t) { find.places = r.places; find.looked = r.looked } }
        t.progressed.connect(show)
        t.finished.connect(show)
    }
    function pick(i) {
        if (i < 0 || i >= places.length) return
        list.currentIndex = i
        list.positionViewAtIndex(i, ListView.Contain)
        if (Theme.compact) close()
        picked(places[i])
    }
    Timer { id: pause; interval: 300; onTriggered: find.ask(field.text.trim()) }

    background: SurfacePanel { radius: Theme.radiusLg; origin: Qt.point(width, 0); border.width: 1; border.color: Theme.borderStrong }
    contentItem: Item {
        SearchField {
            id: field
            width: parent.width
            placeholderText: qsTr("Find in this book")
            onTextChanged: pause.restart()
            onSubmitted: {
                if (find.asked !== text.trim()) { pause.stop(); find.ask(text.trim()) }
                else if (!Theme.touch) find.pick((list.currentIndex + 1) % Math.max(1, find.places.length))
            }
            Keys.onDownPressed: if (list.count) { list.currentIndex = Math.max(0, list.currentIndex); list.forceActiveFocus(Qt.TabFocusReason) }
            Keys.onEscapePressed: find.close()
        }
        ListView {
            id: list
            y: field.height + 6
            width: parent.width
            height: Math.max(0, find.most - find.topPadding - find.bottomPadding - y)
            clip: true
            currentIndex: -1
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            keyNavigationEnabled: true
            model: find.places
            ScrollBar.vertical: ScScrollBar {}
            Keys.onReturnPressed: find.pick(currentIndex)
            Keys.onEnterPressed: find.pick(currentIndex)
            section.property: "modelData.chapter"
            delegate: ItemDelegate {
                id: row
                required property var modelData
                required property int index
                readonly property bool heads: index === 0 || find.places[index - 1].chapter !== modelData.chapter
                readonly property bool isCurrent: ListView.isCurrentItem
                width: list.width
                padding: 10
                topPadding: heads ? 12 : 6
                bottomPadding: 6
                onClicked: find.pick(index)
                background: Rectangle { radius: Theme.radiusSm; color: row.isCurrent ? Theme.surface3 : row.hovered ? Theme.surface2 : "transparent" }
                contentItem: Column {
                    spacing: 3
                    Text {
                        visible: row.heads
                        width: parent.width
                        text: Router.unitText((find.chapters[row.modelData.chapter] || {}).title)
                        color: row.modelData.chapter === find.at ? Theme.text : Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                        bottomPadding: 2
                    }
                    Text {
                        width: parent.width
                        text: row.modelData.words
                        textFormat: Text.StyledText
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                }
            }
            footer: Item {
                width: list.width
                height: note.text ? note.implicitHeight : 0
                Text {
                    id: note
                    // Only what is here was looked through.
                    readonly property bool partly: !!find.asked && !find.busy && find.looked < find.chapters.length
                    width: parent.width
                    padding: 12
                    text: !find.asked || (find.busy && find.places.length) ? "" : find.busy ? qsTranslate("NovelReader", "Loading…")
                        : (find.places.length ? "" : qsTranslate("HistoryPage", "Nothing matches") + (partly ? " · " : ""))
                          + (partly ? qsTr("%1 of %2 chapters are here").arg(find.looked).arg(find.chapters.length) : "")
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
            }
        }
    }
}
