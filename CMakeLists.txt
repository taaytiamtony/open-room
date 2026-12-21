cmake_minimum_required(VERSION 3.20)
project(OpenRoom VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

option(OPENROOM_BUILD_TESTS "Build C++20 DSP unit tests" ON)
option(OPENROOM_BUILD_DESKTOP "Build Cross-Platform Desktop host (Windows/Linux/macOS)" ON)
option(OPENROOM_ENABLE_WEBKITGTK "Embed native GTK3+WebKitGTK window on Linux when available" ON)

# ------------------------------------------------------------------------------
# OpenRoomDSP — Real-time safe C++20 audio engine (CoreAudio / WASAPI / ALSA+PA)
# ------------------------------------------------------------------------------
add_library(OpenRoomDSP STATIC
    Sources/OpenRoomDSP/AudioEngine.cpp
    Sources/OpenRoomDSP/openroom_dsp.cpp
)

target_include_directories(OpenRoomDSP PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/Sources/OpenRoomDSP/include
    ${CMAKE_CURRENT_SOURCE_DIR}/Sources/OpenRoomDSP
)

if(MSVC)
    target_compile_options(OpenRoomDSP PRIVATE /W3 /O2 /EHsc-)
    target_compile_definitions(OpenRoomDSP PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN _CRT_SECURE_NO_WARNINGS)
else()
    target_compile_options(OpenRoomDSP PRIVATE -O3 -fno-exceptions -Wall -Wextra)
endif()

if(APPLE)
    find_library(AUDIOTOOLBOX_FW AudioToolbox REQUIRED)
    find_library(COREAUDIO_FW CoreAudio REQUIRED)
    find_library(COREFOUNDATION_FW CoreFoundation REQUIRED)
    target_link_libraries(OpenRoomDSP PUBLIC ${AUDIOTOOLBOX_FW} ${COREAUDIO_FW} ${COREFOUNDATION_FW})
elseif(WIN32)
    target_link_libraries(OpenRoomDSP PUBLIC ole32 uuid)
elseif(UNIX)
    find_package(Threads REQUIRED)
    target_link_libraries(OpenRoomDSP PUBLIC Threads::Threads ${CMAKE_DL_LIBS})
endif()

# ------------------------------------------------------------------------------
# OpenRoomDesktop — Cross-Platform Native Desktop App (Windows & Linux)
# ------------------------------------------------------------------------------
if(OPENROOM_BUILD_DESKTOP)
    add_executable(OpenRoomDesktop
        CrossPlatform/src/main.cpp
    )

    target_include_directories(OpenRoomDesktop PRIVATE
        ${CMAKE_CURRENT_SOURCE_DIR}/CrossPlatform/src
    )
    target_link_libraries(OpenRoomDesktop PRIVATE OpenRoomDSP)

    if(MSVC)
        target_compile_options(OpenRoomDesktop PRIVATE /W3 /O2)
        target_compile_definitions(OpenRoomDesktop PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN _CRT_SECURE_NO_WARNINGS)
        target_link_libraries(OpenRoomDesktop PRIVATE ws2_32 winmm shell32 ole32)
    elseif(WIN32)
        target_compile_options(OpenRoomDesktop PRIVATE -O2 -Wall -Wextra)
        target_compile_definitions(OpenRoomDesktop PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN)
        target_link_libraries(OpenRoomDesktop PRIVATE ws2_32 winmm shell32 ole32 uuid)
    elseif(UNIX AND NOT APPLE)
        target_compile_options(OpenRoomDesktop PRIVATE -O2 -Wall -Wextra)
        if(OPENROOM_ENABLE_WEBKITGTK)
            find_package(PkgConfig QUIET)
            if(PkgConfig_FOUND)
                pkg_check_modules(WEBKITGTK QUIET webkit2gtk-4.1)
                if(NOT WEBKITGTK_FOUND)
                    pkg_check_modules(WEBKITGTK QUIET webkit2gtk-4.0)
                endif()
                if(WEBKITGTK_FOUND)
                    message(STATUS "OpenRoomDesktop: Enabling native Linux GTK3 + WebKitGTK window")
                    target_compile_definitions(OpenRoomDesktop PRIVATE OPENROOM_USE_WEBKITGTK)
                    target_include_directories(OpenRoomDesktop PRIVATE ${WEBKITGTK_INCLUDE_DIRS})
                    target_link_libraries(OpenRoomDesktop PRIVATE ${WEBKITGTK_LIBRARIES})
                else()
                    message(STATUS "OpenRoomDesktop: WebKitGTK dev headers not found; using desktop browser --app window fallback")
                endif()
            endif()
        endif()
    else()
        target_compile_options(OpenRoomDesktop PRIVATE -O2 -Wall -Wextra)
    endif()

    # Bundle CrossPlatform/ui next to the compiled executable
    add_custom_command(TARGET OpenRoomDesktop POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_directory
            ${CMAKE_CURRENT_SOURCE_DIR}/CrossPlatform/ui
            $<TARGET_FILE_DIR:OpenRoomDesktop>/ui
        COMMENT "Bundling CrossPlatform/ui assets next to OpenRoomDesktop"
    )
endif()

# ------------------------------------------------------------------------------
# OpenRoomDSPTestsCpp — Standalone Cross-Platform C++20 Test Suite
# ------------------------------------------------------------------------------
if(OPENROOM_BUILD_TESTS)
    enable_testing()
    add_executable(OpenRoomDSPTestsCpp
        Tests/OpenRoomDSPTestsCpp/main.cpp
    )
    target_include_directories(OpenRoomDSPTestsCpp PRIVATE
        ${CMAKE_CURRENT_SOURCE_DIR}/CrossPlatform/src
    )
    target_link_libraries(OpenRoomDSPTestsCpp PRIVATE OpenRoomDSP)
    if(MSVC)
        target_compile_options(OpenRoomDSPTestsCpp PRIVATE /W3 /O2)
        target_compile_definitions(OpenRoomDSPTestsCpp PRIVATE NOMINMAX WIN32_LEAN_AND_MEAN _CRT_SECURE_NO_WARNINGS)
    else()
        target_compile_options(OpenRoomDSPTestsCpp PRIVATE -O2 -Wall -Wextra)
    endif()
    add_test(NAME OpenRoomDSPTestsCpp COMMAND OpenRoomDSPTestsCpp)
endif()
