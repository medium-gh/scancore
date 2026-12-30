# Core: networking, HTML, storage and every source adapter. Kept free of QML
# so tests link it directly.
add_subdirectory(third_party)
add_library(scancore_core STATIC
    core/Cookies.cpp
    core/Database.cpp
    core/Profiles.cpp
    core/Rescue.cpp
    core/Html.cpp
    core/Migration.cpp
    core/DiscordActivity.cpp
    core/Http.cpp
    core/ImageCache.cpp
    core/Parallel.cpp
    core/QuietSites.cpp
    core/Text.cpp
    core/SubtitleSync.cpp
    core/LiveLines.cpp
    core/SubtitleConvert.cpp core/SubtitleConvert.h
    core/OldText.cpp core/OldText.h
    core/ChapterMerge.cpp core/ChapterMerge.h
    core/WatchOrder.cpp core/WatchOrder.h
    core/NovelUpdates.cpp core/NovelUpdates.h
    core/Epub.cpp
    core/Aes.cpp
    core/Ed25519.cpp
    core/DeviceKey.cpp
    core/AtvRemote.cpp core/AtvRemote.h
    core/translation/Layout.cpp
    core/translation/Languages.cpp
    core/translation/Cloud.cpp
    core/translation/Onnx.cpp
    core/translation/LocalMt.cpp
    core/StreamRelay.cpp
    core/Swarm.cpp
    core/VideoSave.cpp
    core/UpdateRules.cpp
    core/ThemeLook.cpp
    core/Backups.cpp
    core/SyncExport.cpp
    extensions/AnimeSource.cpp
    extensions/Apk.cpp
    extensions/AppleHost.cpp
    extensions/ExtensionSource.cpp
    extensions/Health.cpp
    extensions/Host.cpp
    extensions/Index.cpp
    extensions/LineHost.cpp
    extensions/Manager.cpp
    extensions/Package.cpp
    extensions/ProcessHost.cpp
    extensions/Runtime.cpp
    mana/Cipher.cpp
    mana/ManaHost.cpp
    mana/Script.cpp
    plugins/Engine.h
    plugins/PluginSource.cpp
    plugins/Reach.cpp
    plugins/Runtime.cpp
    sources/Manifest.cpp
    sources/SourceTest.cpp
    sources/anime/EpisodeFacts.cpp
    sources/anime/Kitsu.cpp
    sources/anime/Playback.cpp
    sources/anime/OnlineSubtitles.cpp
    sources/anime/Registry.cpp
    sources/catalogue/Catalogue.cpp
    sources/catalogue/Tmdb.cpp
    sources/comics/ComicSource.cpp
    sources/comics/Registry.cpp
    sources/local/AudioTags.cpp
    sources/local/BookFiles.cpp
    sources/local/Ebooks.cpp
    sources/local/Archives.cpp
    sources/local/ZipParts.cpp
    sources/local/Local.cpp
    sources/local/ComicExport.cpp
    sources/local/LocalComics.cpp
    sources/local/LocalNovels.cpp
    sources/local/LocalVideos.cpp
    sources/local/Moved.cpp
    sources/local/MihonLayout.cpp
    sources/servers/Servers.cpp
    sources/servers/Opds.cpp
    sources/servers/Jellyfin.cpp
    sources/addons/Addon.cpp
    sources/addons/Debrid.cpp
    sources/novels/Registry.cpp
    sources/novels/TextBlocks.cpp
)
if(ANDROID)
    target_sources(scancore_core PRIVATE extensions/JniHost.cpp)
endif()
target_include_directories(scancore_core PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
# ONNX Runtime's C API, for the optional on-device translation pack.
target_include_directories(scancore_core SYSTEM PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/third_party/onnxruntime)
# LNReader plugins and Mana sources: SCANCORE's shims, and the bundled
# libraries when present.
set(SCANCORE_PLUGIN_FILES ${PROJECT_SOURCE_DIR}/resources/plugins/prelude.js ${PROJECT_SOURCE_DIR}/resources/plugins/runtime.js
    ${PROJECT_SOURCE_DIR}/resources/plugins/mana-http.js ${PROJECT_SOURCE_DIR}/resources/plugins/mana.js)
if(EXISTS ${PROJECT_SOURCE_DIR}/resources/plugins/vendor.js)
    list(APPEND SCANCORE_PLUGIN_FILES ${PROJECT_SOURCE_DIR}/resources/plugins/vendor.js)
endif()
qt_add_resources(scancore_core plugin_runtime
    PREFIX /
    BASE ${PROJECT_SOURCE_DIR}/resources
    FILES ${SCANCORE_PLUGIN_FILES} ${PROJECT_SOURCE_DIR}/resources/languages.json)
# Manifest entries can ask for a minimum app version.
target_compile_definitions(scancore_core PRIVATE SCANCORE_VERSION="${SCANCORE_VERSION_FULL}")
# What a ZIP file holds is unpacked up to a limit (Local.cpp): with the zlib
# inside Qt, or the system's where Qt uses that one.
find_package(Qt6 QUIET OPTIONAL_COMPONENTS ZlibPrivate)
if(ANDROID)
    target_link_libraries(scancore_core PRIVATE z)
    target_compile_definitions(scancore_core PRIVATE SCANCORE_ZLIB)
elseif(TARGET Qt6::ZlibPrivate)
    target_link_libraries(scancore_core PRIVATE Qt6::ZlibPrivate)
    target_compile_definitions(scancore_core PRIVATE SCANCORE_ZLIB SCANCORE_ZLIB_QT)
else()
    find_package(ZLIB QUIET)
    if(ZLIB_FOUND)
        target_link_libraries(scancore_core PRIVATE ZLIB::ZLIB)
        target_compile_definitions(scancore_core PRIVATE SCANCORE_ZLIB)
    endif()
endif()
target_link_libraries(scancore_core
    PUBLIC Qt6::Core Qt6::Network Qt6::Sql Qt6::Concurrent Qt6::Qml
    # QZipReader, for CBZ and EPUB files.
    PRIVATE scancore_lexbor scancore_archive scancore_quickjs Qt6::CorePrivate)
# This device's own key (core/DeviceKey.cpp).
if(WIN32)
    target_link_libraries(scancore_core PRIVATE bcrypt)
elseif(APPLE)
    target_link_libraries(scancore_core PRIVATE "-framework Security" "-framework CoreFoundation")
endif()

set(SCANCORE_PLATFORM_SOURCES)
if(WIN32)
    list(APPEND SCANCORE_PLATFORM_SOURCES ${PROJECT_SOURCE_DIR}/packaging/windows/scancore.rc)
elseif(IOS)
    # The home screen icons, drawn from the logo by tools/ios/icons.sh (the
    # release workflow runs it); a build without them has a blank icon.
    file(GLOB SCANCORE_IOS_ICONS ${PROJECT_SOURCE_DIR}/build/ios-icons/AppIcon*.png)
    if(SCANCORE_IOS_ICONS)
        set_source_files_properties(${SCANCORE_IOS_ICONS} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
        list(APPEND SCANCORE_PLATFORM_SOURCES ${SCANCORE_IOS_ICONS})
    else()
        message(WARNING "No iOS icons in build/ios-icons (run tools/ios/icons.sh); the app will have a blank icon")
    endif()
elseif(APPLE)
    set(SCANCORE_ICNS ${PROJECT_SOURCE_DIR}/packaging/macos/scancore.icns)
    set_source_files_properties(${SCANCORE_ICNS} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
    list(APPEND SCANCORE_PLATFORM_SOURCES ${SCANCORE_ICNS})
endif()

qt_add_executable(scancore WIN32 MACOSX_BUNDLE main.cpp ${SCANCORE_PLATFORM_SOURCES})
set_target_properties(scancore PROPERTIES
    OUTPUT_NAME scancore
    RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin
    MACOSX_BUNDLE_GUI_IDENTIFIER com.mediumdev.scancore
    MACOSX_BUNDLE_BUNDLE_NAME SCANCORE
    MACOSX_BUNDLE_BUNDLE_VERSION ${PROJECT_VERSION}
    MACOSX_BUNDLE_SHORT_VERSION_STRING ${PROJECT_VERSION}
    MACOSX_BUNDLE_ICON_FILE scancore.icns
    MACOSX_BUNDLE_INFO_PLIST ${PROJECT_SOURCE_DIR}/packaging/macos/Info.plist.in)
if(IOS)
    set_target_properties(scancore PROPERTIES
        MACOSX_BUNDLE_ICON_FILE ""
        MACOSX_BUNDLE_INFO_PLIST ${PROJECT_SOURCE_DIR}/packaging/ios/Info.plist.in
        # A dark screen while the app starts, as its own first frame is.
        QT_IOS_LAUNCH_SCREEN ${PROJECT_SOURCE_DIR}/packaging/ios/LaunchScreen.storyboard
        XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER com.mediumdev.scancore
        # The icons stay the PNGs they are: Xcode would fold @2x and @3x
        # into one TIFF (a Mac habit), which iOS does not take as an icon.
        XCODE_ATTRIBUTE_COMBINE_HIDPI_IMAGES NO
        # iPhone and iPad.
        XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2")
endif()
# Public HTTPS address only. OAuth secrets belong on the relay.
if(SCANCORE_SOUNDCLOUD_ORIGIN)
    if(NOT SCANCORE_SOUNDCLOUD_ORIGIN MATCHES "^https://[A-Za-z0-9.-]+(:[0-9]+)?$")
        message(FATAL_ERROR "SCANCORE_SOUNDCLOUD_ORIGIN must be an HTTPS origin without a path")
    endif()
    set_property(SOURCE app/Music.cpp APPEND PROPERTY COMPILE_DEFINITIONS
        SCANCORE_SOUNDCLOUD_ORIGIN="${SCANCORE_SOUNDCLOUD_ORIGIN}")
endif()
target_compile_definitions(scancore PRIVATE SCANCORE_VERSION="${SCANCORE_VERSION_FULL}"
    SCANCORE_DISCORD_APP_ID="${SCANCORE_DISCORD_APP_ID}"
    SCANCORE_ANILIST_CLIENT_ID="${SCANCORE_ANILIST_CLIENT_ID}"
    SCANCORE_MAL_CLIENT_ID="${SCANCORE_MAL_CLIENT_ID}"
    SCANCORE_COMICK_CLIENT_ID="${SCANCORE_COMICK_CLIENT_ID}"
    SCANCORE_SHIKIMORI_CLIENT_ID="${SCANCORE_SHIKIMORI_CLIENT_ID}"
    SCANCORE_SHIKIMORI_CLIENT_SECRET="${SCANCORE_SHIKIMORI_CLIENT_SECRET}"
    SCANCORE_SIMKL_CLIENT_ID="${SCANCORE_SIMKL_CLIENT_ID}"
    SCANCORE_MANGABAKA_CLIENT_ID="${SCANCORE_MANGABAKA_CLIENT_ID}"
    SCANCORE_LASTFM_KEY="${SCANCORE_LASTFM_KEY}"
    SCANCORE_LASTFM_SECRET="${SCANCORE_LASTFM_SECRET}"
    SCANCORE_TMDB_API_KEY="${SCANCORE_TMDB_API_KEY}")
file(GLOB_RECURSE SCANCORE_QML RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} CONFIGURE_DEPENDS qml/*.qml)
if(ANDROID OR IOS)
    list(REMOVE_ITEM SCANCORE_QML qml/components/WebPlayer.qml qml/components/WebCheckView.qml qml/components/YtmSignInEngine.qml)
endif()
if(IOS)
    # Qt there is static: every import a QML file names is linked in, and
    # there is no Qt WebEngine to link.
    list(REMOVE_ITEM SCANCORE_QML qml/components/SignInWebView.qml)
endif()
if(NOT SCANCORE_WITH_SYSTEM_WEBVIEW)
    list(REMOVE_ITEM SCANCORE_QML qml/components/WebPlayerSystem.qml qml/components/BookWebView.qml)
endif()
# The system's browser engine in place of Qt WebEngine (Windows, macOS).
if(SCANCORE_WITH_NATIVE_BROWSER)
    list(REMOVE_ITEM SCANCORE_QML qml/components/WebPlayer.qml qml/components/WebCheckView.qml qml/components/SignInWebView.qml qml/components/YtmSignInEngine.qml)
    set(SCANCORE_NATIVE_BROWSER_SOURCES app/NativeBrowser.cpp app/NativeBrowser.h)
else()
    list(REMOVE_ITEM SCANCORE_QML qml/components/NativeWebView.qml qml/components/YtmSignInNative.qml)
    set(SCANCORE_NATIVE_BROWSER_SOURCES)
endif()
set_source_files_properties(qml/theme/Theme.qml qml/theme/Motion.qml qml/glass/GlassScene.qml qml/retro/Retro.qml qml/Router.qml qml/ReadingTools.qml qml/Keymap.qml qml/PageLayout.qml qml/VideoPrefs.qml qml/Seasons.qml qml/PlayerLook.qml qml/Keyboard.qml qml/PlayerPage.qml qml/MusicQueue.qml qml/Social.qml qml/tv/Tv.qml
    PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
# Qt 6.12.1 qmlcachegen AOT compiler crashes (SIGSEGV) in
# QQmlJSLookupSignaturesRecorder::cantDesync on ThemePresetsPanel.qml
# (CI run 52449429826). Keep cachegen enabled for all other QML files.
set_source_files_properties(qml/settings/ThemePresetsPanel.qml
    PROPERTIES QT_QML_SKIP_CACHEGEN TRUE)

# Android qmlcachegen also crashes on this page on both ABIs (run 52746439036).
if(ANDROID AND Qt6_VERSION VERSION_EQUAL "6.12.1")
    set_source_files_properties(qml/pages/ExtensionsDiagnostics.qml PROPERTIES QT_QML_SKIP_CACHEGEN TRUE)
endif()

if(NOT SCANCORE_QML_CACHE)
    set(SCANCORE_QML_FLAGS NO_CACHEGEN)
endif()
qt_add_qml_module(scancore
    ${SCANCORE_QML_FLAGS}
    URI Scancore
    VERSION 1.0
    RESOURCE_PREFIX /qt/qml
    QML_FILES ${SCANCORE_QML}
    SOURCES
        app/Account.cpp app/Account.h
        app/Activity.cpp app/Activity.h
        app/Anime.cpp app/Anime.h
        app/App.cpp app/App.h
        app/Comics.cpp app/Comics.h
        app/Customize.cpp app/Customize.h
        app/Profiles.cpp app/Profiles.h
        app/Downloads.cpp app/Downloads.h app/ComicReindex.cpp
        app/Extensions.cpp app/Extensions.h
        app/Images.cpp app/Images.h
        app/PageFilter.cpp app/PageFilter.h
        app/Importer.cpp app/Importer.h
        app/SingleInstance.cpp app/SingleInstance.h
        app/Announcements.cpp app/Announcements.h
        app/SiteNotifications.cpp app/SiteNotifications.h
        app/Notifications.cpp app/Notifications.h
        app/DesktopNotices.cpp app/DesktopNotices.h
        app/Music.cpp app/Music.h
        app/YtMusic.cpp app/YtMusic.h
        app/YtmSignIn.cpp app/YtmSignIn.h
        app/Playlists.cpp app/Playlists.h
        app/KeptSongs.cpp app/KeptSongs.h
        app/Lyrics.cpp app/Lyrics.h
        app/Listens.cpp app/Listens.h
        app/Scrobbler.cpp app/Scrobbler.h
        app/Shows.cpp app/Shows.h
        app/AudioPlayer.cpp app/AudioPlayer.h app/Refusals.h
        app/Platform.cpp app/Platform.h
        app/KeepAwake.cpp app/KeepAwake.h
        app/PageBuilder.cpp app/PageBuilder.h
        app/Touch.cpp app/Touch.h
        app/BubbleShape.cpp app/BubbleShape.h
        app/TouchArea.h
        app/Profiler.cpp app/Profiler.h
        app/Speech.cpp app/Speech.h
        app/ReadAloud.cpp app/ReadAloud.h
        app/SleepTimer.cpp app/SleepTimer.h
        app/Audiobooks.cpp app/Audiobooks.h
        app/MediaControls.cpp app/MediaControls.h
        app/HomeWidget.cpp app/HomeWidget.h
        app/Translator.cpp app/Translator.h
        app/Bubbles.cpp app/Bubbles.h
        app/ExtensionRows.cpp app/ExtensionRows.h
        app/Trackers.cpp app/Trackers.h app/MoreTrackers.cpp app/TrackerCommon.h app/TrackerRules.h
        app/Story.cpp app/Story.h app/Upkeep.cpp app/Upkeep.h app/OwnVideos.cpp app/OwnVideos.h
        app/Sync.cpp app/Sync.h
        app/LibraryUndo.cpp app/Library.cpp app/Library.h
        app/Live.cpp app/Live.h app/EventStream.h
        app/Party.cpp app/Party.h
        app/Cast.cpp app/Cast.h
        app/TvRemote.cpp app/TvRemote.h
        app/CastRoku.cpp app/CastRoku.h
        app/CrashLog.cpp app/CrashLog.h
        app/CastProxy.cpp app/CastProxy.h app/CastSound.h
        app/SoundFocus.cpp app/SoundFocus.h
        app/Lock.cpp app/Lock.h
        app/MpvPlayer.cpp app/MpvPlayer.h
        app/Piper.cpp app/Piper.h
        app/LocalOcr.cpp app/LocalOcr.h
        app/LocalUpscale.cpp app/LocalUpscale.h
        app/OnDevice.cpp app/OnDevice.h
        app/Archive.cpp app/Archive.h
        app/Novels.cpp app/Novels.h
        app/Presence.cpp app/Presence.h
        app/StartProgram.h
        app/Updater.cpp app/Updater.h
        app/WebBridge.cpp app/WebBridge.h
        ${SCANCORE_NATIVE_BROWSER_SOURCES}
        core/Task.cpp core/Task.h
        # Their texts are translated too: the translation tool only looks into listed files.
        app/LibraryUpload.h app/SourceFeed.h core/Parallel.h
)

# The interface in other languages. `cmake --build <dir> --target
# update_translations` refreshes the .ts files from the code.
if(TARGET Qt6::lupdate)
    qt_add_translations(scancore
        TS_FILES
            ${PROJECT_SOURCE_DIR}/i18n/scancore_es.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_fr.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_id.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_pt_BR.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_ko.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_ja.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_zh_CN.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_zh_TW.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_pt_PT.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_de.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_it.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_ru.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_tr.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_vi.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_pl.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_th.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_fil.ts
            ${PROJECT_SOURCE_DIR}/i18n/scancore_hi.ts
        RESOURCE_PREFIX /i18n
        LUPDATE_OPTIONS -no-obsolete -locations none)
else()
    message(STATUS "Qt Linguist tools not found; building without translations")
endif()

file(GLOB SCANCORE_ICONS RELATIVE ${PROJECT_SOURCE_DIR} CONFIGURE_DEPENDS
    ${PROJECT_SOURCE_DIR}/resources/icons/*.svg
    # The app's own icons to choose from (tools/icons/app-icons.mjs).
    ${PROJECT_SOURCE_DIR}/resources/branding/icons/*.svg)
qt_add_resources(scancore assets
    PREFIX /
    BASE ${PROJECT_SOURCE_DIR}/resources
    FILES
        ${PROJECT_SOURCE_DIR}/resources/fonts/DMSans.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/DMSans-Italic.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/SpaceGrotesk-Regular.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/SpaceGrotesk-SemiBold.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/SpaceGrotesk-Bold.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/Literata.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/Literata-Italic.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/Selawik.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/Selawik-Light.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/Selawik-Semilight.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/Selawik-Semibold.ttf
        ${PROJECT_SOURCE_DIR}/resources/fonts/Selawik-Bold.ttf
        ${PROJECT_SOURCE_DIR}/resources/branding/scancore.svg
        ${PROJECT_SOURCE_DIR}/resources/branding/google.svg
        ${PROJECT_SOURCE_DIR}/resources/branding/shadow.png
        ${PROJECT_SOURCE_DIR}/resources/branding/music-covers.jpg
        ${PROJECT_SOURCE_DIR}/resources/shaders/cover.frag.qsb
        ${PROJECT_SOURCE_DIR}/resources/shaders/ring.frag.qsb
        ${PROJECT_SOURCE_DIR}/resources/shaders/sweep.frag.qsb
        ${PROJECT_SOURCE_DIR}/resources/shaders/title.frag.qsb
        ${PROJECT_SOURCE_DIR}/resources/shaders/panel.vert.qsb
        ${PROJECT_SOURCE_DIR}/resources/shaders/panel.frag.qsb
        ${PROJECT_SOURCE_DIR}/resources/shaders/glass.frag.qsb
        ${PROJECT_SOURCE_DIR}/resources/shaders/ink.frag.qsb
        ${PROJECT_SOURCE_DIR}/resources/shaders/lift.frag.qsb
        ${PROJECT_SOURCE_DIR}/resources/shaders/frame.frag.qsb)
foreach(icon ${SCANCORE_ICONS})
    list(APPEND SCANCORE_ICON_PATHS ${PROJECT_SOURCE_DIR}/${icon})
endforeach()
qt_add_resources(scancore icons
    PREFIX /
    BASE ${PROJECT_SOURCE_DIR}/resources
    FILES ${SCANCORE_ICON_PATHS})
# Anime4K's shaders for the player (Settings → Anime → Sharpen).
file(GLOB SCANCORE_SHADERS CONFIGURE_DEPENDS ${PROJECT_SOURCE_DIR}/resources/shaders/anime4k/*.glsl)
qt_add_resources(scancore anime4k
    PREFIX /
    BASE ${PROJECT_SOURCE_DIR}/resources
    FILES ${SCANCORE_SHADERS})
# Licences shown in Settings → About, and the video player libraries' own
# notices when the libmpv build carries them (tools/libmpv/build.sh).
file(GLOB SCANCORE_LICENCES CONFIGURE_DEPENDS ${PROJECT_SOURCE_DIR}/resources/licenses/*)
qt_add_resources(scancore licences
    PREFIX /
    BASE ${PROJECT_SOURCE_DIR}/resources
    FILES ${SCANCORE_LICENCES})
if(SCANCORE_WITH_MPV AND MPV_DIR AND EXISTS ${MPV_DIR}/licenses)
    file(GLOB_RECURSE SCANCORE_MPV_LICENCES ${MPV_DIR}/licenses/*)
    qt_add_resources(scancore mpv_licences
        PREFIX /licenses/mpv
        BASE ${MPV_DIR}/licenses
        FILES ${SCANCORE_MPV_LICENCES})
endif()
qt_add_resources(scancore manifest
    PREFIX /
    BASE ${PROJECT_SOURCE_DIR}
    FILES ${PROJECT_SOURCE_DIR}/sources/manifest.json)

target_include_directories(scancore PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/app ${CMAKE_CURRENT_SOURCE_DIR}/core)

target_link_libraries(scancore PRIVATE
    scancore_core Qt6::Gui Qt6::OpenGL Qt6::Quick Qt6::QuickControls2 Qt6::Svg Qt6::CorePrivate Qt6::QmlPrivate)
if(TARGET Qt6::QuickPrivate)
    target_link_libraries(scancore PRIVATE Qt6::GuiPrivate Qt6::QuickPrivate)
    target_compile_definitions(scancore PRIVATE SCANCORE_QUICK_PRIVATE)
endif()
if(ANDROID)
    # Qt's network stack on Android needs OpenSSL shipped inside the APK.
    include(FetchContent)
    FetchContent_Declare(android_openssl
        GIT_REPOSITORY https://github.com/KDAB/android_openssl.git
        GIT_TAG b71f1470962019bd89534a2919f5925f93bc5779)
    FetchContent_MakeAvailable(android_openssl)
    include(${android_openssl_SOURCE_DIR}/android_openssl.cmake)
    add_android_openssl_libraries(scancore)
    set_target_properties(scancore PROPERTIES
        QT_ANDROID_PACKAGE_SOURCE_DIR ${PROJECT_SOURCE_DIR}/packaging/android
        QT_ANDROID_VERSION_NAME ${SCANCORE_VERSION_FULL}
        QT_ANDROID_VERSION_CODE ${SCANCORE_ANDROID_VERSION_CODE}
        QT_ANDROID_MIN_SDK_VERSION 28
        QT_ANDROID_TARGET_SDK_VERSION 36
        # The extension host's OkHttp needs 37. Named here because Qt
        # otherwise picks the longest platform name (android-36-ext19).
        QT_ANDROID_COMPILE_SDK_VERSION 37)
    # Its tables of addresses packed (Android 9 on): a smaller library, and
    # less of it written to as it loads.
    target_link_options(scancore PRIVATE "-Wl,--pack-dyn-relocs=android+relr,--use-android-relr-tags")
elseif(NOT IOS)
    target_link_libraries(scancore PRIVATE Qt6::Widgets)
endif()
# Android: zlib (the NDK's) unpacks ONNX Runtime out of its package
# (app/Archive.cpp, for app/OnDevice.cpp).
if(ANDROID)
    target_link_libraries(scancore PRIVATE z)
endif()
# What plays, on the system's own now playing (app/MediaControls.cpp):
# Windows' media controls and macOS' Now Playing, an iPhone's lock screen;
# Linux has MPRIS (D-Bus, below) and Android its media session.
if(WIN32)
    target_sources(scancore PRIVATE app/MediaControls_win.cpp)
    # dwmapi: the main window stays cloaked until its first frame (main.cpp).
    target_link_libraries(scancore PRIVATE windowsapp dwmapi shlwapi shell32)
elseif(APPLE AND NOT IOS)
    enable_language(OBJCXX)
    target_sources(scancore PRIVATE app/MediaControls_mac.mm)
    set_source_files_properties(app/MediaControls_mac.mm PROPERTIES COMPILE_FLAGS "-fobjc-arc")
    target_link_libraries(scancore PRIVATE "-framework MediaPlayer" "-framework AppKit")
elseif(IOS)
    # Audiobooks play in the system's player (there is no libmpv).
    enable_language(OBJCXX)
    target_sources(scancore PRIVATE app/MediaControls_mac.mm app/SystemPlayer.h app/SystemPlayer.mm app/ReaderMenu.mm)
    set_source_files_properties(app/MediaControls_mac.mm app/SystemPlayer.mm app/ReaderMenu.mm PROPERTIES COMPILE_FLAGS "-fobjc-arc")
    target_link_libraries(scancore PRIVATE "-framework AVFoundation" "-framework CoreMedia" "-framework MediaPlayer" "-framework UIKit")
endif()
# Keeping the screen on while a video plays (app/KeepAwake.cpp).
if(APPLE AND NOT IOS)
    target_link_libraries(scancore PRIVATE "-framework IOKit" "-framework CoreFoundation")
elseif(UNIX AND NOT ANDROID AND NOT IOS)
    find_package(Qt6 6.9 QUIET COMPONENTS DBus)
    if(Qt6DBus_FOUND)
        target_link_libraries(scancore PRIVATE Qt6::DBus)
        target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_DBUS)
    endif()
endif()

if(SCANCORE_WITH_SYSTEM_WEBVIEW)
    target_link_libraries(scancore PRIVATE Qt6::WebView)
    target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_WEBVIEW)
endif()
if(SCANCORE_WITH_NATIVE_BROWSER)
    target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_NATIVE_BROWSER)
    if(WIN32)
        target_sources(scancore PRIVATE app/NativeBrowser_win.cpp)
        target_link_libraries(scancore PRIVATE scancore_webview2)
    else()
        target_sources(scancore PRIVATE app/NativeBrowser_mac.mm)
        set_source_files_properties(app/NativeBrowser_mac.mm PROPERTIES COMPILE_FLAGS "-fobjc-arc")
        target_link_libraries(scancore PRIVATE "-framework WebKit")
    endif()
endif()
if(SCANCORE_WITH_WEBENGINE)
    target_link_libraries(scancore PRIVATE Qt6::WebEngineQuick Qt6::WebEngineCore)
    target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_WEBENGINE)
endif()
if(TARGET Qt6::TextToSpeech)
    target_link_libraries(scancore PRIVATE Qt6::TextToSpeech)
    target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_TTS)
endif()
# Neural voices (Piper) come as a .tar.gz on Linux and macOS.
if(NOT ANDROID AND NOT WIN32)
    find_package(ZLIB QUIET)
    if(ZLIB_FOUND)
        target_link_libraries(scancore PRIVATE ZLIB::ZLIB)
        target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_ZLIB)
    endif()
endif()
if(TARGET Qt6::Pdf)
    target_link_libraries(scancore PRIVATE Qt6::Pdf)
    target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_PDF)
endif()
if(SCANCORE_HAVE_EXTENSION_HOST)
    # A development build runs extensions with the host built from host/.
    add_dependencies(scancore scancore_host)
    target_compile_definitions(scancore PRIVATE SCANCORE_HOST_DEV_LIB="${SCANCORE_HOST_LIB_DIR}")
endif()
if(SCANCORE_HAVE_ANDROID_HOST)
    # The APK's Gradle build takes the host from libs/ (build.gradle there).
    target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_ANDROID_HOST)
    set(SCANCORE_APK_LIBS ${CMAKE_CURRENT_BINARY_DIR}/android-build/libs)
    add_custom_command(
        OUTPUT ${SCANCORE_APK_LIBS}/scancore-host.aar ${SCANCORE_APK_LIBS}/scancore-host.deps
        COMMAND ${CMAKE_COMMAND} -E make_directory ${SCANCORE_APK_LIBS}
        COMMAND ${CMAKE_COMMAND} -E copy ${SCANCORE_HOST_APP_DIR}/scancore-host.aar
            ${SCANCORE_HOST_APP_DIR}/scancore-host.deps ${SCANCORE_APK_LIBS}/
        DEPENDS ${CMAKE_BINARY_DIR}/scancore_host_android.stamp
        VERBATIM)
    add_custom_target(scancore_host_libs DEPENDS ${SCANCORE_APK_LIBS}/scancore-host.aar)
    add_dependencies(scancore_host_libs scancore_host)
    add_dependencies(scancore scancore_host_libs)
endif()
# AVIF images (Images.cpp): libavif when there is one, and Qt may also have
# an image plugin for them. Windows, macOS and Android: the libavif
# tools/libmpv/build.sh makes beside libmpv (AVIF_DIR, else MPV_DIR), which
# the packages ship with it (on Android with libmpv's other libraries).
# Android's own decoder (Images.java) remains for Android 12 and later.
if(SCANCORE_WITH_AVIF)
    if(NOT DEFINED AVIF_DIR AND DEFINED ENV{AVIF_DIR})
        set(AVIF_DIR $ENV{AVIF_DIR})
    endif()
    if(NOT DEFINED AVIF_DIR AND (WIN32 OR APPLE OR ANDROID) AND DEFINED MPV_DIR)
        set(AVIF_DIR ${MPV_DIR})
    endif()
    if(DEFINED AVIF_DIR)
        find_path(AVIF_INCLUDE_DIR avif/avif.h HINTS ${AVIF_DIR}/include NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH)
        find_library(AVIF_LIBRARY NAMES avif libavif libavif.dll.a HINTS ${AVIF_DIR}/lib NO_DEFAULT_PATH NO_CMAKE_FIND_ROOT_PATH)
        if(AVIF_INCLUDE_DIR AND AVIF_LIBRARY)
            target_include_directories(scancore PRIVATE ${AVIF_INCLUDE_DIR})
            target_link_libraries(scancore PRIVATE ${AVIF_LIBRARY})
            target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_AVIF AVIF_DLL)
            set(AVIF_VERSION "in ${AVIF_DIR}")
            set(SCANCORE_AVIF_LINKED ON)
        endif()
    endif()
    # pkg_check_modules keeps AVIF_FOUND in the cache, so only what was
    # linked above decides (a reconfigured build would skip it otherwise).
    # (Not for iOS: pkg-config there would find the Mac's own libavif.)
    if(NOT SCANCORE_AVIF_LINKED AND NOT ANDROID AND NOT IOS)
        find_package(PkgConfig QUIET)
        if(PkgConfig_FOUND)
            pkg_check_modules(AVIF QUIET IMPORTED_TARGET libavif)
        endif()
    endif()
    if(SCANCORE_AVIF_LINKED)
        message(STATUS "AVIF images: libavif ${AVIF_VERSION}")
    elseif(AVIF_FOUND)
        target_link_libraries(scancore PRIVATE PkgConfig::AVIF)
        target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_AVIF)
        message(STATUS "AVIF images: libavif ${AVIF_VERSION}")
    else()
        message(STATUS "AVIF images: libavif not found (only through a Qt image plugin)")
    endif()
endif()
if(SCANCORE_HAVE_MPV)
    target_link_libraries(scancore PRIVATE scancore_mpv)
    target_compile_definitions(scancore PRIVATE SCANCORE_HAVE_MPV)
    if(ANDROID)
        # libmpv and FFmpeg's libraries, packaged beside the app's.
        set_property(TARGET scancore APPEND PROPERTY QT_ANDROID_EXTRA_LIBS ${SCANCORE_MPV_ANDROID_LIBS})
    endif()
endif()

if(NOT ANDROID)
    install(TARGETS scancore
        BUNDLE DESTINATION .
        RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
endif()
