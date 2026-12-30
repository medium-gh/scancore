import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

// The account's Plus: its sync storage, the two prices (paid in the browser)
// and, once bought, the subscription. Shows nothing where the site sells no
// Plus.
Rectangle {
    id: card
    // GET /api/billing/status, and /plans (null until known; {} from a site
    // that does not say its prices).
    property var status: null
    property var plans: null
    property string plan: "year"
    property bool busy: false
    // Paying in the browser: asked about until it arrives.
    property real waitingSince: 0
    readonly property bool waiting: waitingSince > 0
    readonly property bool plus: !!status?.plus
    readonly property var sub: status?.subscription ?? null
    readonly property bool sells: !!status && !plus && !status.running && !!plans?.open
    readonly property bool sitePlans: !!status && !plus && !status.running && !!plans && plans.open === undefined
    readonly property var month: plans?.month ?? null
    readonly property var year: plans?.year ?? null
    readonly property int saved: month && year && month.currency === year.currency ? Math.floor((1 - year.amount / (month.amount * 12)) * 100) : 0

    visible: status !== null
    width: parent ? parent.width : 600
    height: visible ? body.height + 36 : 0
    radius: Math.round(18 * Theme.roundness)
    color: Theme.glass ? "transparent" : Theme.surface
    border.width: Theme.glass ? 0 : 1
    border.color: Theme.border
    GlassCard { radius: card.radius; tint: 0.5 }

    Component.onCompleted: load()
    function load() {
        Account.request("GET", "/api/billing/status").finished.connect(r => {
            card.status = r
            if (!card.waiting || !r.plus) return
            card.waitingSince = 0
            Router.toast(qsTr("Plus is on"), "success")
            Account.request("GET", "/api/auth/profile")
        })
        if (plans) return
        const prices = Account.request("GET", "/api/billing/plans")
        prices.finished.connect(r => {
            card.plans = r
            if (!r.year && r.month) card.plan = "month"
        })
        prices.failed.connect(() => card.plans = {})
    }
    Timer {
        interval: 5000
        repeat: true
        triggeredOnStart: true
        running: card.waiting && Qt.application.state === Qt.ApplicationActive
        onTriggered: if (Date.now() - card.waitingSince > 1800000) card.waitingSince = 0; else card.load()
    }

    function open(path, body, done) {
        busy = true
        const task = Account.request("POST", path, body)
        task.finished.connect(r => {
            card.busy = false
            if (!/^https:\/\//.test(String(r.url))) return
            App.openUrl(r.url)
            if (done) done()
        })
        task.failed.connect(e => { card.busy = false; Router.toast(e, "error") })
    }
    function money(price, parts) {
        const signs = { USD: "$", EUR: "€", GBP: "£", INR: "₹", JPY: "¥", KRW: "₩", AUD: "A$", CAD: "C$", BRL: "R$" }
        const digits = ["JPY", "KRW", "VND", "CLP"].includes(price.currency) ? 0 : 2
        const value = price.amount / Math.pow(10, digits) / (parts || 1)
        return (signs[price.currency] || price.currency + " ") + value.toFixed(digits).replace(/\.00$/, "")
    }
    function day(value) { return value ? Router.dayText(new Date(value), "ys") : "" }
    readonly property bool failing: ["past_due", "on_hold"].includes(sub?.status ?? "")
    readonly property string line: {
        if (!status) return ""
        if (failing) return qsTr("Payment failed")
        if (plus && !status.plusUntil) return qsTr("Included")
        if (sub?.status === "active" && !sub.cancelAtPeriodEnd) return qsTr("Renews %1").arg(day(sub.currentPeriodEnd))
        if (sub?.status === "paused") return qsTr("Paused")
        if (plus) return qsTr("Until %1").arg(day(sub?.status === "active" ? sub.currentPeriodEnd : status.plusUntil))
        return sub ? qsTr("Ended") : ""
    }

    component Perk: Row {
        property alias icon: glyph.name
        property alias text: words.text
        spacing: 10
        Icon { id: glyph; anchors.verticalCenter: parent.verticalCenter; size: 18; color: Theme.textMuted }
        Text {
            id: words
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 28
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            wrapMode: Text.Wrap
        }
    }

    // One of the two prices.
    component Price: AbstractButton {
        id: tile
        property string value
        property string name
        property string per
        property var price: null
        property int less: 0
        readonly property bool chosen: card.plan === value
        height: Math.round(84 * Theme.textScale)
        hoverEnabled: !Theme.touch
        focusPolicy: Qt.TabFocus
        checkable: false
        Accessible.role: Accessible.RadioButton
        Accessible.name: name + ", " + sum.text + " " + per
        Accessible.checked: chosen
        onClicked: card.plan = value
        scale: Motion.pulseScale(pressed, 0.98)
        Behavior on scale { NumberAnimation { duration: Motion.fast } }
        background: Rectangle {
            radius: Math.round(14 * Theme.roundness)
            color: Theme.glass ? Theme.alpha(Theme.text, tile.chosen ? 0.12 : 0.06) : tile.chosen || tile.hovered ? Theme.surface3 : Theme.surface2
            border.width: tile.chosen || tile.visualFocus ? 2 : 0
            border.color: Theme.accent
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
        contentItem: Item {
            Text {
                id: label
                x: 14
                y: 13
                text: tile.name
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
            }
            Text {
                visible: tile.less > 0
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.baseline: label.baseline
                text: "−" + tile.less + "%"
                color: Theme.success
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.Bold
            }
            Text {
                id: sum
                x: 14
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 11
                text: tile.price ? card.money(tile.price) : ""
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.text2xl
                font.weight: Font.DemiBold
            }
            Text {
                anchors.left: sum.right
                anchors.leftMargin: 6
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.baseline: sum.baseline
                text: tile.per
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
    }

    Column {
        id: body
        x: 18
        y: 18
        width: parent.width - 36
        spacing: 18

        Item {
            width: parent.width
            height: heading.implicitHeight
            Text {
                id: heading
                text: qsTr("Plus")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textXl + 2
                font.weight: Font.DemiBold
            }
            Text {
                anchors.right: parent.right
                anchors.left: heading.right
                anchors.leftMargin: 12
                anchors.baseline: heading.baseline
                horizontalAlignment: Text.AlignRight
                text: [card.plus && card.sub ? (card.sub.plan === "year" ? qsTr("Yearly") : card.sub.plan === "month" ? qsTr("Monthly") : "") : "", card.line].filter(Boolean).join(" · ")
                color: card.failing ? Theme.danger : Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                elide: Text.ElideRight
            }
        }

        Text {
            visible: card.sells || card.sitePlans
            width: parent.width
            wrapMode: Text.Wrap
            text: qsTr("Plus is an optional subscription that helps cover development and server costs.")
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            lineHeight: 1.2
        }

        Grid {
            id: perks
            visible: card.sells
            width: parent.width
            columns: width >= 560 ? 4 : 2
            rowSpacing: 12
            columnSpacing: 12
            readonly property real cell: (width - (columns - 1) * columnSpacing) / columns
            Perk { width: perks.cell; icon: "cloud"; text: card.plans?.sync?.historyBytes
                ? qsTr("Library History (%1)").arg(App.formatBytes(card.plans.sync.historyBytes))
                : qsTr("%1 of sync").arg(App.formatBytes(card.plans?.sync?.plusBytes || 104857600)) }
            Perk { width: perks.cell; icon: "user-round"; text: qsTr("Animated avatar") }
            Perk { width: perks.cell; icon: "image"; text: qsTr("Animated banner") }
            Perk { width: perks.cell; icon: "sparkles"; text: qsTr("Plus badge") }
        }

        StorageMeter { used: card.status?.sync?.usedBytes ?? 0; total: card.status?.sync?.quotaBytes ?? 1 }

        // Plus ended with more synced than is free.
        Text {
            visible: !!card.status?.sync?.trimAt
            width: parent.width
            wrapMode: Text.Wrap
            text: qsTr("The oldest device copies are removed on %1.").arg(card.day(card.status?.sync?.trimAt))
            color: Theme.danger
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }

        Row {
            id: prices
            visible: card.sells && !card.waiting
            width: parent.width
            spacing: 10
            readonly property int count: (card.year ? 1 : 0) + (card.month ? 1 : 0)
            readonly property real cell: (width - (count - 1) * spacing) / Math.max(1, count)
            Price { visible: !!card.year; width: prices.cell; value: "year"; name: qsTr("Yearly"); per: qsTr("a year"); price: card.year; less: card.saved }
            Price { visible: !!card.month; width: prices.cell; value: "month"; name: qsTr("Monthly"); per: qsTr("a month"); price: card.month }
        }

        Column {
            visible: card.sells && !card.waiting
            width: parent.width
            spacing: 10
            ScButton {
                width: parent.width
                height: 46
                variant: "primary"
                text: qsTr("Support SCANCORE")
                iconName: "external-link"
                iconAfter: true
                loading: card.busy
                enabled: !card.busy
                onClicked: card.open("/api/billing/checkout", { plan: card.plan }, () => card.waitingSince = Date.now())
            }
            // What the law wants said beside the button.
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                textFormat: Text.StyledText
                linkColor: Theme.textMuted
                text: qsTr("Renews until you cancel") + " · <a href=\"/terms\">" + qsTr("Terms") + "</a> · <a href=\"/refunds\">" + qsTr("Refunds") + "</a>"
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                onLinkActivated: (link) => App.openUrl(Account.site + link)
                HoverHandler { enabled: !Theme.touch; cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
            }
        }

        Item {
            visible: card.waiting
            width: parent.width
            height: stop.height
            Spinner { id: turning; size: 18; anchors.verticalCenter: parent.verticalCenter }
            Text {
                x: 30
                width: stop.x - x - 10
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Waiting for the payment")
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                elide: Text.ElideRight
            }
            ScButton { id: stop; anchors.right: parent.right; text: qsTr("Cancel"); variant: "ghost"; onClicked: card.waitingSince = 0 }
        }

        Flow {
            visible: children.some(c => c.visible)
            width: parent.width
            spacing: 8
            ScButton {
                visible: !!card.status?.canManage
                text: qsTr("Manage subscription")
                variant: card.failing ? "primary" : "secondary"
                loading: card.busy && !card.sells
                enabled: !card.busy
                onClicked: card.open("/api/billing/portal", {})
            }
            // A site that sells it but does not say its prices here.
            ScButton {
                visible: card.sitePlans
                text: qsTr("Support SCANCORE")
                variant: "primary"
                onClicked: App.openUrl(Account.site + "/plus")
            }
            ScButton {
                visible: (card.plus || !!card.status?.sync?.trimAt) && (card.status?.sync?.usedBytes ?? 0) > 0
                text: qsTr("Download data")
                variant: card.status?.sync?.trimAt ? "secondary" : "ghost"
                loading: saver.saving
                enabled: !saver.saving
                onClicked: saver.open()
            }
        }
    }

    SyncedDownload { id: saver }
}
