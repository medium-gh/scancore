find_package(Qt6 REQUIRED COMPONENTS Test)
add_test(NAME icons COMMAND ${CMAKE_COMMAND} -DSOURCE_DIR=${PROJECT_SOURCE_DIR} -P ${CMAKE_CURRENT_SOURCE_DIR}/icons.cmake)
# Real QML controls and page bindings with deterministic service boundaries.
# Qt 6's own first: Linux distributions keep Qt 5's runner on the PATH (Arch:
# /usr/bin), and it needs versioned imports.
find_program(SCANCORE_QMLTESTRUNNER qmltestrunner
    HINTS "${QT6_INSTALL_PREFIX}/${QT6_INSTALL_BINS}" "${QT6_INSTALL_PREFIX}/${QT6_INSTALL_LIBEXECS}" "${QT6_INSTALL_PREFIX}/bin"
    NO_DEFAULT_PATH)
find_program(SCANCORE_QMLTESTRUNNER qmltestrunner)
if(SCANCORE_QMLTESTRUNNER)
    add_test(NAME qml COMMAND ${CMAKE_COMMAND}
        -DSOURCE_DIR=${PROJECT_SOURCE_DIR} -DBINARY_DIR=${CMAKE_CURRENT_BINARY_DIR}
        -DQMLTESTRUNNER=${SCANCORE_QMLTESTRUNNER}
        -P ${CMAKE_CURRENT_SOURCE_DIR}/qml/run.cmake)
    # Again in the phone layout: touch-only paths (Theme.touch) run nowhere
    # else on a computer.
    add_test(NAME qml_touch COMMAND ${CMAKE_COMMAND}
        -DSOURCE_DIR=${PROJECT_SOURCE_DIR} -DBINARY_DIR=${CMAKE_CURRENT_BINARY_DIR}
        -DQMLTESTRUNNER=${SCANCORE_QMLTESTRUNNER} -DLOOK_AS=android
        -P ${CMAKE_CURRENT_SOURCE_DIR}/qml/run.cmake)
endif()
# The app itself: every page opened and closed in both looks, on a computer
# and in the phone layout, must end up shown (2.12.1 and 2.12.3 left pages
# hidden). Linux only: the other systems' builds need deploying to start.
if(NOT ANDROID AND NOT IOS)
    add_test(NAME screen_inventory COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DWORK=${CMAKE_CURRENT_BINARY_DIR}/screen-inventory -DLIMIT=60
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/screens.cmake)
    add_test(NAME sync_recovery COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DWORK=${CMAKE_CURRENT_BINARY_DIR}/sync-recovery
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/sync.cmake)
    add_test(NAME reading_workflow COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/ReadingWorkflow.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/reading-workflow -DLIMIT=60
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/reading.cmake)
endif()

if(UNIX AND NOT APPLE AND NOT ANDROID)
    # Offscreen defaults to a square display. Fullscreen must remain in
    # landscape after the simulated rotation, as it would on the phone.
    file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/landscape.json"
        [[{"screens":[{"name":"phone","x":0,"y":0,"width":820,"height":400,"logicalDpi":96,"logicalBaseDpi":96,"dpr":1}]}]])
    add_test(NAME watch_rotation COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/WatchRotation.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/watch-rotation -DLOOK_AS=android -DSIZE=360,760 -DLIMIT=30
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    set_tests_properties(watch_rotation PROPERTIES ENVIRONMENT
        "QT_QPA_PLATFORM=offscreen:configfile=${CMAKE_CURRENT_BINARY_DIR}/landscape.json")
    add_test(NAME diagnostics_redaction COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/Diagnostics.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/diagnostics -DLIMIT=30
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    add_test(NAME browse_recovery COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/BrowseRecovery.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/browse-recovery -DLOOK_AS=android -DSIZE=412,870 -DLIMIT=30
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    add_test(NAME account_privacy COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/AccountPrivacyProbe.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/account-privacy -DLOOK_AS=android -DSIZE=390,844 -DLIMIT=30
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    add_test(NAME library_covers COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/LibraryCovers.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/library-covers -DLOOK_AS=android -DSIZE=480,870 -DLIMIT=30
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    add_test(NAME cover_flight COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/CoverFlight.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/cover-flight -DLOOK_AS=android -DSIZE=390,810 -DLIMIT=30
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    add_test(NAME home_shelves COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/HomeShelves.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/home-shelves -DLOOK_AS=android -DSIZE=412,870 -DLIMIT=30
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    foreach(look desktop android)
        add_test(NAME pages_shown_${look} COMMAND ${CMAKE_COMMAND}
            -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/PagesShown.qml
            -DWORK=${CMAKE_CURRENT_BINARY_DIR}/pages-shown-${look}
            $<$<STREQUAL:${look},android>:-DLOOK_AS=android>
            -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
        set_tests_properties(pages_shown_${look} PROPERTIES TIMEOUT 900)
    endforeach()
    # Frame times of Retro's page turns and the welcome's steps against a
    # budget (FrameTimes.qml). Timings need a quiet machine with a GPU, so
    # only with SCANCORE_FRAME_BUDGET=1; tools/frame-times.sh also runs it
    # on an Android emulator.
    add_test(NAME frame_times COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/FrameTimes.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/frame-times -DPROFILE=ON -DGL=ON -DSIZE=412,880
        -DOPT_IN=SCANCORE_FRAME_BUDGET
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    set_tests_properties(frame_times PROPERTIES TIMEOUT 900 SKIP_REGULAR_EXPRESSION "Skipped: set")
    # Reader presets in the readers, and each library list's own order.
    add_test(NAME reader_presets COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/ReaderPresets.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/reader-presets
        "-DSTART=\"fixtures\":\"${CMAKE_CURRENT_SOURCE_DIR}/fixtures\"" -DLIMIT=120
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    set_tests_properties(reader_presets PROPERTIES TIMEOUT 180)
    # The next song plays by itself when its address is asked for in its turn.
    add_test(NAME next_song COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/NextSong.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/next-song
        "-DSTART=\"fixtures\":\"${CMAKE_CURRENT_SOURCE_DIR}/fixtures\"" -DLIMIT=80
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    set_tests_properties(next_song PROPERTIES TIMEOUT 120)
    # A whole backup in the library at once, with none of its sources here.
    add_test(NAME moving_here COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/MovingHere.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/moving-here
        "-DSTART=\"backup\":\"${CMAKE_CURRENT_SOURCE_DIR}/fixtures/komikku-1.14.1.tachibk\",\"titles\":4" -DLIMIT=80
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    set_tests_properties(moving_here PROPERTIES TIMEOUT 120)
    # The queue is there again, paused, at the next start.
    add_test(NAME kept_queue COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/KeptQueue.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/kept-queue
        "-DSTART=\"fixtures\":\"${CMAKE_CURRENT_SOURCE_DIR}/fixtures\"" -DLIMIT=80
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    set_tests_properties(kept_queue PROPERTIES TIMEOUT 120)
    # Audiobooks: which files are one, the place, speed, timer and chapters.
    add_test(NAME audiobook_player COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/Audiobooks.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/audiobook-player
        "-DSTART=\"fixtures\":\"${CMAKE_CURRENT_SOURCE_DIR}/fixtures\"" -DLIMIT=110
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    set_tests_properties(audiobook_player PROPERTIES TIMEOUT 150)
    # A comic and a book from tests/fixtures open in their readers (the
    # release workflow's smoke run also plays a video on Windows and macOS).
    add_test(NAME smoke COMMAND ${CMAKE_COMMAND}
        -DAPP=$<TARGET_FILE:scancore> -DPROBE=${CMAKE_CURRENT_SOURCE_DIR}/app/Smoke.qml
        -DWORK=${CMAKE_CURRENT_BINARY_DIR}/smoke
        "-DSTART=\"fixtures\":\"${CMAKE_CURRENT_SOURCE_DIR}/fixtures\",\"noPlayer\":true" -DLIMIT=240
        -P ${CMAKE_CURRENT_SOURCE_DIR}/app/run.cmake)
    set_tests_properties(smoke PROPERTIES TIMEOUT 300)
endif()
# The HTML layer, parsers and "Read from".
qt_add_executable(scancore_tests tst_parsing.cpp)
target_link_libraries(scancore_tests PRIVATE scancore_core scancore_lexbor Qt6::Test)
add_test(NAME parsing COMMAND scancore_tests)
target_compile_definitions(scancore_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")

# Subtitle timing from the audio.
qt_add_executable(scancore_subsync_tests tst_subsync.cpp)
target_link_libraries(scancore_subsync_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME subsync COMMAND scancore_subsync_tests)

# YouTube Music: its answers parsed, and the stream it plays.
qt_add_executable(scancore_ytm_tests tst_ytm.cpp ${PROJECT_SOURCE_DIR}/src/app/YtMusic.cpp ${PROJECT_SOURCE_DIR}/src/app/Lyrics.cpp
    ${PROJECT_SOURCE_DIR}/src/app/Listens.cpp)
target_compile_definitions(scancore_ytm_tests PRIVATE SCANCORE_VERSION="${PROJECT_VERSION}")
target_include_directories(scancore_ytm_tests PRIVATE ${PROJECT_SOURCE_DIR}/src)
target_link_libraries(scancore_ytm_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME ytm COMMAND scancore_ytm_tests)

# Tracker catalogues, content language and "Read from".
qt_add_executable(scancore_catalogue_tests tst_catalogue.cpp)
target_link_libraries(scancore_catalogue_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME catalogue COMMAND scancore_catalogue_tests)
target_compile_definitions(scancore_catalogue_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")

# The order to watch a family of shows in, from stored AniList answers.
qt_add_executable(scancore_watchorder_tests tst_watchorder.cpp)
target_link_libraries(scancore_watchorder_tests PRIVATE scancore_core Qt6::Test)
target_compile_definitions(scancore_watchorder_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")
add_test(NAME watchorder COMMAND scancore_watchorder_tests)
# And the order to read comics and novels in.
qt_add_executable(scancore_readingorder_tests tst_readingorder.cpp)
target_link_libraries(scancore_readingorder_tests PRIVATE scancore_core Qt6::Test)
target_compile_definitions(scancore_readingorder_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")
add_test(NAME readingorder COMMAND scancore_readingorder_tests)

# What pages keep of their tasks.
qt_add_executable(scancore_task_tests tst_task.cpp ${PROJECT_SOURCE_DIR}/src/core/Task.cpp)
target_include_directories(scancore_task_tests PRIVATE ${PROJECT_SOURCE_DIR}/src)
target_link_libraries(scancore_task_tests PRIVATE scancore_core Qt6::Qml Qt6::QmlPrivate Qt6::Test)
add_test(NAME task COMMAND scancore_task_tests)

# The library on a scratch database: moving series between sources.
qt_add_executable(scancore_library_tests tst_library.cpp
    ${PROJECT_SOURCE_DIR}/src/app/Playlists.cpp ${PROJECT_SOURCE_DIR}/src/app/Playlists.h
    ${PROJECT_SOURCE_DIR}/src/core/Task.cpp ${PROJECT_SOURCE_DIR}/src/core/Task.h)
target_include_directories(scancore_library_tests PRIVATE ${PROJECT_SOURCE_DIR}/src ${PROJECT_SOURCE_DIR}/src/app)
target_link_libraries(scancore_library_tests PRIVATE scancore_core Qt6::Qml Qt6::Test Qt6::CorePrivate)
target_compile_definitions(scancore_library_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")
add_test(NAME library COMMAND scancore_library_tests)

# OPDS catalogues: feeds, sections, search, streamed pages and files.
qt_add_executable(scancore_opds_tests tst_opds.cpp)
target_link_libraries(scancore_opds_tests PRIVATE scancore_core Qt6::Test Qt6::CorePrivate)
target_compile_definitions(scancore_opds_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")
add_test(NAME opds COMMAND scancore_opds_tests)

# Jellyfin as an anime server: listings, episodes, videos, positions.
qt_add_executable(scancore_jellyfin_tests tst_jellyfin.cpp)
target_link_libraries(scancore_jellyfin_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME jellyfin COMMAND scancore_jellyfin_tests)

qt_add_executable(scancore_addons_tests tst_addons.cpp)
target_link_libraries(scancore_addons_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME addons COMMAND scancore_addons_tests)

# FB2 and MOBI books for the novel reader.
qt_add_executable(scancore_ebooks_tests tst_ebooks.cpp)
target_link_libraries(scancore_ebooks_tests PRIVATE scancore_core Qt6::Test)
target_compile_definitions(scancore_ebooks_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")
add_test(NAME ebooks COMMAND scancore_ebooks_tests)

# Text helpers (sentences for reading aloud).
qt_add_executable(scancore_text_tests tst_text.cpp)
target_link_libraries(scancore_text_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME text COMMAND scancore_text_tests)

# Audiobooks: which files are one book, chapters, places, the sleep timer.
qt_add_executable(scancore_audiobook_tests tst_audiobooks.cpp
    ${PROJECT_SOURCE_DIR}/src/app/SleepTimer.cpp ${PROJECT_SOURCE_DIR}/src/app/SleepTimer.h
    ${PROJECT_SOURCE_DIR}/src/app/SoundFocus.cpp ${PROJECT_SOURCE_DIR}/src/app/SoundFocus.h)
target_include_directories(scancore_audiobook_tests PRIVATE ${PROJECT_SOURCE_DIR}/src)
target_compile_definitions(scancore_audiobook_tests PRIVATE FIXTURES="${CMAKE_CURRENT_SOURCE_DIR}/fixtures")
target_link_libraries(scancore_audiobook_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME audiobooks COMMAND scancore_audiobook_tests)

# Touches: how lists are thrown and which one takes a swipe.
if(TARGET Qt6::QuickPrivate)
    qt_add_executable(scancore_touch_tests tst_touch.cpp ${PROJECT_SOURCE_DIR}/src/app/Touch.cpp)
    target_include_directories(scancore_touch_tests PRIVATE ${PROJECT_SOURCE_DIR}/src)
    target_compile_definitions(scancore_touch_tests PRIVATE SCANCORE_QUICK_PRIVATE)
    target_link_libraries(scancore_touch_tests PRIVATE Qt6::Quick Qt6::Test Qt6::CorePrivate Qt6::GuiPrivate Qt6::QuickPrivate)
    add_test(NAME touch COMMAND scancore_touch_tests)
    # (It measures how fast things move: not beside others that keep the
    # processor busy.)
    set_tests_properties(touch PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen" RUN_SERIAL TRUE)
endif()

# Anime episodes saved for offline playback (HLS, files).
qt_add_executable(scancore_video_tests tst_video.cpp ${PROJECT_SOURCE_DIR}/src/app/CastProxy.cpp ${PROJECT_SOURCE_DIR}/src/app/CastProxy.h
    ${PROJECT_SOURCE_DIR}/src/app/CastRoku.cpp ${PROJECT_SOURCE_DIR}/src/app/CastRoku.h)
target_include_directories(scancore_video_tests PRIVATE ${PROJECT_SOURCE_DIR}/src ${PROJECT_SOURCE_DIR}/src/app)
target_link_libraries(scancore_video_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME video COMMAND scancore_video_tests)

qt_add_executable(scancore_bubble_tests tst_bubbles.cpp ${PROJECT_SOURCE_DIR}/src/app/BubbleShape.cpp)
target_include_directories(scancore_bubble_tests PRIVATE ${PROJECT_SOURCE_DIR}/src)
target_link_libraries(scancore_bubble_tests PRIVATE Qt6::Gui Qt6::Test)
add_test(NAME bubbles COMMAND scancore_bubble_tests)

qt_add_executable(scancore_feature_tests tst_features.cpp)
target_link_libraries(scancore_feature_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME features COMMAND scancore_feature_tests)

# Casting helpers: Roku SSDP/ECP parsing, Play on Roku URLs, HLS start offset.
qt_add_executable(scancore_cast_tests tst_cast.cpp
    ${PROJECT_SOURCE_DIR}/src/app/CastRoku.cpp ${PROJECT_SOURCE_DIR}/src/app/CastRoku.h
    ${PROJECT_SOURCE_DIR}/src/app/CastProxy.cpp ${PROJECT_SOURCE_DIR}/src/app/CastProxy.h)
target_include_directories(scancore_cast_tests PRIVATE ${PROJECT_SOURCE_DIR}/src ${PROJECT_SOURCE_DIR}/src/app)
target_link_libraries(scancore_cast_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME cast COMMAND scancore_cast_tests)

# The remote for Android TV: its key, its messages and a simulated TV.
qt_add_executable(scancore_tvremote_tests tst_tvremote.cpp)
target_link_libraries(scancore_tvremote_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME tvremote COMMAND scancore_tvremote_tests)

# The player going to the next episode while it draws (libmpv, OpenGL).
if(SCANCORE_HAVE_MPV AND NOT ANDROID)
    qt_add_executable(scancore_player_tests tst_player.cpp
        ${PROJECT_SOURCE_DIR}/src/app/MpvPlayer.cpp ${PROJECT_SOURCE_DIR}/src/app/MpvPlayer.h
        ${PROJECT_SOURCE_DIR}/src/app/CrashLog.cpp ${PROJECT_SOURCE_DIR}/src/app/CrashLog.h
        ${PROJECT_SOURCE_DIR}/src/app/SoundFocus.cpp ${PROJECT_SOURCE_DIR}/src/app/SoundFocus.h
        ${PROJECT_SOURCE_DIR}/src/core/Task.cpp ${PROJECT_SOURCE_DIR}/src/core/Task.h)
    target_include_directories(scancore_player_tests PRIVATE ${PROJECT_SOURCE_DIR}/src ${PROJECT_SOURCE_DIR}/src/app)
    target_link_libraries(scancore_player_tests PRIVATE scancore_core scancore_mpv Qt6::Quick Qt6::OpenGL Qt6::Test)
    target_compile_definitions(scancore_player_tests PRIVATE SCANCORE_HAVE_MPV SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")
    if(TARGET Qt6::GuiPrivate)
        target_compile_definitions(scancore_player_tests PRIVATE SCANCORE_QUICK_PRIVATE)
        target_link_libraries(scancore_player_tests PRIVATE Qt6::GuiPrivate)
    endif()
    add_test(NAME player COMMAND scancore_player_tests)
    if(WIN32)
        # The same where there is no OpenGL (Windows on ARM).
        add_test(NAME player_direct3d COMMAND scancore_player_tests)
        set_tests_properties(player_direct3d PROPERTIES ENVIRONMENT "SCANCORE_PLAYER_SCENE=direct3d")
    endif()
endif()

# The translator's languages, and what Google and DeepL are asked.
qt_add_executable(scancore_translation_tests tst_translation.cpp)
target_link_libraries(scancore_translation_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME translation COMMAND scancore_translation_tests)

# Translating on the computer: ONNX Runtime with PaddleOCR and Opus-MT
# (needs the downloaded models; see the test).
qt_add_executable(scancore_ondevice_tests tst_ondevice.cpp
    ${PROJECT_SOURCE_DIR}/src/app/LocalOcr.cpp ${PROJECT_SOURCE_DIR}/src/app/LocalOcr.h
    ${PROJECT_SOURCE_DIR}/src/app/LocalUpscale.cpp ${PROJECT_SOURCE_DIR}/src/app/LocalUpscale.h)
target_link_libraries(scancore_ondevice_tests PRIVATE scancore_core Qt6::Gui Qt6::Test)
add_test(NAME ondevice COMMAND scancore_ondevice_tests)

# Extension repositories, trust, installs and extension sources.
qt_add_executable(scancore_extension_tests tst_extensions.cpp)
target_link_libraries(scancore_extension_tests PRIVATE scancore_core Qt6::Test Qt6::CorePrivate)
add_test(NAME extensions COMMAND scancore_extension_tests)
target_compile_definitions(scancore_extension_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")

# Mana sources: ciphers, repositories, a small source run end to end.
qt_add_executable(scancore_mana_tests tst_mana.cpp)
target_link_libraries(scancore_mana_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME mana COMMAND scancore_mana_tests)
target_compile_definitions(scancore_mana_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")

if(SCANCORE_HAVE_EXTENSION_HOST)
    # The host's own tests (Kotlin): the test extension loaded, converted and
    # run against the fixture site.
    add_test(NAME host COMMAND ${SCANCORE_GRADLE} -p ${SCANCORE_HOST_DIR} --console=plain -q :core:test :desktop:test)
    # The app's side: a fixture repository, install and trust, the host as a
    # helper process, the extension source and its images.
    qt_add_executable(scancore_host_tests tst_host.cpp)
    target_link_libraries(scancore_host_tests PRIVATE scancore_core Qt6::Test)
    add_dependencies(scancore_host_tests scancore_host)
    add_test(NAME host_process COMMAND scancore_host_tests)
    target_compile_definitions(scancore_host_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}"
        SCANCORE_HOST_DEV_LIB="${SCANCORE_HOST_LIB_DIR}" SCANCORE_TESTEXT_APK="${SCANCORE_TESTEXT_APK}"
        SCANCORE_TESTANIME_APK="${SCANCORE_TESTANIME_APK}")
endif()

# Live source checks (network); run by hand or from the scheduled workflow.
qt_add_executable(scancore_probe probe.cpp)
target_link_libraries(scancore_probe PRIVATE scancore_core)
target_compile_definitions(scancore_probe PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}"
    SCANCORE_MAL_CLIENT_ID="${SCANCORE_MAL_CLIENT_ID}")
# LNReader plugins in QJSEngine: modules, web APIs, network, storage, limits.
qt_add_executable(scancore_plugin_tests tst_plugins.cpp)
target_link_libraries(scancore_plugin_tests PRIVATE scancore_core Qt6::Test)
add_test(NAME plugins COMMAND scancore_plugin_tests)
target_compile_definitions(scancore_plugin_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")

# Console programs on Windows too, so CTest shows their output.
foreach(test scancore_tests scancore_opds_tests scancore_catalogue_tests scancore_extension_tests scancore_plugin_tests scancore_probe scancore_host_tests)
    if(TARGET ${test})
        set_target_properties(${test} PROPERTIES WIN32_EXECUTABLE FALSE)
    endif()
endforeach()

# Comics in RAR, 7z and tar files.
qt_add_executable(scancore_archives_tests tst_archives.cpp)
target_link_libraries(scancore_archives_tests PRIVATE scancore_core Qt6::Gui Qt6::Test Qt6::CorePrivate)
target_compile_definitions(scancore_archives_tests PRIVATE SCANCORE_SOURCE_DIR="${PROJECT_SOURCE_DIR}")
add_test(NAME archives COMMAND scancore_archives_tests)
