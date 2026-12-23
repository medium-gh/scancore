import QtQuick
import Scancore

// What someone wrote, as the website shows it: **bold**, ||a spoiler||
// (pressed to read it), lines after > as quotes, links and @names.
Column {
    id: said
    property string body: ""
    property var look
    // Long ones show their start.
    property int lines: 14
    property bool expanded: false
    property var open: ({})
    spacing: 6
    onBodyChanged: { expanded = false; open = ({}) }

    property var links: []
    readonly property var parts: {
        const out = [], links = []
        for (const line of String(body).split("\n")) {
            const quote = /^\s*>\s?\S/.test(line)
            const text = styled(quote ? line.replace(/^\s*>\s?/, "") : line, links)
            const last = out[out.length - 1]
            if (last && last.quote === quote) last.text += "<br>" + text
            else out.push({ quote: quote, text: text })
        }
        said.links = links
        return out
    }
    function styled(line, links) {
        const safe = (t) => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
        const link = (what, text) => { links.push(what); return "<a href=\"" + (links.length - 1) + "\">" + text + "</a>" }
        const pattern = /\*\*[^*]+\*\*|\|\|[^|]+\|\||!\[\]\((https?:\/\/[^)\s]+)\)|https?:\/\/[^\s<>"]+[^\s<>".,;:!?)]|(?:^|\s)@[A-Za-z0-9_]{2,32}/g
        let out = "", from = 0
        for (let m; (m = pattern.exec(line));) {
            out += safe(line.slice(from, m.index))
            const t = m[0]
            if (t.startsWith("**")) out += "<b>" + safe(t.slice(2, -2)) + "</b>"
            else if (t.startsWith("||")) {
                const id = links.length
                out += open[id] ? safe(t.slice(2, -2)) : ""
                const hidden = link({ spoiler: id }, "<b>" + qsTr("Spoiler") + "</b>")
                if (!open[id]) out += hidden
            } else if (t.startsWith("![")) out += link({ url: m[1] }, qsTr("Picture"))
            else if (t.startsWith("http")) out += link({ url: t }, safe(t))
            else {
                const at = t.indexOf("@")
                out += t.slice(0, at) + link({ name: t.slice(at + 1) }, "<b>" + t.slice(at) + "</b>")
            }
            from = m.index + t.length
        }
        return out + safe(line.slice(from))
    }
    function follow(id) {
        const what = links[Number(id)]
        if (!what) return
        if (what.spoiler !== undefined) open = Object.assign({}, open, { [what.spoiler]: true })
        else if (what.name) Router.openProfile(what.name)
        else App.openUrl(what.url)
    }

    Repeater {
        model: said.parts.length
        Item {
            id: part
            required property int index
            readonly property var of: said.parts[index] || ({ text: "", quote: false })
            width: said.width
            height: words.height
            Rectangle {
                visible: part.of.quote
                width: 3
                height: parent.height
                radius: 1.5
                color: said.look.line
            }
            Text {
                id: words
                x: part.of.quote ? 12 : 0
                width: parent.width - x
                text: part.of.text
                textFormat: Text.StyledText
                color: part.of.quote ? said.look.soft : said.look.post
                linkColor: said.look.ink
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                lineHeightMode: Text.FixedHeight
                lineHeight: Math.round(21 * Theme.textScale)
                wrapMode: Text.Wrap
                maximumLineCount: said.expanded ? 1000 : said.lines
                elide: Text.ElideRight
                onLinkActivated: (link) => said.follow(link)
                HoverHandler { enabled: words.hoveredLink.length > 0; cursorShape: Qt.PointingHandCursor }
            }
            TalkWord {
                visible: words.truncated && !said.expanded
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.bottomMargin: -6
                look: said.look
                ground: said.look.card
                text: qsTr("More")
                onClicked: said.expanded = true
            }
        }
    }
}
