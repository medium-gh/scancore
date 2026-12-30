import QtQuick
import QtQuick.Dialogs
import Scancore

SettingsPane {
    id: animePane
    title: qsTranslate("ShowsPage", "Shows")
    iconName: "tv"

    readonly property int seekStep: {
        const n = Number(App.settings.playerSeekStep)
        return [5, 10, 15, 30].indexOf(n) >= 0 ? n : 10
    }
    readonly property real holdRate: {
        const n = Number(App.settings.playerHoldRate)
        return [1.5, 2, 2.5, 3].indexOf(n) >= 0 ? n : 2
    }
    readonly property var playerQuickPresets: [
        { label: qsTr("Anime Classic"), prefs: { playerSkin: "classic", playerFit: "fit", subtitleScale: 1, subtitleBox: false, autoSkip: false, autoSkipEndings: false } },
        { label: qsTr("Cinema Modern"), prefs: { playerSkin: "modern", playerFit: "crop", subtitleScale: 1.25, subtitleBox: true, autoSkip: true, autoSkipEndings: false } },
        { label: qsTr("Minimal Subs"), prefs: { playerSkin: "minimal", playerFit: "fit", subtitleScale: 0.8, subtitleBox: false, autoSkip: true, autoSkipEndings: true } }
    ]
    function applyPlayerPrefs(prefs) {
        if (!prefs) return
        for (const k in prefs) App.setSetting(k, prefs[k])
    }
    function matchesPlayerPrefs(prefs) {
        if (!prefs) return false
        for (const k in prefs) {
            if (App.settings[k] !== prefs[k]) return false
        }
        return true
    }

    SettingsGroup {
        title: qsTr("Show covers")
        SettingRow {
            title: qsTr("Show watch status")
            Toggle { checked: App.settings.animeCardStatus !== false; onToggled: App.setSetting("animeCardStatus", checked) }
        }
    }

    FileDialog {
        id: shaderPicker
        fileMode: FileDialog.OpenFiles
        nameFilters: VideoPrefs.shaderFiles
        onAccepted: VideoPrefs.shadeWith(selectedFiles)
    }
    FileDialog {
        id: playerPicker
        title: qsTr("Choose a video player")
        nameFilters: [qsTr("Windows applications (*.exe)")]
        onAccepted: App.setSetting("externalPlayerExe", App.localPath(selectedFile))
    }
    SettingsGroup {
        visible: App.platform === "windows"
        title: qsTr("External video player")
        SettingRow {
            title: qsTr("Open in another app")
            description: App.settings.externalPlayerExe || qsTr("Windows default for MP4 videos")
            Row {
                spacing: 6
                ScButton { text: qsTr("Choose player"); onClicked: playerPicker.open() }
                ScButton {
                    visible: !!App.settings.externalPlayerExe
                    text: qsTr("Use default")
                    onClicked: App.setSetting("externalPlayerExe", "")
                }
            }
        }
        SettingRow {
            visible: !!App.settings.externalPlayerExe
            title: qsTr("Launch arguments")
            InlineField {
                width: 190
                text: App.settings.externalPlayerArgs || ""
                onEditingFinished: App.setSetting("externalPlayerArgs", text)
            }
        }
    }

    SettingsGroup {
        title: qsTranslate("InterfaceSettings", "Navigation")
        SettingRow {
            iconName: "tv"
            title: qsTranslate("ShowsPage", "Video section")
            Segmented {
                options: [{ value: "anime", label: qsTr("Anime catalogue") }, { value: "shows", label: qsTr("All shows") }]
                value: App.settings.videoSection === "shows" ? "shows" : "anime"
                onPicked: (v) => App.setSetting("videoSection", v)
            }
        }
    }

    SettingsGroup {
        title: qsTr("Player")
        SettingRow {
            iconName: "sparkles"
            title: qsTr("Quick presets")
            wide: true
            Flow {
                width: parent.width
                spacing: 8
                Repeater {
                    model: animePane.playerQuickPresets
                    ScButton {
                        required property var modelData
                        compact: true
                        variant: animePane.matchesPlayerPrefs(modelData.prefs) ? "primary" : "ghost"
                        text: modelData.label
                        onClicked: animePane.applyPlayerPrefs(modelData.prefs)
                    }
                }
            }
        }
        SettingRow {
            visible: Anime.nativePlayerAvailable
            iconName: "rotate-ccw"
            title: qsTr("Seek step")
            description: qsTr("Skip buttons, keyboard arrows, and double-tap seek")
            Segmented {
                options: [{ value: 5, label: "5 s" }, { value: 10, label: "10 s" }, { value: 15, label: "15 s" }, { value: 30, label: "30 s" }]
                value: animePane.seekStep
                onPicked: (v) => App.setSetting("playerSeekStep", v)
            }
        }
        SettingRow {
            iconName: "skip-forward"
            title: qsTr("Play the next episode automatically")
            Toggle { checked: App.settings.autoNext !== false; onToggled: App.setSetting("autoNext", checked) }
        }
        SettingRow {
            iconName: "clock"
            title: qsTr("Countdown before the next episode")
            enabled: App.settings.autoNext !== false
            opacity: enabled ? 1 : 0.45
            Segmented {
                options: [{ value: 3, label: "3 s" }, { value: 8, label: "8 s" }, { value: 15, label: "15 s" }]
                value: Number(App.settings.nextCountdown) || 8
                onPicked: (v) => App.setSetting("nextCountdown", v)
            }
        }
        SettingRow {
            iconName: "rotate-ccw"
            title: qsTr("Skip intros and recaps automatically")
            Toggle { checked: App.settings.autoSkip === true; onToggled: App.setSetting("autoSkip", checked) }
        }
        SettingRow {
            iconName: "skip-forward"
            title: qsTr("Skip endings automatically")
            Toggle { checked: App.settings.autoSkipEndings === true; onToggled: App.setSetting("autoSkipEndings", checked) }
        }
        SettingRow {
            iconName: "funnel"
            title: qsTr("Skip filler episodes automatically")
            Toggle { checked: App.settings.skipFiller === true; onToggled: App.setSetting("skipFiller", checked) }
        }
        SettingRow {
            iconName: "star"
            title: qsTr("Ask for a score at the end")
            Toggle { checked: App.settings.playerAskScore !== false; onToggled: App.setSetting("playerAskScore", checked) }
        }
        SettingRow {
            visible: Anime.nativePlayerAvailable
            iconName: "palette"
            title: qsTr("Player skin")
            description: qsTr("Controls chrome and seekbar appearance")
            Segmented {
                options: [{ value: "classic", label: qsTr("Classic") },
                          { value: "modern", label: qsTr("Modern") },
                          { value: "minimal", label: qsTr("Minimal") }]
                value: PlayerLook.skin
                onPicked: (v) => App.setSetting("playerSkin", v)
            }
        }
        Item {
            visible: Anime.nativePlayerAvailable
            width: parent.width
            height: skinPreviewBar.height + 16
            Rectangle {
                id: skinPreviewBar
                x: 16
                y: 4
                width: parent.width - 32
                height: 54
                radius: PlayerLook.skin === "minimal" ? 2 : Theme.radiusMd
                color: "#111114"
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.08)
                clip: true

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 6
                    radius: PlayerLook.skin === "modern" ? Theme.radiusSm : PlayerLook.skin === "minimal" ? 0 : 6
                    color: PlayerLook.chromeBg
                    border.width: PlayerLook.skin === "classic" ? 0 : 1
                    border.color: PlayerLook.chromeBorder
                    Behavior on color { ColorAnimation { duration: Motion.reduced ? 0 : Motion.normal } }
                    Behavior on border.color { ColorAnimation { duration: Motion.reduced ? 0 : Motion.normal } }
                    Behavior on radius { NumberAnimation { duration: Motion.reduced ? 0 : Motion.normal } }

                    Item {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        height: Math.max(PlayerLook.handleSize, PlayerLook.seekHeight)

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: PlayerLook.seekHeight
                            radius: PlayerLook.seekRadius
                            color: Qt.rgba(1, 1, 1, 0.22)
                            Behavior on height { NumberAnimation { duration: Motion.reduced ? 0 : Motion.normal } }
                            Behavior on radius { NumberAnimation { duration: Motion.reduced ? 0 : Motion.normal } }

                            Rectangle {
                                width: Math.round(parent.width * 0.42)
                                height: parent.height
                                radius: parent.radius
                                color: PlayerLook.accent
                            }
                        }

                        Rectangle {
                            x: Math.round((parent.width - width) * 0.42)
                            anchors.verticalCenter: parent.verticalCenter
                            width: PlayerLook.handleSize
                            height: PlayerLook.handleSize
                            radius: PlayerLook.skin === "minimal" ? 2 : width / 2
                            color: PlayerLook.accent
                            border.width: PlayerLook.skin === "modern" ? 2 : 0
                            border.color: "#111114"
                            Behavior on width { NumberAnimation { duration: Motion.reduced ? 0 : Motion.normal } }
                            Behavior on height { NumberAnimation { duration: Motion.reduced ? 0 : Motion.normal } }
                            Behavior on radius { NumberAnimation { duration: Motion.reduced ? 0 : Motion.normal } }
                        }
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 2
                        text: PlayerLook.skin === "modern" ? qsTr("Modern") : PlayerLook.skin === "minimal" ? qsTr("Minimal") : qsTr("Classic")
                        color: Qt.rgba(1, 1, 1, 0.55)
                        font.family: Theme.fontSans
                        font.pixelSize: Math.round(10 * Theme.textScale)
                        font.weight: Font.Medium
                    }
                }
            }
        }
        SettingRow {
            visible: Anime.nativePlayerAvailable
            iconName: "sliders-horizontal"
            title: qsTranslate("PlayerButtonsSheet", "Player buttons")
            clickable: true
            onClicked: playerButtons.open()
        }
    }
    PlayerButtonsSheet { id: playerButtons }

    // Anime opened from AniList or MyAnimeList: where they play.
    readonly property string trackerPlayer: App.settings.animeTrackerPlayer === "ask" ? "ask" : "extensions"
    readonly property var matchSources: Array.from(App.settings.animeMatchSources || [])
    readonly property var animeExtensions: { App.dependOn(Extensions.revision); return Anime.sources().filter(s => s.enabled).map(s => ({ key: s.key, label: s.label, language: s.language })) }
    SettingsGroup {
        title: qsTr("Anime from AniList and MyAnimeList")
        SettingRow {
            iconName: "server"
            title: qsTr("Play from")
            description: trackerPlayer === "extensions" ? qsTr("Your extensions, or you choose")
                : qsTr("Asks the first time each show plays.")
            Segmented {
                options: [{ value: "extensions", label: qsTr("Extensions") }, { value: "ask", label: qsTr("Ask") }]
                value: trackerPlayer
                onPicked: (v) => App.setSetting("animeTrackerPlayer", v)
            }
        }
        SettingRow {
            visible: animeExtensions.length > 1
            iconName: "puzzle"
            title: qsTr("Extensions to look in")
            description: matchSources.length === 0 ? qsTr("All of them") : qsTr("%1 chosen").arg(matchSources.length)
        }
        Item {
            visible: animeExtensions.length > 1
            width: parent.width
            height: visible ? 48 : 0
            SourceChips {
                y: 4
                sources: animeExtensions
                ticked: matchSources
                allLabel: qsTr("All extensions")
                showLanguage: true
                inset: 16
                onPicked: (key) => App.setSetting("animeMatchSources", key === "all" ? []
                    : matchSources.indexOf(key) >= 0 ? matchSources.filter(k => k !== key) : matchSources.concat([key]))
            }
        }
    }

    SettingsGroup {
        title: qsTr("Shows from extensions")
        SettingRow {
            iconName: "type"
            title: qsTr("Episode names and pictures")
            Segmented {
                options: [{ value: "anilist", label: "AniList" }, { value: "source", label: qsTr("The extension") }]
                value: App.settings.sourceEpisodeNames === "source" ? "source" : "anilist"
                onPicked: (v) => App.setSetting("sourceEpisodeNames", v)
            }
        }
    }

    SettingsGroup {
        title: qsTr("Quality and audio")
        SettingRow {
            iconName: "settings"
            title: qsTr("Preferred quality")
            Select {
                model: VideoPrefs.heights
                value: Number(App.settings.animeQuality) || 0
                onPicked: (v) => App.setSetting("animeQuality", v)
            }
        }
        SettingRow {
            visible: App.mobile
            iconName: "signal"
            title: qsTr("Quality on mobile data")
            Select {
                model: VideoPrefs.mobileHeights
                value: VideoPrefs.mobileHeight
                onPicked: (v) => App.setSetting("mobileQuality", v)
            }
        }
        SettingRow {
            iconName: "gauge"
            title: qsTr("Lower quality when it stalls")
            Toggle { checked: App.settings.playerAdapt !== false; onToggled: App.setSetting("playerAdapt", checked) }
        }
        SettingRow {
            iconName: "languages"
            title: qsTr("Preferred audio")
            Select {
                model: VideoPrefs.languages
                value: App.settings.animeAudio || ""
                onPicked: (v) => App.setSetting("animeAudio", v)
            }
        }
        SettingRow {
            iconName: "star"
            title: qsTr("Prefer")
            InlineField {
                width: Theme.compact ? 160 : 220
                placeholderText: qsTr("hevc, web-dl")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                text: App.settings.streamPrefer || ""
                onEditingFinished: App.setSetting("streamPrefer", text.trim())
            }
        }
        SettingRow {
            iconName: "eye-off"
            title: qsTr("Avoid")
            InlineField {
                width: Theme.compact ? 160 : 220
                placeholderText: qsTr("cam, hdcam")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                text: App.settings.streamAvoid || ""
                onEditingFinished: App.setSetting("streamAvoid", text.trim())
            }
        }
        SettingRow {
            iconName: "clock"
            title: qsTr("Wait for more servers")
            Segmented {
                options: [{ value: 2, label: "2 s" }, { value: 4, label: "4 s" }, { value: 10, label: "10 s" }, { value: 30, label: "30 s" }]
                value: VideoPrefs.waitSeconds
                onPicked: (v) => App.setSetting("streamWait", v)
            }
        }
        SettingRow {
            iconName: "hand"
            title: qsTr("Pick a server myself")
            Toggle { checked: VideoPrefs.pickMyself; onToggled: App.setSetting("streamPickMyself", checked) }
        }
        SettingRow {
            visible: Anime.nativePlayerAvailable
            iconName: "volume-2"
            title: qsTr("Volume boost")
            Segmented {
                options: VideoPrefs.boosts
                value: VideoPrefs.boost
                onPicked: (v) => App.setSetting("playerBoost", v)
            }
        }
    }

    // SCANCORE's own player (anime from extensions); web players draw their own.
    SettingsGroup {
        visible: Anime.nativePlayerAvailable
        title: qsTr("Subtitles")
        Item {
            width: parent.width
            height: subPreviewFrame.height + 24
            Rectangle {
                id: subPreviewFrame
                x: 12
                y: 12
                width: parent.width - 24
                height: Math.max(88, Math.min(136, Math.round((parent.width - 24) * 0.24)))
                radius: Theme.radiusMd
                clip: true
                border.width: 1
                border.color: Theme.border
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "#1d2230" }
                    GradientStop { position: 0.65; color: "#11141c" }
                    GradientStop { position: 1.0; color: "#090a0e" }
                }
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 12
                    width: Math.min(parent.width - 24, subPreviewText.implicitWidth + (App.settings.subtitleBox === true ? 20 : 8))
                    height: subPreviewText.implicitHeight + (App.settings.subtitleBox === true ? 10 : 4)
                    radius: 4
                    color: App.settings.subtitleBox === true ? Qt.rgba(0, 0, 0, 0.72) : "transparent"
                    Text {
                        id: subPreviewText
                        anchors.centerIn: parent
                        width: Math.min(implicitWidth, subPreviewFrame.width - 40)
                        text: qsTr("The train leaves at dawn — don’t be late.")
                        color: App.settings.subtitleColor || "#ffffff"
                        font.family: Theme.fontSans
                        font.pixelSize: Math.round(16 * (Number(App.settings.subtitleScale) || 1))
                        font.weight: Font.Medium
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        style: App.settings.subtitleBox === true ? Text.Normal : Text.Outline
                        styleColor: Qt.rgba(0, 0, 0, Math.min(0.95, 0.45 + (function(v) {
                            if (v === undefined || v === null || v === "") return 3
                            const n = Number(v)
                            return isFinite(n) ? Math.max(0, n) : 3
                        })(App.settings.subtitleOutline) * 0.1))
                    }
                }
            }
        }
        SettingRow {
            iconName: "zoom-in"
            title: qsTr("Size")
            Segmented {
                options: [{ value: 0.8, label: qsTr("Small") }, { value: 1, label: qsTr("Normal") }, { value: 1.25, label: qsTr("Large") }, { value: 1.5, label: qsTr("Huge") }]
                value: Number(App.settings.subtitleScale) || 1
                onPicked: (v) => App.setSetting("subtitleScale", v)
            }
        }
        SettingRow {
            iconName: "palette"
            title: qsTr("Colour")
            wide: Theme.compact
            Flow {
                width: Math.min(subColorSeg.implicitWidth + 8 + customSubColorBtn.implicitWidth, Math.max(0, parent.controlLimit))
                spacing: 8
                Segmented {
                    id: subColorSeg
                    options: [{ value: "#ffffff", label: qsTr("White") }, { value: "#ffe14d", label: qsTr("Yellow") }, { value: "#b8f5ff", label: qsTr("Light blue") }]
                    value: App.settings.subtitleColor || "#ffffff"
                    onPicked: (v) => App.setSetting("subtitleColor", v)
                }
                ScButton {
                    id: customSubColorBtn
                    compact: true
                    variant: ["#ffffff", "#ffe14d", "#b8f5ff"].indexOf(String(App.settings.subtitleColor || "#ffffff").toLowerCase()) < 0 ? "primary" : "ghost"
                    text: qsTr("Custom")
                    Accessible.name: qsTr("Custom subtitle colour")
                    onClicked: subColorPicker.edit(App.settings.subtitleColor || "#ffffff")
                }
            }
        }
        SettingRow {
            iconName: "type"
            title: qsTr("Outline")
            enabled: App.settings.subtitleBox !== true
            opacity: enabled ? 1 : 0.45
            Segmented {
                options: [{ value: 1.5, label: qsTr("Thin") }, { value: 3, label: qsTr("Normal") }, { value: 5, label: qsTr("Thick") }]
                value: Number(App.settings.subtitleOutline)
                onPicked: (v) => App.setSetting("subtitleOutline", v)
            }
        }
        SettingRow {
            iconName: "square"
            title: qsTr("Dark box behind the lines")
            Toggle { checked: App.settings.subtitleBox === true; onToggled: App.setSetting("subtitleBox", checked) }
        }
        SettingRow {
            iconName: "languages"
            title: qsTr("Translate subtitles")
            Toggle { visible: Translator.textReady; checked: App.settings.subtitleTranslate === true; onToggled: App.setSetting("subtitleTranslate", checked) }
            // (A key, or a language to download.)
            ScButton { visible: !Translator.textReady; text: qsTr("Set up"); onClicked: Router.openSettings("reading") }
        }
        SettingRow {
            iconName: "lock"
            title: qsTr("OpenSubtitles key")
            description: qsTr("For Find subtitles")
            InlineField {
                width: Theme.compact ? 160 : 220
                echoMode: TextInput.PasswordEchoOnEdit
                text: App.settings.openSubtitlesKey || ""
                placeholderText: qsTr("Not set")
                onEditingFinished: {
                    const key = text.trim()
                    if (key === (App.settings.openSubtitlesKey || "")) return
                    App.setSetting("openSubtitlesKey", key)
                    if (!key) return
                    const task = Anime.checkSubtitleKey(key)
                    task.finished.connect(() => Router.toast(qsTr("The key works"), "success"))
                    task.failed.connect((error) => Router.toast(error, "error"))
                }
            }
        }
    }

    SettingsGroup {
        visible: Anime.nativePlayerAvailable
        title: qsTr("Picture")
        SettingRow {
            iconName: "sparkles"
            title: qsTr("Sharpen (Anime4K)")
            description: App.mobile ? qsTr("Sharper low-resolution video.")
                : qsTr("Sharper low-resolution video. Best needs a strong GPU.")
            Segmented {
                // Phones draw with OpenGL ES, where Best's networks garble.
                options: [{ value: "off", label: qsTr("Off") }, { value: "fast", label: qsTr("Fast") }]
                    .concat(App.mobile ? [] : [{ value: "hq", label: qsTr("Best") }])
                    .concat(VideoPrefs.shaders.length ? [{ value: "own", label: qsTr("Yours") }] : [])
                value: VideoPrefs.sharpen
                onPicked: (v) => App.setSetting("animeSharpen", v)
            }
        }
        SettingRow {
            visible: VideoPrefs.canShade
            iconName: "layers"
            title: qsTr("Your own shaders")
            description: VideoPrefs.shaders.map(f => f.split(/[\\/]/).pop()).join(", ")
            Row {
                spacing: 6
                ScButton { text: qsTr("Choose files"); onClicked: shaderPicker.open() }
                ScButton { visible: VideoPrefs.shaders.length > 0; text: qsTr("Remove"); onClicked: VideoPrefs.shadeWith([]) }
            }
        }
        SettingRow {
            visible: !App.tv
            iconName: "moon"
            title: qsTr("Smoother dark scenes")
            Toggle { checked: App.settings.playerSmooth === true; onToggled: App.setSetting("playerSmooth", checked) }
        }
        SettingRow {
            iconName: "crop"
            title: qsTr("Fit")
            Select {
                model: [{ value: "fit", label: qsTr("Fit") }, { value: "crop", label: qsTr("Crop to fill") },
                        { value: "stretch", label: qsTr("Stretch") }, { value: "original", label: qsTr("Original size") }]
                value: App.settings.playerFit || "fit"
                onPicked: (v) => App.setSetting("playerFit", v)
            }
        }
        // Android: how MediaCodec's frames reach the picture (#30).
        SettingRow {
            visible: App.platform === "android"
            iconName: "gauge"
            title: qsTr("Video decoding")
            description: qsTr("From the next video")
            Select {
                model: [{ value: "auto", label: qsTr("Automatic") }, { value: "copy", label: qsTr("Hardware (steady)") }, { value: "direct", label: qsTr("Hardware, direct") },
                        { value: "off", label: qsTr("Software") }]
                value: App.settings.playerHwdec || "auto"
                onPicked: (v) => App.setSetting("playerHwdec", v)
            }
        }
    }

    // Touch gestures on the picture (SCANCORE's player on phones).
    SettingsGroup {
        visible: Anime.nativePlayerAvailable && App.mobile && !App.tv
        title: qsTr("Gestures")
        SettingRow {
            visible: App.platform === "android"
            iconName: "minimize"
            title: qsTr("Picture in picture when you leave")
            Toggle { checked: App.settings.playerPip !== false; onToggled: App.setSetting("playerPip", checked) }
        }
        SettingRow {
            iconName: "move-vertical"
            title: qsTr("Swipe for brightness, volume and seeking")
            Toggle { checked: App.settings.playerSwipes !== false; onToggled: App.setSetting("playerSwipes", checked) }
        }
        SettingRow {
            visible: App.settings.playerSwipes !== false
            iconName: "arrow-right-left"
            title: qsTr("Hold before seeking")
            Toggle { checked: App.settings.playerHoldSeek === true; onToggled: App.setSetting("playerHoldSeek", checked) }
        }
        SettingRow {
            visible: App.settings.playerSwipes !== false
            iconName: "sun"
            title: qsTr("Volume and brightness at the side in portrait")
            Toggle { checked: App.settings.playerSideLevels === true; onToggled: App.setSetting("playerSideLevels", checked) }
        }
        SettingRow {
            iconName: "rotate-ccw"
            title: qsTr("Double tap the sides to skip %1 seconds").arg(animePane.seekStep)
            Toggle { checked: App.settings.playerDoubleTapSeek !== false; onToggled: App.setSetting("playerDoubleTapSeek", checked) }
        }
        SettingRow {
            iconName: "gauge"
            title: qsTr("Hold for %1× speed").arg(animePane.holdRate)
            Toggle { checked: App.settings.playerHoldSpeed !== false; onToggled: App.setSetting("playerHoldSpeed", checked) }
        }
        SettingRow {
            visible: App.settings.playerHoldSpeed !== false
            iconName: "skip-forward"
            title: qsTr("Hold-to-speed rate")
            Segmented {
                options: [{ value: 1.5, label: "1.5×" }, { value: 2, label: "2×" }, { value: 2.5, label: "2.5×" }, { value: 3, label: "3×" }]
                value: animePane.holdRate
                onPicked: (v) => App.setSetting("playerHoldRate", v)
            }
        }
    }
    ColorPicker {
        id: subColorPicker
        title: qsTr("Subtitle colour")
        swatches: ["#ffffff", "#ffe14d", "#b8f5ff", "#a7f3d0", "#fecdd3", "#fde68a", "#e9d5ff", "#d4d4d8"]
        onChanged: (c) => App.setSetting("subtitleColor", String(c).slice(0, 7))
    }
}
