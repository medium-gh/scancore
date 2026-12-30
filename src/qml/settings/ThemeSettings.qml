import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Theme")
    iconName: "palette"

    readonly property bool custom: Theme.custom
    // Four across when there is room, otherwise two.
    readonly property int tileWidth: Theme.compact || width < 600 ? Math.floor((width - 36) / 2)
                                                                 : Math.min(150, Math.floor((width - 72) / 5))

    // Changes some of the custom theme's fields.
    function update(changes) {
        App.setSetting("customTheme", Object.assign({}, Theme.customTheme, changes))
    }

    // Starting points for the custom theme: a window colour each.
    readonly property var presets: [
        { name: qsTr("Midnight"), base: "#15171d" }, { name: qsTr("Ocean"), base: "#0e1a29" }, { name: qsTr("Forest"), base: "#12201a" },
        { name: qsTr("Plum"), base: "#1e1424" }, { name: qsTr("Ember"), base: "#22150f" }, { name: qsTr("Slate"), base: "#262a31" },
        { name: qsTr("Paper"), base: "#f3efe6" }, { name: qsTr("Mist"), base: "#e9eef4" }, { name: qsTr("Blush"), base: "#f6e9ec" }
    ]

    // A tiny window drawn in a palette's own colours.
    component ThemePreview: Item {
        property var colors: Theme.palettes.dark
        anchors.fill: parent
        Rectangle {
            anchors.fill: parent
            color: colors.bg
        }
        Rectangle {
            width: parent.width * 0.28
            height: parent.height
            color: colors.sidebar
            Column {
                x: 8
                y: 10
                spacing: 6
                Repeater {
                    model: 4
                    Rectangle { width: 22 - index * 3; height: 4; radius: 2; color: index === 0 ? colors.text : colors.textFaint }
                }
            }
        }
        Column {
            x: parent.width * 0.28 + 10
            y: 10
            spacing: 6
            Rectangle { width: 54; height: 6; radius: 3; color: colors.text }
            Row {
                spacing: 5
                Repeater {
                    model: 3
                    Rectangle {
                        width: 24
                        height: 34
                        radius: 4
                        color: colors.surface3
                        border.width: 1
                        border.color: colors.border
                    }
                }
            }
            Rectangle { width: 40; height: 4; radius: 2; color: colors.textFaint }
        }
    }

    // A labelled slider with its value.
    component Level: Row {
        id: level
        property real value
        property real from: 0
        property real to: 1
        property string suffix: "%"
        property bool percent: true
        property int decimals: 0
        signal moved(real value)
        spacing: 12
        ScSlider {
            width: Theme.compact ? pane.width - 110 : 220
            from: level.from
            to: level.to
            value: level.value
            onMoved: level.moved(value)
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: 44
            text: (level.percent ? Math.round(level.value * 100)
                : level.decimals > 0 ? Number(level.value.toFixed(level.decimals))
                : Math.round(level.value)) + level.suffix
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.features: { "tnum": 1 }
        }
    }

    SettingsGroup {
        title: qsTr("Theme")
        Flow {
            x: 12
            width: parent.width - 24
            topPadding: 12
            bottomPadding: 12
            spacing: 12
            Repeater {
                model: [{ value: "system", label: qsTr("System"), detail: qsTr("Follows your device") },
                        { value: "light", label: qsTr("Light") }, { value: "dark", label: qsTr("Dark") },
                        { value: "black", label: qsTr("Black"), detail: qsTr("For OLED screens") },
                        { value: "custom", label: qsTr("Custom"), detail: qsTr("Your colours") }]
                ChoiceTile {
                    required property var modelData
                    width: pane.tileWidth
                    label: modelData.label
                    detail: modelData.detail || ""
                    selected: App.settings.theme === modelData.value
                    onClicked: App.setSetting("theme", modelData.value)
                    ThemePreview {
                        visible: modelData.value !== "system"
                        colors: modelData.value === "custom" ? Theme.generate(Theme.customBase)
                              : Theme.palettes[modelData.value] || Theme.palettes.dark
                    }
                    // Show the background picture preview when one is set.
                    Image {
                        anchors.fill: parent
                        visible: modelData.value === "custom" && Theme.backgroundSource.length > 0 && status === Image.Ready
                        source: modelData.value === "custom" ? Theme.backgroundSource : ""
                        sourceSize.width: 300
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        opacity: 0.85
                    }
                    // System: light and dark, split down the middle.
                    Item {
                        anchors.fill: parent
                        visible: modelData.value === "system"
                        ThemePreview { colors: Theme.palettes.light }
                        Item {
                            x: parent.width / 2
                            width: parent.width / 2
                            height: parent.height
                            clip: true
                            ThemePreview {
                                anchors.fill: undefined
                                x: -parent.x
                                width: parent.parent.width
                                height: parent.height
                                colors: Theme.palettes.dark
                            }
                        }
                    }
                }
            }
        }
    }

    SettingsGroup {
        title: qsTr("Style & Material")
        SettingRow {
            iconName: "sparkles"
            title: qsTr("Visual style")
            description: qsTr("Adjust corner geometry, hairlines and card depth")
            Segmented {
                options: [{ value: "default", label: qsTr("Default") }, { value: "yugen", label: qsTr("Yugen") }, { value: "editorial", label: qsTr("Editorial") }]
                value: App.settings.visualStyle || "default"
                onPicked: (v) => App.setSetting("visualStyle", v)
            }
        }
        Flow {
            x: 16
            width: parent.width - 32
            topPadding: 4
            bottomPadding: 12
            spacing: 10
            Repeater {
                model: [
                    { value: "default", label: qsTr("Default"), r: 8, bg: Theme.surface2, border: Theme.border },
                    { value: "yugen", label: qsTr("Yugen"), r: Theme.radiusLg, bg: Theme.tonalCard, border: Theme.rimGlow },
                    { value: "editorial", label: qsTr("Editorial"), r: 2, bg: Theme.surface, border: Theme.hairline }
                ]
                AbstractButton {
                    id: stylePreview
                    required property var modelData
                    readonly property bool selected: (App.settings.visualStyle || "default") === modelData.value
                    width: Math.max(96, Math.floor((parent.width - 20) / 3))
                    height: 62
                    hoverEnabled: true
                    Accessible.name: modelData.label
                    Accessible.checkable: true
                    Accessible.checked: selected
                    onClicked: App.setSetting("visualStyle", modelData.value)
                    scale: Motion.pulseScale(pressed)
                    Behavior on scale { NumberAnimation { duration: Motion.fast } }
                    background: Rectangle {
                        radius: stylePreview.modelData.r
                        color: stylePreview.modelData.bg
                        border.width: stylePreview.selected || stylePreview.visualFocus ? 2 : 1
                        border.color: stylePreview.selected || stylePreview.visualFocus ? Theme.accent : stylePreview.modelData.border
                        Behavior on border.color { ColorAnimation { duration: Motion.fast } }
                    }
                    contentItem: Column {
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 6
                        Row {
                            spacing: 6
                            Rectangle {
                                width: 18
                                height: 18
                                radius: stylePreview.modelData.value === "editorial" ? 2 : stylePreview.modelData.value === "yugen" ? 6 : 4
                                color: Theme.accent
                                opacity: stylePreview.selected ? 1 : 0.72
                            }
                            Rectangle {
                                width: Math.max(24, stylePreview.width - 52)
                                height: 6
                                anchors.verticalCenter: parent.verticalCenter
                                radius: stylePreview.modelData.value === "editorial" ? 1 : 3
                                color: Theme.textMuted
                                opacity: 0.45
                            }
                        }
                        Text {
                            text: stylePreview.modelData.label
                            color: stylePreview.selected ? Theme.text : Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs
                            font.weight: stylePreview.selected ? Font.DemiBold : Font.Normal
                        }
                    }
                }
            }
        }
        SettingRow {
            iconName: "palette"
            title: qsTr("Material You")
            description: qsTr("Follow system highlight colour when Mono accent is selected")
            Toggle { checked: App.settings.materialYou === true; onToggled: App.setSetting("materialYou", checked) }
        }
        SettingRow {
            iconName: "zap"
            title: qsTr("Page transitions")
            description: qsTr("Choose how screens animate when navigating")
            wide: Theme.compact
            Segmented {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                fill: Theme.compact
                options: [{ value: "slide", label: qsTr("Slide") }, { value: "fade", label: qsTr("Fade") },
                          { value: "scale", label: qsTr("Scale") }, { value: "minimal", label: qsTr("Minimal") },
                          { value: "none", label: qsTr("None") }]
                value: Motion.transitionStyle
                onPicked: (v) => App.setSetting("transitionStyle", v)
            }
        }
    }

    SettingsGroup {
        visible: Theme.glass
        title: qsTr("Glass")
        SettingRow {
            iconName: "sliders-horizontal"
            title: qsTr("Blur intensity")
            wide: Theme.compact
            Flow {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                spacing: 8
                Level {
                    from: 0; to: 16; suffix: " px"; percent: false; decimals: 1
                    value: Theme.glassBlur
                    onMoved: (v) => App.setSetting("glassBlur", Math.round(v * 2) / 2)
                }
                ScButton { text: qsTr("Reset"); compact: true; variant: "ghost"; visible: Math.abs(Theme.glassBlur - 6.0) > 0.01; onClicked: App.setSetting("glassBlur", 6.0) }
            }
        }
        SettingRow {
            iconName: "palette"
            title: qsTr("Tint strength")
            wide: Theme.compact
            Flow {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                spacing: 8
                Level {
                    from: 0.10; to: 0.90
                    value: Theme.glassTint
                    onMoved: (v) => App.setSetting("glassTint", Math.round(v * 100) / 100)
                }
                ScButton { text: qsTr("Reset"); compact: true; variant: "ghost"; visible: Math.abs(Theme.glassTint - 0.38) > 0.01; onClicked: App.setSetting("glassTint", 0.38) }
            }
        }
        SettingRow {
            iconName: "sun"
            title: qsTr("Surface opacity")
            wide: Theme.compact
            Flow {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                spacing: 8
                Level {
                    from: 0.20; to: 1.0
                    value: Theme.glassOpacity
                    onMoved: (v) => App.setSetting("glassOpacity", Math.round(v * 100) / 100)
                }
                ScButton { text: qsTr("Reset"); compact: true; variant: "ghost"; visible: Math.abs(Theme.glassOpacity - 0.85) > 0.01; onClicked: App.setSetting("glassOpacity", 0.85) }
            }
        }
        SettingRow {
            iconName: "maximize"
            title: qsTr("Rim highlight")
            wide: Theme.compact
            Flow {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                spacing: 8
                Level {
                    from: 0.0; to: 1.0
                    value: Theme.glassRim
                    onMoved: (v) => App.setSetting("glassRim", Math.round(v * 100) / 100)
                }
                ScButton { text: qsTr("Reset"); compact: true; variant: "ghost"; visible: Math.abs(Theme.glassRim - 0.50) > 0.01; onClicked: App.setSetting("glassRim", 0.50) }
            }
        }
    }

    // The phones' own twenty, square as their tiles.
    SettingsGroup {
        visible: Theme.retro
        title: qsTr("Retro colours")
        Flow {
            x: 16
            width: parent.width - 32
            topPadding: 16
            bottomPadding: 14
            spacing: 8
            Repeater {
                model: Theme.retroAccentNames
                AbstractButton {
                    id: retroSwatch
                    required property string modelData
                    readonly property bool selected: App.settings.accent === modelData
                    width: 44
                    height: 44
                    Accessible.name: Router.shade(modelData)
                    hoverEnabled: true
                    ToolTip.visible: hovered && !Theme.touch
                    ToolTip.text: Router.shade(modelData)
                    onClicked: App.setSetting("accent", modelData)
                    background: Rectangle {
                        color: Theme.retroAccents[retroSwatch.modelData]
                        border.width: retroSwatch.selected ? 3 : 0
                        border.color: Theme.text
                    }
                    contentItem: Item {
                        Icon { anchors.centerIn: parent; visible: retroSwatch.selected; name: "check"; size: 18; color: "white" }
                    }
                    scale: pressed ? 0.92 : 1
                    Behavior on scale { NumberAnimation { duration: Motion.instant } }
                }
            }
            // Any colour: the wheel, square like the rest.
            AbstractButton {
                id: retroCustom
                readonly property bool selected: Theme.customAccent
                width: 44
                height: 44
                Accessible.name: qsTr("Custom colour")
                hoverEnabled: true
                ToolTip.visible: hovered && !Theme.touch
                ToolTip.text: qsTr("Custom colour")
                onClicked: retroPicker.edit(Theme.customAccent ? Theme.accent : Theme.tile)
                background: Rectangle {
                    color: Theme.customAccent ? Theme.accent : Theme.surface2
                    border.width: retroCustom.selected ? 3 : 1
                    border.color: retroCustom.selected ? Theme.text : Theme.border
                }
                contentItem: Item {
                    Image {
                        anchors.centerIn: parent
                        width: 26
                        height: 26
                        source: "image://colorwheel/" + Math.round(52 * Screen.devicePixelRatio)
                        sourceSize: Qt.size(Math.round(52 * Screen.devicePixelRatio), Math.round(52 * Screen.devicePixelRatio))
                    }
                }
                scale: pressed ? 0.92 : 1
                Behavior on scale { NumberAnimation { duration: Motion.instant } }
            }
        }
    }

    function contrastRatio(fg, bg) {
        const l1 = Theme.luminance(fg)
        const l2 = Theme.luminance(bg)
        return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05)
    }

    SettingsGroup {
        title: qsTr("Accent")
        Flow {
            x: 16
            width: parent.width - 32
            topPadding: 16
            bottomPadding: 14
            spacing: Theme.compact ? 14 : 18
            Repeater {
                model: Theme.accentNames.map(name => ({ value: name, label: Router.shade(name) }))
                    .concat([{ value: "custom", label: qsTr("Custom") }])
                AbstractButton {
                    id: swatch
                    required property var modelData
                    readonly property bool isCustom: modelData.value === "custom"
                    readonly property bool selected: (App.settings.accent || "mono") === modelData.value
                    readonly property color fill: isCustom ? Theme.hexOr(App.settings.customAccent, "#7c9cff")
                        : Theme.dark ? Theme.accents[modelData.value].dark : Theme.accents[modelData.value].light
                    width: 52
                    height: 62
                    hoverEnabled: true
                    Accessible.name: modelData.label
                    Accessible.checkable: true
                    Accessible.checked: selected
                    onClicked: {
                        if (isCustom) accentPicker.edit(fill)
                        App.setSetting("accent", modelData.value)
                    }
                    contentItem: Column {
                        spacing: 7
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 36
                            height: 36
                            radius: 18
                            color: "transparent"
                            border.width: 2
                            border.color: swatch.selected || swatch.visualFocus ? Theme.text : swatch.hovered ? Theme.borderStrong : "transparent"
                            Behavior on border.color { ColorAnimation { duration: Motion.fast } }
                            // Custom: a colour wheel around its colour.
                            Image {
                                visible: swatch.isCustom
                                anchors.centerIn: parent
                                width: 28
                                height: 28
                                source: "image://colorwheel/" + Math.round(56 * Screen.devicePixelRatio)
                                sourceSize: Qt.size(Math.round(56 * Screen.devicePixelRatio), Math.round(56 * Screen.devicePixelRatio))
                                scale: swatch.pressed ? 0.88 : swatch.hovered ? 1.08 : 1
                                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutBack } }
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: swatch.isCustom ? 16 : 28
                                height: width
                                radius: width / 2
                                color: swatch.fill
                                border.width: swatch.isCustom ? 2 : 0
                                border.color: "white"
                                scale: swatch.isCustom ? 1 : swatch.pressed ? 0.88 : swatch.hovered ? 1.08 : 1
                                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutBack } }
                                Icon {
                                    anchors.centerIn: parent
                                    visible: swatch.selected && !swatch.isCustom
                                    name: "check"
                                    size: 14
                                    color: swatch.isCustom ? "transparent"
                                         : Theme.dark ? Theme.accents[swatch.modelData.value].on.dark : Theme.accents[swatch.modelData.value].on.light
                                }
                            }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: swatch.modelData.label
                            color: swatch.selected ? Theme.text : Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs + 1
                            font.weight: swatch.selected ? Font.DemiBold : Font.Normal
                        }
                    }
                    background: null
                }
            }
        }
        Item {
            id: contrastItem
            width: parent.width
            height: contrastRow.height + 16
            readonly property real ratio: contrastRatio(Theme.accentInk, Theme.accent)
            readonly property string grade: ratio >= 7.0 ? "AAA" : ratio >= 4.5 ? "AA" : qsTr("Low")
            readonly property color badgeColor: ratio >= 4.5 ? Theme.success : Theme.warning
            Row {
                id: contrastRow
                x: 16
                y: 2
                spacing: 8
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: badgeLabel.implicitWidth + 12
                    height: Math.max(20, badgeLabel.implicitHeight + 6)
                    radius: Theme.pill(height)
                    color: Theme.alpha(contrastItem.badgeColor, 0.16)
                    border.width: 1
                    border.color: Theme.alpha(contrastItem.badgeColor, 0.35)
                    Text {
                        id: badgeLabel
                        anchors.centerIn: parent
                        text: contrastItem.grade + " · " + contrastItem.ratio.toFixed(1) + ":1"
                        color: contrastItem.badgeColor
                        font.family: Theme.fontMono
                        font.pixelSize: Math.round(10 * Theme.textScale)
                        font.weight: Font.DemiBold
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Accent text contrast")
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                }
            }
        }
        // High-contrast check: live WCAG swatch pair (body text on base & accent button).
        Item {
            width: parent.width
            height: wcagRow.height + 16
            Row {
                id: wcagRow
                x: 16
                y: 2
                width: parent.width - 32
                spacing: 10
                Repeater {
                    model: [
                        { label: qsTr("Body text"), fg: Theme.text, bg: Theme.base },
                        { label: qsTr("Accent button"), fg: Theme.accentInk, bg: Theme.accent }
                    ]
                    Rectangle {
                        id: wcagCard
                        required property var modelData
                        readonly property real ratio: pane.contrastRatio(modelData.fg, modelData.bg)
                        readonly property string grade: ratio >= 7.0 ? "AAA" : ratio >= 4.5 ? "AA" : qsTr("Low")
                        readonly property color statusColor: ratio >= 4.5 ? Theme.success : Theme.warning
                        width: Math.floor((wcagRow.width - wcagRow.spacing) / 2)
                        height: 48
                        radius: Theme.radiusMd
                        color: modelData.bg
                        border.width: 1
                        border.color: Theme.border
                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Aa"
                                color: wcagCard.modelData.fg
                                font.family: Theme.fontDisplay
                                font.pixelSize: Theme.textLg
                                font.weight: Font.Bold
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 32 - wcagPill.width - 16
                                Text {
                                    width: parent.width
                                    text: wcagCard.modelData.label
                                    color: wcagCard.modelData.fg
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textXs
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    text: wcagCard.ratio.toFixed(1) + ":1"
                                    color: Theme.alpha(wcagCard.modelData.fg, 0.78)
                                    font.family: Theme.fontMono
                                    font.pixelSize: Math.round(10 * Theme.textScale)
                                }
                            }
                            Rectangle {
                                id: wcagPill
                                anchors.verticalCenter: parent.verticalCenter
                                width: wcagGrade.implicitWidth + 10
                                height: 18
                                radius: 9
                                color: Theme.alpha(wcagCard.statusColor, 0.2)
                                border.width: 1
                                border.color: Theme.alpha(wcagCard.statusColor, 0.45)
                                Text {
                                    id: wcagGrade
                                    anchors.centerIn: parent
                                    text: wcagCard.grade
                                    color: wcagCard.statusColor
                                    font.family: Theme.fontMono
                                    font.pixelSize: Math.round(9 * Theme.textScale)
                                    font.weight: Font.Bold
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // SCANCORE's icon: on a phone's home screen, on a computer's window
    // while it is open.
    SettingsGroup {
        visible: App.appIcon.length > 0
        title: qsTr("App icon")
        Flow {
            x: 14
            width: parent.width - 28
            topPadding: 14
            bottomPadding: 14
            // As many across as fit, spread over the width.
            readonly property int across: Math.max(1, Math.min(App.appIcons.length, Math.floor((width + 6) / 70)))
            spacing: 6
            Repeater {
                model: App.appIcons
                AbstractButton {
                    id: iconTile
                    required property string modelData
                    readonly property bool selected: App.appIcon === modelData
                    readonly property string label: ({ black: qsTr("Black"), white: qsTr("White"), paper: qsTr("Paper"), red: Router.shade("red"), blue: qsTr("Blue"),
                                                       yellow: Router.shade("yellow"), dots: qsTr("Dots"), comic: qsTr("Panels") })[modelData] || modelData
                    width: Math.min(84, Math.floor((parent.width - 6 * (parent.across - 1)) / parent.across))
                    height: 88
                    hoverEnabled: true
                    Accessible.name: label
                    Accessible.checkable: true
                    Accessible.checked: selected
                    onClicked: App.appIcon = modelData
                    contentItem: Item {
                        Rectangle {
                            id: iconRing
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 64
                            height: 64
                            radius: 19
                            color: "transparent"
                            border.width: 2
                            border.color: iconTile.selected || iconTile.visualFocus ? Theme.text : iconTile.hovered ? Theme.borderStrong : "transparent"
                            Behavior on border.color { ColorAnimation { duration: Motion.fast } }
                            Cover {
                                anchors.centerIn: parent
                                width: 54
                                height: 54
                                radius: 14
                                source: "qrc:/branding/icons/" + iconTile.modelData + ".svg"
                                scale: iconTile.pressed ? 0.93 : 1
                                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                            }
                        }
                        Text {
                            anchors.top: iconRing.bottom
                            anchors.topMargin: 5
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.min(implicitWidth, iconTile.width)
                            text: iconTile.label
                            elide: Text.ElideRight
                            color: iconTile.selected ? Theme.text : Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs + 1
                            font.weight: iconTile.selected ? Font.DemiBold : Font.Normal
                        }
                    }
                    background: null
                }
            }
        }
    }

    // ------------------------------------------------------------ custom

    SettingsGroup {
        visible: pane.custom
        title: qsTr("Custom theme")
        note: "Every colour in the app is made from the window colour; its brightness decides whether the theme is light or dark."

        SettingRow {
            iconName: "palette"
            title: qsTr("Window colour")
            description: String(Theme.customBase).toUpperCase() + (Theme.dark ? qsTr(" · dark") : qsTr(" · light"))
            Row {
                spacing: 10
                AbstractButton {
                    width: 36
                    height: 36
                    hoverEnabled: true
                    onClicked: basePicker.edit(Theme.customBase)
                    background: Rectangle {
                        radius: Theme.radiusMd
                        color: Theme.customBase
                        border.width: 1
                        border.color: parent.hovered ? Theme.text : Theme.borderStrong
                    }
                }
                ScButton { text: qsTr("Change"); onClicked: basePicker.edit(Theme.customBase) }
            }
        }
        // Quick starting points.
        Flow {
            x: 16
            width: parent.width - 32
            bottomPadding: 16
            spacing: 8
            Repeater {
                model: pane.presets
                Chip {
                    required property var modelData
                    text: modelData.name
                    dot: modelData.base
                    selected: String(Theme.customBase) === modelData.base
                    onClicked: pane.update({ base: modelData.base })
                }
            }
        }
        SettingRow {
            iconName: "layers"
            title: qsTr("Panels")
            Level {
                value: Theme.panelOpacity
                from: 0.2
                onMoved: (v) => pane.update({ panelOpacity: Math.round(v * 100) / 100 })
            }
        }
        SettingRow {
            visible: !App.mobile
            iconName: "monitor"
            title: qsTr("Window transparency")
            description: Customize.translucentWindow ? qsTr("See your desktop through the window.")
                : (Number(Theme.customTheme.windowOpacity) < 1
                   ? qsTr("Takes effect when SCANCORE restarts.") : qsTr("See your desktop through the window. Takes effect after a restart."))
            Row {
                spacing: 8
                Level {
                    value: Theme.clamp(Number(Theme.customTheme.windowOpacity), 0.3, 1, 1)
                    from: 0.3
                    suffix: qsTr("% solid")
                    onMoved: (v) => pane.update({ windowOpacity: Math.round(v * 100) / 100 })
                }
                ScButton {
                    visible: Customize.canRestart && !Customize.translucentWindow && Number(Theme.customTheme.windowOpacity) < 1
                    compact: true
                    variant: "primary"
                    text: qsTr("Restart")
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: Customize.restart()
                }
            }
        }
    }

    SettingsGroup {
        visible: !Theme.eink
        title: qsTr("Background")
        note: qsTr("Up to 40 MB")

        Item {
            width: parent.width
            height: Theme.backgroundSource ? 168 : 0
            visible: Theme.backgroundSource.length > 0
            Rectangle {
                x: 16
                y: 16
                width: parent.width - 32
                height: parent.height - 16
                radius: Theme.radiusMd
                color: Theme.base
                clip: true
                Image {
                    anchors.fill: parent
                    source: Theme.backgroundSource
                    sourceSize.width: 720
                    fillMode: {
                        switch (Theme.customTheme.backgroundFit) {
                        case "contain": return Image.PreserveAspectFit
                        case "tile": return Image.Tile
                        case "stretch": return Image.Stretch
                        default: return Image.PreserveAspectCrop
                        }
                    }
                    asynchronous: true
                }
                Rectangle {
                    anchors.fill: parent
                    color: Theme.alpha(Theme.base, Theme.clamp(Number(Theme.customTheme.backgroundDim), 0, 0.95, 0.55))
                }
                Text {
                    anchors.centerIn: parent
                    text: "Aa"
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: 34
                    font.weight: Font.Bold
                }
            }
        }
        SettingRow {
            iconName: "sparkles"
            title: Theme.backgroundSource ? qsTr("Background picture") : qsTr("No background picture")
            description: Theme.backgroundSource ? (Theme.customTheme.backgroundAnimated ? qsTr("Animated") : qsTr("Picture")) : qsTr("Use a picture or GIF behind everything.")
            Row {
                spacing: 8
                ScButton { text: Theme.backgroundSource ? qsTr("Change") : qsTr("Choose…"); iconName: "folder-open"; onClicked: backgroundDialog.open() }
                ScButton {
                    visible: Theme.backgroundSource.length > 0
                    text: qsTr("Remove")
                    variant: "ghost"
                    onClicked: pane.update({ background: "", backgroundAnimated: false })
                }
            }
        }
        SettingRow {
            visible: Theme.backgroundSource.length > 0
            title: qsTr("Fit")
            Segmented {
                options: [{ value: "cover", label: qsTr("Fill") }, { value: "contain", label: qsTr("Fit") },
                          { value: "tile", label: qsTr("Tile") }, { value: "stretch", label: qsTr("Stretch") }]
                value: Theme.customTheme.backgroundFit || "cover"
                onPicked: (v) => pane.update({ backgroundFit: v })
            }
        }
        SettingRow {
            visible: Theme.backgroundSource.length > 0
            title: qsTr("Dim")
            Level {
                value: Theme.clamp(Number(Theme.customTheme.backgroundDim), 0, 0.95, 0.55)
                to: 0.95
                onMoved: (v) => pane.update({ backgroundDim: Math.round(v * 100) / 100 })
            }
        }
        SettingRow {
            visible: Theme.backgroundSource.length > 0
            title: qsTr("Blur")
            Level {
                value: Theme.clamp(Number(Theme.customTheme.backgroundBlur), 0, 1, 0)
                onMoved: (v) => pane.update({ backgroundBlur: Math.round(v * 100) / 100 })
            }
        }
        SettingRow {
            visible: !pane.custom && Theme.backgroundSource.length > 0
            title: qsTr("Card opacity")
            description: qsTr("Lower values show more of the background picture.")
            Level {
                value: Theme.clamp(Number(Theme.customTheme.panelOpacity), 0.2, 1, 0.85)
                from: 0.2
                to: 1
                onMoved: (v) => pane.update({ panelOpacity: Math.round(v * 100) / 100 })
            }
        }
    }

    // Themes people shared in the SCANCORE repository.
    property var galleryTask: null
    Component.onCompleted: galleryTask = Customize.gallery()
    SettingsGroup {
        title: qsTr("Gallery")
        note: "Picking one makes it your custom theme; change it as you like afterwards. Share yours by adding its .sct file to "
            + qsTr("the themes folder of the SCANCORE repository.")
        Flow {
            x: 12
            width: parent.width - 24
            topPadding: 12
            bottomPadding: 12
            spacing: 12
            Repeater {
                model: pane.galleryTask && pane.galleryTask.ok ? pane.galleryTask.result : []
                ChoiceTile {
                    id: galleryTile
                    required property var modelData
                    property var installTask: null
                    width: pane.tileWidth
                    label: modelData.name
                    detail: installTask && installTask.loading ? qsTr("Downloading…") : modelData.author ? qsTr("by ") + modelData.author : ""
                    selected: pane.custom && Theme.customTheme.name === modelData.name
                    onClicked: {
                        if (installTask && installTask.loading) return
                        installTask = Customize.installTheme(modelData.file)
                        installTask.finished.connect((theme) => Router.applyTheme(theme))
                        installTask.failed.connect((error) => Router.toast(error, "error"))
                    }
                    ToolTip.visible: hovered && modelData.description.length > 0
                    ToolTip.text: modelData.description
                    ToolTip.delay: 600
                    ThemePreview { colors: Theme.generate(Qt.color(galleryTile.modelData.window)) }
                    Image {
                        anchors.fill: parent
                        visible: status === Image.Ready
                        source: galleryTile.modelData.preview || ""
                        sourceSize.width: 300
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                    // The accent, as a dot in the corner.
                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 8
                        width: 14
                        height: 14
                        radius: 7
                        color: Qt.color(galleryTile.modelData.accent)
                        border.width: 2
                        border.color: Qt.rgba(0, 0, 0, 0.35)
                    }
                }
            }
        }
        Text {
            visible: !!pane.galleryTask && (pane.galleryTask.loading || !pane.galleryTask.ok)
            x: 16
            topPadding: 14
            bottomPadding: 14
            width: parent.width - 32
            wrapMode: Text.Wrap
            text: pane.galleryTask && pane.galleryTask.loading ? qsTr("Loading the gallery…") : pane.galleryTask ? pane.galleryTask.error : ""
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }
    }

    ThemePresetsPanel {}

    SettingsGroup {
        title: qsTr("Share")
        SettingRow {
            visible: pane.custom
            iconName: "type"
            title: qsTr("Name")
            ScTextField {
                width: Theme.compact ? pane.width - 70 : 220
                height: 36
                text: Theme.customTheme.name || ""
                placeholderText: qsTr("My theme")
                placeholderTextColor: Theme.textFaint
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                leftPadding: 12
                selectByMouse: true
                maximumLength: 80
                background: Rectangle {
                    radius: Theme.radiusMd
                    color: Theme.surface2
                    border.width: 1
                    border.color: parent.activeFocus ? Theme.accent : Theme.border
                }
                onEditingFinished: if (text !== (Theme.customTheme.name || "")) pane.update({ name: text })
            }
        }
        SettingRow {
            iconName: "shield-check"
            title: qsTr("Theme file")
            Row {
                spacing: 8
                ScButton {
                    text: qsTr("Export…")
                    iconName: "download"
                    onClicked: exportDialog.open()
                }
                ScButton { text: qsTr("Import…"); variant: "ghost"; onClicked: importDialog.open() }
            }
        }
    }

    // ------------------------------------------------------------ dialogs

    ColorPicker {
        id: basePicker
        title: qsTr("Window colour")
        onChanged: (c) => pane.update({ base: String(c).slice(0, 7) })
    }
    ColorPicker {
        id: retroPicker
        title: qsTr("Tile colour")
        swatches: Theme.retroAccentNames.slice(0, 14).map(n => String(Theme.retroAccents[n]))
        onChanged: (c) => {
            App.setSetting("customAccent", String(c).slice(0, 7))
            App.setSetting("accent", "custom")
        }
    }
    ColorPicker {
        id: accentPicker
        title: qsTr("Accent colour")
        swatches: ["#f2f2f3", "#7c9cff", "#818cf8", "#a78bfa", "#c084fc", "#f472b6", "#fb7185", "#f87171",
                   "#fb923c", "#fbbf24", "#a3e635", "#34d399", "#2dd4bf", "#38bdf8"]
        onChanged: (c) => {
            App.setSetting("customAccent", String(c).slice(0, 7))
            App.setSetting("accent", "custom")
        }
    }

    FileDialog {
        id: backgroundDialog
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Pictures and GIFs (*.png *.jpg *.jpeg *.gif *.webp)"), qsTr("All files (*)")]
        onAccepted: {
            const result = Customize.useBackground(selectedFile)
            if (!result.ok) {
                Router.toast(result.error, "error")
                return
            }
            const changes = { background: result.url, backgroundAnimated: result.animated }
            // A first picture starts dimmed enough to read text over.
            if (Theme.customTheme.backgroundDim === undefined) changes.backgroundDim = 0.55
            pane.update(changes)
        }
    }
    FileDialog {
        id: exportDialog
        fileMode: FileDialog.SaveFile
        defaultSuffix: "sct"
        nameFilters: [qsTr("SCANCORE theme (*.sct)")]
        selectedFile: ((Theme.customTheme.name || "").replace(/[^\w\- ]+/g, "").trim().replace(/\s+/g, "-").toLowerCase() || "scancore-theme") + ".sct"
        onAccepted: {
            const theme = Object.assign({}, pane.custom ? Theme.customTheme : {},
                                        { accent: Theme.customAccent ? String(Theme.accent).slice(0, 7) : "", look: Router.currentLook() })
            pane.watch(Customize.exportTheme(theme, selectedFile), (name) => qsTr("Saved ") + name)
        }
    }
    FileDialog {
        id: importDialog
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("SCANCORE theme (*.sct)"), qsTr("All files (*)")]
        onAccepted: pane.watch(Customize.importTheme(selectedFile), (theme) => { Router.applyTheme(theme); return "" })
    }

    // Held here so the garbage collector does not cancel it.
    property var task: null
    property var describe: null
    function watch(t, f) {
        describe = f
        task = t
    }
    Connections {
        target: pane.task
        function onFinished(result) {
            const message = pane.describe ? pane.describe(result) : ""
            if (message) Router.toast(message, "success")
        }
        function onFailed(error) { Router.toast(error, "error") }
    }
}
