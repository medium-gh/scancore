import QtQuick
import Scancore

// One add-on on the Add-ons page: its picture and name, what it offers, how
// it has done lately or why it cannot be used, and a test. Opened: which of
// its catalogues are used, its own set-up page, its address, and removing it.
Rectangle {
    id: card
    // As Comics.addons has it, and its source's health (or none yet).
    property var addon: ({})
    property var health: null
    property var tester: null
    property bool open: false
    // Its place among the others, and how many there are.
    property int place: 0
    property int among: 1
    // Why it could not be asked just now.
    property string trouble: ""
    signal toggled()
    signal changed()
    signal removed()
    signal moved(int by)

    readonly property bool testing: !!tester && tester.testing === addon.source
    readonly property string outcome: tester ? tester.describe(addon.source) : ""
    readonly property string facts: [addon.streams && qsTr("Streams"), addon.subtitles && qsTranslate("WatchPage", "Subtitles"),
        addon.catalogues && addon.catalogues.length > 0 && (addon.catalogues.length === 1 ? qsTr("1 catalogue") : qsTr("%1 catalogues").arg(addon.catalogues.length))]
        .filter(Boolean).join(" · ")
    // What is wrong with it, if anything: { words, tint }.
    readonly property var problem: !addon.known ? (trouble ? { words: trouble, tint: Theme.danger } : null)
        : addon.needsSetup ? { words: qsTr("Has to be set up first"), tint: Theme.warning }
        : addon.peerToPeer ? { words: qsTr("Its streams are peer-to-peer, which SCANCORE does not play"), tint: addon.usable ? Theme.warning : Theme.danger }
        : !addon.usable ? { words: qsTr("Nothing in it that SCANCORE can use"), tint: Theme.danger }
        : trouble ? { words: trouble, tint: Theme.danger }
        : !testing && outcome && tester.results[addon.source] && !tester.results[addon.source].ok ? { words: outcome, tint: Theme.danger }
        : !outcome && health && health.state === "failing" ? { words: Router.testStep(health.step) + ": " + health.error, tint: Theme.danger } : null
    property int most: 6

    width: parent ? parent.width : 600
    height: column.height
    radius: Math.round(18 * Theme.roundness)
    color: Theme.glass ? "transparent" : Theme.surface
    border.width: Theme.glass ? 0 : 1
    border.color: Theme.border
    clip: true
    Behavior on height { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
    GlassCard { radius: parent.radius; tint: 0.5 }

    Column {
        id: column
        width: parent.width

        Item {
            id: head
            width: parent.width
            height: Math.max(logo.height, words.height) + 28
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: card.addon.name || ""
            Accessible.description: [card.facts, card.problem ? card.problem.words : ""].filter(Boolean).join(". ")
            Accessible.onPressAction: card.toggled()
            Keys.onReturnPressed: card.toggled()
            Keys.onSpacePressed: card.toggled()
            Rectangle {
                anchors.fill: parent
                anchors.margins: 4
                radius: Theme.radiusMd
                color: Theme.alpha(Theme.text, press.containsMouse || head.activeFocus ? 0.04 : 0)
            }
            MouseArea {
                id: press
                anchors.fill: parent
                hoverEnabled: !App.mobile
                cursorShape: Qt.PointingHandCursor
                onClicked: card.toggled()
            }
            Rectangle {
                id: logo
                x: 16
                y: 14
                width: 46
                height: 46
                radius: Math.round(12 * Theme.roundness)
                color: Theme.surface2
                Icon { anchors.centerIn: parent; name: "puzzle"; size: 22; color: Theme.textMuted; visible: picture.status !== Image.Ready }
                Image {
                    id: picture
                    anchors.fill: parent
                    anchors.margins: 5
                    source: card.addon.logo ? App.image(card.addon.logo) : ""
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                    sourceSize: Qt.size(96, 96)
                }
            }
            Column {
                id: words
                x: logo.x + logo.width + 14
                anchors.verticalCenter: parent.verticalCenter
                width: tools.x - x - 12
                spacing: 3
                Text {
                    width: parent.width
                    text: card.addon.name || card.addon.host || ""
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    visible: text.length > 0
                    text: card.facts
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    visible: text.length > 0
                    text: card.testing ? card.outcome : card.problem ? card.problem.words : card.outcome || (card.health ? Router.workedText(card.health) : "")
                    color: !card.testing && card.problem ? card.problem.tint : Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
            }
            Row {
                id: tools
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                HealthBars {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!card.health && !Theme.compact
                    recent: card.health ? card.health.recent : []
                }
                Item {
                    visible: card.addon.usable === true
                    width: 40
                    height: 40
                    Spinner { anchors.centerIn: parent; visible: card.testing }
                    IconButton {
                        anchors.centerIn: parent
                        visible: !card.testing
                        iconName: "gauge"
                        tip: qsTranslate("ExtensionsDiagnostics", "Test")
                        onClicked: card.tester.start([card.addon.source])
                    }
                }
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron-down"
                    size: 18
                    color: Theme.textFaint
                    rotation: card.open ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                }
            }
        }

        Loader {
            width: parent.width
            active: card.open
            visible: active
            sourceComponent: Column {
                width: parent ? parent.width : 0
                Text {
                    x: 16
                    width: parent.width - 32
                    visible: text.length > 0
                    bottomPadding: 14
                    text: [card.addon.about, card.addon.version ? qsTr("Version %1").arg(card.addon.version) : ""].filter(Boolean).join("\n")
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    lineHeight: 1.3
                    wrapMode: Text.Wrap
                }
                // (So that the first row has its line, too.)
                Item { width: 1; height: 1 }
                Repeater {
                    model: Math.min((card.addon.catalogues || []).length, card.most)
                    SettingRow {
                        id: row
                        required property int index
                        readonly property var catalogue: card.addon.catalogues[index] || ({ name: "", type: "" })
                        iconName: catalogue.searches ? "search" : "layout-grid"
                        title: catalogue.name
                        description: ({ movie: qsTranslate("ShowsPage", "Movies"), series: qsTranslate("ShowsPage", "Shows"), anime: qsTranslate("ShowsPage", "Anime") })[catalogue.type] || catalogue.type
                        Toggle {
                            checked: row.catalogue.on === true
                            onToggled: { Comics.setAddonCatalogue(card.addon.id, row.catalogue.key, checked); card.changed() }
                        }
                    }
                }
                SettingRow {
                    visible: (card.addon.catalogues || []).length > card.most
                    title: qsTranslate("SourceHealth", "Show all %1").arg((card.addon.catalogues || []).length)
                    clickable: true
                    onClicked: card.most = card.addon.catalogues.length
                }
                SettingRow {
                    visible: card.among > 1
                    iconName: "arrow-up-down"
                    title: qsTr("Order")
                    Row {
                        spacing: 4
                        IconButton { iconName: "arrow-up"; tip: qsTr("Move up"); enabled: card.place > 0; onClicked: card.moved(-1) }
                        IconButton { iconName: "arrow-down"; tip: qsTr("Move down"); enabled: card.place < card.among - 1; onClicked: card.moved(1) }
                    }
                }
                SettingRow {
                    visible: card.addon.hooks === true
                    iconName: "history"
                    title: qsTr("Tell this add-on what you watch and save")
                    Toggle {
                        checked: card.addon.events === true
                        onToggled: { Comics.setServerEvents(card.addon.id, checked); card.changed() }
                    }
                }
                SettingRow {
                    visible: card.addon.configurable === true
                    iconName: "sliders-horizontal"
                    title: qsTr("Set it up on its own page")
                    description: qsTr("Then paste the address it gives you here.")
                    clickable: true
                    external: true
                    onClicked: App.openUrl(card.addon.setup)
                }
                SettingRow {
                    iconName: "link"
                    title: qsTr("Address")
                    wide: true
                    Row {
                        spacing: 8
                        InlineField {
                            id: address
                            width: Math.min(420, card.width - 66 - save.width - 8)
                            text: card.addon.address || ""
                            inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                            onAccepted: save.clicked()
                        }
                        ScButton {
                            id: save
                            text: qsTr("Save")
                            enabled: address.text.trim().length > 0 && address.text.trim() !== card.addon.address
                            onClicked: {
                                if (!enabled) return
                                Comics.saveServer({ id: card.addon.id, kind: "addon", label: card.addon.name, url: address.text })
                                card.changed()
                            }
                        }
                    }
                }
                SettingRow {
                    iconName: "trash"
                    iconTint: Theme.danger
                    title: qsTr("Remove")
                    danger: true
                    clickable: true
                    onClicked: card.removed()
                }
            }
        }
    }
}
