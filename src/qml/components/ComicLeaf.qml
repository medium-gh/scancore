import QtQuick
import Scancore

// One screen of a comic read page by page: a page, half of a wide one, or two
// side by side, with all that lies on it (its translation, a hidden picture,
// what went wrong). The reader keeps three, so the next page is there before
// it is turned to.
Item {
    id: leaf
    // The reader, and its paged view.
    required property var comic
    required property var pager
    // The first page on it (-1: none), and which half of one split in two (0
    // the first in reading order).
    property int page: -1
    property int part: 0
    // Where it lies from the page in view, in reading order.
    readonly property int nowhere: 99
    property int place: nowhere
    readonly property bool front: pager.front === leaf
    readonly property var shown: page < 0 ? [] : pager.views[pager.viewOf(page)] || [page]
    readonly property bool split: comic.splitWide && !pager.twoUp && shown.length === 1 && pager.isWide(shown[0])
    // Its panels are looked for: to be led through them, or for a double tap
    // to zoom to one.
    readonly property string panelOrder: comic.guided || (comic.mode === "paged" && comic.doubleTapZoom) ? comic.direction : ""
    readonly property string half: split ? ((part === 0) !== pager.rtl ? "left" : "right") : ""
    // Its pictures are here, or will not come.
    readonly property bool ready: page >= 0 && done(pageImage) && (!pages.two || done(secondImage))
    function done(p) { return p.status === PanelImage.Ready || p.status === PanelImage.Error }

    readonly property alias first: pageImage
    readonly property alias second: secondImage
    readonly property alias zoomLayer: zoomLayer
    function fit() {
        zoomLayer.scale = 1
        zoomLayer.x = 0
        zoomLayer.y = 0
    }
    function url(k) {
        if (comic.mode !== "paged" || k >= shown.length || !comic.panels.length) return ""
        return comic.panels[Math.min(shown[k], comic.panels.length - 1)].url
    }

    // A little to the side of its place, as it comes in over another.
    property real nudge: 0
    width: pager.width
    height: pager.height
    x: pager.slide + place * pager.stride * pager.onward + nudge
    z: front ? 2 : 1
    visible: place !== nowhere

    Item {
        id: zoomLayer
        width: leaf.width
        height: leaf.height
        transformOrigin: Item.TopLeft
        // One page centred, or two meeting in the middle (in reading order:
        // right to left puts the first on the right).
        Item {
            id: pages
            anchors.fill: parent
            readonly property bool two: leaf.shown.length > 1
            readonly property real slot: two ? width / 2 : width
            PanelImage {
                id: pageImage
                // Decoded for the width it is fitted to, again sharper for a
                // zoom.
                fitIn: Qt.size(pages.slot, pages.height)
                zoom: Math.max(zoomLayer.scale, leaf.front ? leaf.comic.bubbleZoom : 1)
                readonly property real ratio: sourceWidth > 0 ? sourceHeight / sourceWidth : 1.45
                width: Math.min(pages.slot, pages.height / ratio)
                height: width * ratio
                x: !pages.two ? (pages.width - width) / 2 : leaf.pager.rtl ? pages.width / 2 : pages.width / 2 - width
                y: (pages.height - height) / 2
                source: leaf.url(0)
                referer: leaf.comic.referer
                cropBorders: leaf.comic.crop
                filter: leaf.comic.imageFilter
                sharpen: leaf.comic.sharpen
                half: leaf.half
                panelOrder: leaf.panelOrder
                maxDecodeWidth: 2400
                // A half is half the page's width.
                onLoaded: leaf.pager.noteShape(leaf.shown[0], half ? sourceWidth * 2 : sourceWidth, sourceHeight)
                // Hidden (PageFilter) unless asked to show it here.
                property bool revealed: false
                onSourceChanged: revealed = false
                opacity: hidden && !revealed ? 0 : 1
            }
            PanelImage {
                id: secondImage
                fitIn: Qt.size(pages.slot, pages.height)
                zoom: Math.max(zoomLayer.scale, leaf.front ? leaf.comic.bubbleZoom : 1)
                readonly property real ratio: sourceWidth > 0 ? sourceHeight / sourceWidth : 1.45
                visible: pages.two
                width: Math.min(pages.slot, pages.height / ratio)
                height: width * ratio
                x: leaf.pager.rtl ? pages.width / 2 - width : pages.width / 2
                y: (pages.height - height) / 2
                source: pages.two ? leaf.url(1) : ""
                panelOrder: leaf.panelOrder
                referer: leaf.comic.referer
                cropBorders: leaf.comic.crop
                filter: leaf.comic.imageFilter
                sharpen: leaf.comic.sharpen
                maxDecodeWidth: 2400
                onLoaded: leaf.pager.noteShape(leaf.shown[1], sourceWidth, sourceHeight)
                property bool revealed: false
                onSourceChanged: revealed = false
                opacity: hidden && !revealed ? 0 : 1
            }
            Repeater {
                model: [pageImage, secondImage]
                Item {
                    id: over
                    required property PanelImage modelData
                    required property int index
                    readonly property bool used: index < leaf.shown.length
                    x: modelData.x
                    y: modelData.y
                    width: modelData.width
                    height: modelData.height
                    Loader {
                        anchors.centerIn: parent
                        active: over.used && over.modelData.hidden && !over.modelData.revealed
                        sourceComponent: HiddenPicture { onShow: over.modelData.revealed = true }
                    }
                    // Translated over (not with borders cropped, whose edges
                    // the translation does not know).
                    Loader {
                        anchors.fill: parent
                        active: over.used && leaf.comic.translating && !leaf.comic.crop
                        visible: !leaf.comic.readingText
                        sourceComponent: TranslationLayer {
                            translating: true
                            url: over.modelData.source
                            referer: leaf.comic.referer
                            from: leaf.comic.translateFrom
                            half: over.modelData.half
                            context: leaf.comic.translateContext(leaf.comic.panels, leaf.shown[over.index] ?? 0, leaf.comic.index)
                        }
                    }
                }
            }
        }
    }
    // Panel by panel: the rest of the page, darkened around the panel in view
    // (following the zoom as it moves).
    Loader {
        anchors.fill: parent
        active: leaf.front && leaf.pager.guiding
        sourceComponent: Item {
            id: shades
            readonly property var box: leaf.pager.guidedPanels[leaf.pager.panelAt] || null
            readonly property real edgeL: box ? zoomLayer.x + (pageImage.x + box.x * pageImage.width) * zoomLayer.scale : 0
            readonly property real edgeT: box ? zoomLayer.y + (pageImage.y + box.y * pageImage.height) * zoomLayer.scale : 0
            readonly property real edgeR: box ? edgeL + box.width * pageImage.width * zoomLayer.scale : width
            readonly property real edgeB: box ? edgeT + box.height * pageImage.height * zoomLayer.scale : height
            readonly property color shade: Qt.rgba(0, 0, 0, 0.84)
            visible: box !== null
            Rectangle { color: shades.shade; width: parent.width; height: Math.max(0, shades.edgeT) }
            Rectangle { color: shades.shade; y: shades.edgeB; width: parent.width; height: Math.max(0, parent.height - shades.edgeB) }
            Rectangle { color: shades.shade; y: shades.edgeT; height: shades.edgeB - shades.edgeT; width: Math.max(0, shades.edgeL) }
            Rectangle { color: shades.shade; x: shades.edgeR; y: shades.edgeT; height: shades.edgeB - shades.edgeT; width: Math.max(0, parent.width - shades.edgeR) }
        }
    }
    // (Only once it takes a while: most pages are there at once.)
    readonly property bool loading: page >= 0 && !ready && (pageImage.status === PanelImage.Loading || secondImage.status === PanelImage.Loading)
    property bool slow: false
    onLoadingChanged: if (!loading) slow = false
    Timer { running: leaf.loading; interval: 180; onTriggered: leaf.slow = true }
    Spinner {
        anchors.centerIn: parent
        visible: leaf.loading && leaf.slow
        color: "#7a7a80"
    }
    readonly property PanelImage failed: page < 0 ? null : pageImage.status === PanelImage.Error ? pageImage : pages.two && secondImage.status === PanelImage.Error ? secondImage : null
    Loader {
        anchors.centerIn: parent
        active: leaf.failed !== null
        sourceComponent: Column {
            spacing: 10
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: leaf.failed ? leaf.comic.pageFailure((leaf.shown[leaf.failed === pageImage ? 0 : 1] ?? 0) + 1, leaf.failed.errorString) : ""
                color: "#a0a0a8"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
            ScButton {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTranslate("ComicReader", "Retry")
                compact: true
                onClicked: {
                    const broken = [pageImage, secondImage].filter(p => p.status === PanelImage.Error)
                    for (const p of broken) p.reload()
                }
            }
        }
    }
}
