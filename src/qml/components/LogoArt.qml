import QtQuick
import Scancore

// A title's logo (Shows.logo) drawn `across` wide, its empty edges left
// out. Every one asks for the same size, so a logo shown in several places
// is read and kept once.
Image {
    property var found: ({})
    property real across: 0
    readonly property real by: found.across ? across / found.across : 0
    x: -(found.left || 0) * by
    y: -(found.top || 0) * by
    width: (found.width || 0) * by
    height: (found.height || 0) * by
    source: found.url ? App.image(found.url) : ""
    sourceSize.width: Router.logos ? Router.logos.pixels : 640
    asynchronous: true
    smooth: true
    mipmap: true
}
