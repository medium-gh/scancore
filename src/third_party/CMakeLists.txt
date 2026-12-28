# The parts of libarchive 3.8.12 (BSD) and liblzma 5.8.5 (0BSD) that read
# RAR, 7z and tar, as released, with a config.h of SCANCORE's beside each:
# comics in those open without another program, on phones too.
file(GLOB SCANCORE_LZMA_SOURCES CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/liblzma/*/*.c)
file(GLOB SCANCORE_ARCHIVE_SOURCES CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/libarchive/*.c)
add_library(scancore_archive STATIC ${SCANCORE_LZMA_SOURCES} ${SCANCORE_ARCHIVE_SOURCES})
set_target_properties(scancore_archive PROPERTIES
    C_STANDARD 11 AUTOMOC OFF AUTOUIC OFF AUTORCC OFF UNITY_BUILD OFF POSITION_INDEPENDENT_CODE ON)
target_compile_definitions(scancore_archive PRIVATE HAVE_CONFIG_H PUBLIC LIBARCHIVE_STATIC LZMA_API_STATIC)
target_include_directories(scancore_archive SYSTEM INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/libarchive)
# Each finds its own config.h: the one beside it comes first.
set_source_files_properties(${SCANCORE_LZMA_SOURCES} PROPERTIES
    INCLUDE_DIRECTORIES "${CMAKE_CURRENT_SOURCE_DIR}/liblzma;${CMAKE_CURRENT_SOURCE_DIR}/liblzma/api;${CMAKE_CURRENT_SOURCE_DIR}/liblzma/common;${CMAKE_CURRENT_SOURCE_DIR}/liblzma/check;${CMAKE_CURRENT_SOURCE_DIR}/liblzma/lz;${CMAKE_CURRENT_SOURCE_DIR}/liblzma/lzma;${CMAKE_CURRENT_SOURCE_DIR}/liblzma/rangecoder;${CMAKE_CURRENT_SOURCE_DIR}/liblzma/simple;${CMAKE_CURRENT_SOURCE_DIR}/liblzma/delta")
set_source_files_properties(${SCANCORE_ARCHIVE_SOURCES} PROPERTIES
    INCLUDE_DIRECTORIES "${CMAKE_CURRENT_SOURCE_DIR}/libarchive;${CMAKE_CURRENT_SOURCE_DIR}/liblzma/api")
if(MSVC)
    target_compile_definitions(scancore_archive PRIVATE _CRT_SECURE_NO_WARNINGS _CRT_NONSTDC_NO_WARNINGS)
    target_compile_options(scancore_archive PRIVATE /w)
else()
    target_compile_options(scancore_archive PRIVATE -w)
endif()
if(WIN32)
    target_link_libraries(scancore_archive PRIVATE bcrypt)
endif()

# QuickJS-ng 0.19.0 (MIT), its release's one-file form: the engine Mana's
# sources run in (mana/Script.cpp).
add_library(scancore_quickjs STATIC ${CMAKE_CURRENT_SOURCE_DIR}/quickjs/quickjs-amalgam.c)
set_target_properties(scancore_quickjs PROPERTIES
    C_STANDARD 11 C_VISIBILITY_PRESET hidden AUTOMOC OFF AUTOUIC OFF AUTORCC OFF UNITY_BUILD OFF POSITION_INDEPENDENT_CODE ON)
target_include_directories(scancore_quickjs SYSTEM INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/quickjs)
target_compile_definitions(scancore_quickjs PRIVATE _GNU_SOURCE)
if(MSVC)
    target_compile_definitions(scancore_quickjs PRIVATE _CRT_SECURE_NO_WARNINGS _CRT_NONSTDC_NO_WARNINGS WIN32_LEAN_AND_MEAN)
    target_compile_options(scancore_quickjs PRIVATE /w /experimental:c11atomics)
else()
    target_compile_options(scancore_quickjs PRIVATE -w -funsigned-char -fwrapv)
    find_library(SCANCORE_MATH m)
    if(SCANCORE_MATH AND NOT APPLE)
        target_link_libraries(scancore_quickjs PUBLIC m)
    endif()
endif()
