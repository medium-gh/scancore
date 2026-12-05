# Microsoft's WebView2 SDK (headers and the static loader), for the site
# check and sign-in pages on Windows (src/app/NativeBrowser_win.cpp). The
# runtime itself is part of Windows. Downloaded once into the build folder
# from NuGet, checked against its hash; -DWEBVIEW2_DIR=<unpacked package>
# uses one already on disk.
set(SCANCORE_WEBVIEW2_VERSION 1.0.4314.35)
set(SCANCORE_WEBVIEW2_SHA256 90778deb1b77e36292828b4b5833c9255c27533f40e0ddd55891ae718944edc4)

if(NOT WEBVIEW2_DIR)
    set(WEBVIEW2_DIR ${CMAKE_BINARY_DIR}/_deps/webview2-${SCANCORE_WEBVIEW2_VERSION})
    if(NOT EXISTS ${WEBVIEW2_DIR}/build/native/include/WebView2.h)
        set(package ${CMAKE_BINARY_DIR}/_deps/webview2-${SCANCORE_WEBVIEW2_VERSION}.nupkg)
        file(DOWNLOAD
            https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/${SCANCORE_WEBVIEW2_VERSION}/microsoft.web.webview2.${SCANCORE_WEBVIEW2_VERSION}.nupkg
            ${package}
            EXPECTED_HASH SHA256=${SCANCORE_WEBVIEW2_SHA256}
            STATUS status)
        list(GET status 0 code)
        if(NOT code EQUAL 0)
            message(FATAL_ERROR "Could not download the WebView2 SDK: ${status}")
        endif()
        file(ARCHIVE_EXTRACT INPUT ${package} DESTINATION ${WEBVIEW2_DIR})
    endif()
endif()

if(CMAKE_CXX_COMPILER_ARCHITECTURE_ID MATCHES "ARM64")
    set(webview2_arch arm64)
else()
    set(webview2_arch x64)
endif()

add_library(scancore_webview2 INTERFACE)
target_include_directories(scancore_webview2 SYSTEM INTERFACE ${WEBVIEW2_DIR}/build/native/include)
target_link_libraries(scancore_webview2 INTERFACE
    ${WEBVIEW2_DIR}/build/native/${webview2_arch}/WebView2LoaderStatic.lib
    version advapi32 ole32 oleaut32 shell32 shlwapi user32)
