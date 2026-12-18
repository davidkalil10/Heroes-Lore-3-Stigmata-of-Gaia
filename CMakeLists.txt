cmake_minimum_required(VERSION 3.16)
project(heroes_lore_3 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

option(HL3_SWITCH2 "Build for Nintendo Switch 2 (ounce-devkit + OunceVK)" OFF)
if(HL3_SWITCH2)
    set(HL3_SWITCH ON CACHE BOOL "Build Horizon runtime" FORCE)
endif()

option(HL3_SWITCH "Build for Nintendo Switch (devkitA64 + libnx + Unicorn TCI)" OFF)
option(HL3_TCI "Use Unicorn TCI interpreter backend" ${HL3_SWITCH})
if(IOS)
    set(HL3_TCI ON CACHE BOOL "Use Unicorn TCI interpreter backend" FORCE)
    set(ENV{ARCHFLAGS} "-arch arm64")
    enable_language(OBJC OBJCXX)
endif()

# Unicorn 2 ARMv6 engine (static library, ARM target only for fast builds)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(UNICORN_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(UNICORN_INSTALL OFF CACHE BOOL "" FORCE)
set(UNICORN_LEGACY_STATIC_ARCHIVE OFF CACHE BOOL "" FORCE)
set(UNICORN_ARCH "arm" CACHE STRING "" FORCE)
if(HL3_TCI OR HL3_SWITCH)
    set(UNICORN_INTERPRETER ON CACHE BOOL "" FORCE)
    set(HL3_UNICORN_DIR "${CMAKE_CURRENT_SOURCE_DIR}/third_party/unicorn-tci/unicorn-engine-sys-tci")
else()
    set(HL3_UNICORN_DIR "${CMAKE_CURRENT_SOURCE_DIR}/third_party/unicorn")
endif()
if(HL3_SWITCH2)
    # The SDK initializes compiler flags after reading the toolchain. Supply
    # this compatibility header to Unicorn through inherited include paths.
    include_directories(${CMAKE_CURRENT_SOURCE_DIR}/platforms/switch/compat)
endif()
add_subdirectory(${HL3_UNICORN_DIR} unicorn-build)

if(WIN32 OR HL3_SWITCH)
    set(ZLIB_USE_STATIC_LIBS ON)
endif()
find_package(ZLIB REQUIRED)
find_package(Threads REQUIRED)

if(ANDROID)
    set(SDL_SHARED ON CACHE BOOL "" FORCE)
    set(SDL_STATIC OFF CACHE BOOL "" FORCE)
    set(SDL_HIDAPI ON CACHE BOOL "" FORCE)
    set(SDL_HIDAPI_LIBUSB OFF CACHE BOOL "" FORCE)
    set(SDL_TEST OFF CACHE BOOL "" FORCE)
    set(SDL_VULKAN OFF CACHE BOOL "" FORCE)
    add_subdirectory(third_party/SDL2 SDL2-build)
    set(HL3_SDL2_TARGET SDL2::SDL2)
elseif(IOS)
    set(SDL_SHARED OFF CACHE BOOL "" FORCE)
    set(SDL_STATIC ON CACHE BOOL "" FORCE)
    set(SDL_TEST OFF CACHE BOOL "" FORCE)
    set(SDL_VULKAN OFF CACHE BOOL "" FORCE)
    add_subdirectory(third_party/SDL2 SDL2-build)
    set(HL3_SDL2_TARGET SDL2::SDL2-static)
elseif(HL3_SWITCH2)
    # Switch 1's sdl2.pc embeds absolute libnx/Mesa paths. Find only the
    # reusable C libraries here; take startup and graphics from Switch 2.
    set(HL3_DKP "$ENV{DEVKITPRO}")
    find_library(HL3_S2_SDL2 SDL2 PATHS "${HL3_DKP}/portlibs/switch/lib" NO_DEFAULT_PATH REQUIRED)
    find_library(HL3_S2_CURL curl PATHS "${HL3_DKP}/portlibs/switch/lib" NO_DEFAULT_PATH REQUIRED)
    find_library(HL3_S2_EGL EGL PATHS "${HL3_DKP}/portlibs/switch2/lib" NO_DEFAULT_PATH REQUIRED)
    find_library(HL3_S2_NX nx PATHS "${HL3_DKP}/libounce/lib" NO_DEFAULT_PATH REQUIRED)
    add_library(hl3_switch2_sdl2 INTERFACE)
    target_include_directories(hl3_switch2_sdl2 INTERFACE
        "${HL3_DKP}/portlibs/switch/include/SDL2"
        "${HL3_DKP}/portlibs/switch/include")
    target_link_libraries(hl3_switch2_sdl2 INTERFACE ${HL3_S2_SDL2})
    set(HL3_SDL2_TARGET hl3_switch2_sdl2)
elseif(HL3_SWITCH)
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(SDL2 REQUIRED IMPORTED_TARGET sdl2)
    pkg_check_modules(CURL REQUIRED IMPORTED_TARGET libcurl)
    set(HL3_SDL2_TARGET PkgConfig::SDL2)
else()
    find_package(SDL2 CONFIG QUIET)
    if(WIN32 AND TARGET SDL2::SDL2-static)
        set(HL3_SDL2_TARGET SDL2::SDL2-static)
    elseif(TARGET SDL2::SDL2)
        set(HL3_SDL2_TARGET SDL2::SDL2)
    elseif(TARGET SDL2::SDL2-static)
        set(HL3_SDL2_TARGET SDL2::SDL2-static)
    else()
        find_package(PkgConfig REQUIRED)
        pkg_check_modules(SDL2 REQUIRED IMPORTED_TARGET sdl2)
        set(HL3_SDL2_TARGET PkgConfig::SDL2)
    endif()

    if(NOT WIN32)
        find_package(CURL QUIET)
        if(TARGET CURL::libcurl)
            set(HL3_CURL_TARGET CURL::libcurl)
        else()
            find_package(PkgConfig REQUIRED)
            pkg_check_modules(CURL REQUIRED IMPORTED_TARGET libcurl)
            set(HL3_CURL_TARGET PkgConfig::CURL)
        endif()
    endif()
endif()

add_library(hl3_core STATIC
    src/core/zip_archive.cpp
    src/core/json_mini.cpp
    src/core/bundle.cpp
    src/core/macho_loader.cpp
    src/core/machine.cpp
    src/core/arm_fast_cpu.cpp
    src/core/objc.cpp
    src/core/runtime.cpp
    src/platform/display_config.cpp
    src/platform/i18n.cpp
    src/platform/net_http.cpp
    src/platform/png_codec.cpp
    src/platform/cloud_save.cpp
    src/platform/updater.cpp
    src/platform/ui_renderer.cpp
    src/platform/options_modal.cpp
    src/platform/input_controller.cpp
    src/hle/hle_libc.cpp
    src/hle/hle_foundation.cpp
    src/hle/hle_uikit.cpp
    src/hle/gl_bridge.cpp
    src/hle/hle_gl.cpp
    src/audio/audio_mixer.cpp
    src/audio/hle_audio.cpp
)

target_include_directories(hl3_core PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/src
    ${HL3_UNICORN_DIR}/include
)

target_link_libraries(hl3_core PUBLIC
    unicorn
    ZLIB::ZLIB
    ${HL3_SDL2_TARGET}
    Threads::Threads
)
if(HL3_TCI OR HL3_SWITCH)
    target_compile_definitions(hl3_core PUBLIC HL3_USE_FAST_CPU=1)
endif()

if(WIN32)
    target_compile_definitions(hl3_core PUBLIC NOMINMAX _CRT_SECURE_NO_WARNINGS SDL_MAIN_HANDLED)
    target_link_libraries(hl3_core PUBLIC opengl32 winhttp shell32 gdi32 ole32)
elseif(ANDROID)
    target_link_libraries(hl3_core PUBLIC log android)
elseif(IOS)
    target_sources(hl3_core PRIVATE src/platform/ios_http.mm)
    target_link_libraries(hl3_core PUBLIC
        "-framework Foundation"
        "-framework UIKit"
        "-framework OpenGLES"
    )
elseif(HL3_SWITCH2)
    target_compile_definitions(hl3_core PUBLIC SDL_MAIN_HANDLED CURL_STATICLIB)
    target_link_libraries(hl3_core PUBLIC
        ${HL3_S2_CURL}
        ${HL3_SDL2_TARGET}
        ${HL3_S2_EGL}
        mbedtls mbedx509 mbedcrypto
        ${HL3_S2_NX}
        m
    )
elseif(HL3_SWITCH)
    target_compile_definitions(hl3_core PUBLIC SDL_MAIN_HANDLED)
    target_link_libraries(hl3_core PUBLIC
        PkgConfig::CURL
        PkgConfig::SDL2
        EGL
        glapi
        drm_nouveau
        mbedtls
        mbedx509
        mbedcrypto
        nx
        m
    )
else()
    target_compile_definitions(hl3_core PUBLIC SDL_MAIN_HANDLED)
    target_link_libraries(hl3_core PUBLIC ${HL3_CURL_TARGET} ${CMAKE_DL_LIBS})
endif()

function(hl3_configure_exe TARGET_NAME)
    target_link_libraries(${TARGET_NAME} PRIVATE hl3_core)
    if(MINGW)
        target_link_options(${TARGET_NAME} PRIVATE -static -static-libgcc -static-libstdc++)
    endif()
endfunction()

if(ANDROID)
    add_library(main SHARED src/main.cpp)
    target_link_libraries(main PRIVATE hl3_core)
else()
    set(HL3_APP_SOURCES src/main.cpp)
    if(WIN32)
        list(APPEND HL3_APP_SOURCES assets/hl3.rc)
    endif()

    if(IOS)
        add_executable(HeroesLore3 MACOSX_BUNDLE ${HL3_APP_SOURCES})
        target_link_libraries(HeroesLore3 PRIVATE SDL2::SDL2main)
        hl3_configure_exe(HeroesLore3)
        set_target_properties(HeroesLore3 PROPERTIES
            MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/ios/Info.plist"
            XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED "NO"
            XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED "NO"
        )
    else()
        add_executable(HeroesLore3 ${HL3_APP_SOURCES})
        hl3_configure_exe(HeroesLore3)
    endif()
    if(HL3_SWITCH)
        target_sources(HeroesLore3 PRIVATE platforms/switch/unicorn_os.c)
        target_include_directories(HeroesLore3 PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/platforms/switch/compat)
        set_target_properties(HeroesLore3 PROPERTIES SUFFIX ".elf")
        if(HL3_SWITCH2)
            target_link_options(HeroesLore3 PRIVATE "-Wl,-Map=${CMAKE_BINARY_DIR}/HeroesLore3.map")
        endif()
    endif()

    if(NOT HL3_SWITCH AND NOT CMAKE_CROSSCOMPILING)
        enable_testing()

        add_executable(test_macho_boot tests/cpp/test_macho_boot.cpp)
        hl3_configure_exe(test_macho_boot)
        add_test(NAME macho_boot COMMAND test_macho_boot)

        add_executable(test_headless_runtime tests/cpp/test_headless_runtime.cpp)
        hl3_configure_exe(test_headless_runtime)
        add_test(NAME headless_runtime COMMAND test_headless_runtime)

        add_executable(test_platform_services tests/cpp/test_platform_services.cpp)
        hl3_configure_exe(test_platform_services)
        add_test(NAME platform_services COMMAND test_platform_services)
    endif()
endif()
