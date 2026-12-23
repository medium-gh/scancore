import QtQuick
import Scancore

// What else a page offers, from its … button: a sheet with a row for each
// on a phone, a menu by the button elsewhere. items as ActionMenu's.
Item {
    id: more
    property string heading: ""
    readonly property alias menu: menu
    width: 0
    height: 0
    function openAt(anchor, items) {
        const list = items.filter(i => i && i.visible !== false)
        if (!Theme.compact) {
            // Under the button, or over it where there is no room under it.
            const at = anchor.mapToItem(null, 0, 0).y, tall = 12 + list.length * (Theme.touch ? 46 : 40), under = at + anchor.height + 6
            const over = under + tall + 8 > anchor.Window.height && at - tall - 14 > 0
            return menu.openAt(anchor, 0, over ? -tall - 6 : anchor.height + 6, list.map(i => Object.assign({}, i, { run: () => i.run(anchor) })))
        }
        const panel = sheet.get()
        panel.items = list
        panel.anchorItem = anchor
        panel.open()
    }
    ActionMenu { id: menu }
    LazyPanel {
        id: sheet
        SheetDialog {
            id: panel
            property var items: []
            property Item anchorItem: null
            heading: more.heading
            Column {
                width: parent.width
                Repeater {
                    model: panel.items
                    SheetRow {
                        required property var modelData
                        iconName: modelData.icon || ""
                        text: modelData.text
                        value: modelData.value || ""
                        danger: modelData.danger === true
                        enabled: modelData.enabled !== false
                        onClicked: {
                            panel.close()
                            modelData.run(panel.anchorItem)
                        }
                    }
                }
            }
        }
    }
}
