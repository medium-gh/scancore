import QtQuick
import QtQuick.Dialogs
import Scancore

SettingsPane {
    title: qsTranslate("ShowsPage", "Shows")
    iconName: "tv"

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
            Segmented {
                options: [{ value: "#ffffff", label: qsTr("White") }, { value: "#ffe14d", label: qsTr("Yellow") }, { value: "#b8f5ff", label: qsTr("Light blue") }]
                value: App.settings.subtitleColor || "#ffffff"
                onPicked: (v) => App.setSetting("subtitleColor", v)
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
            title: qsTr("Double tap the sides to skip 10 seconds")
            Toggle { checked: App.settings.playerDoubleTapSeek !== false; onToggled: App.setSetting("playerDoubleTapSeek", checked) }
        }
        SettingRow {
            iconName: "gauge"
            title: qsTr("Hold for 2× speed")
            Toggle { checked: App.settings.playerHoldSpeed !== false; onToggled: App.setSetting("playerHoldSpeed", checked) }
        }
    }
}
