cmake_minimum_required(VERSION 3.24)
project(deps_smoke C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(MSVC)
    add_compile_options(/utf-8)
endif()

# Each smoke_* program covers one layer of the dependencies. The libraries are
# found the way Inkscape finds them: pkg-config modules plus CMake's FindIconv
# and FindIntl. tests/run-deps-smoke.ps1 runs every smoke_*.exe.
find_package(PkgConfig REQUIRED)

# M1: base C libraries
pkg_check_modules(BASE REQUIRED IMPORTED_TARGET
    zlib bzip2 libbrotlidec libpng libjpeg libtiff-4 freetype2 expat
    libpcre2-8 libffi libxml-2.0 libxslt libexslt icu-uc icu-i18n)
find_package(Iconv REQUIRED)
find_package(Intl REQUIRED)
add_executable(smoke_base base.c)
target_link_libraries(smoke_base PRIVATE PkgConfig::BASE Iconv::Iconv Intl::Intl)

# M2: GLib and the C++ base
pkg_check_modules(GLIBMM REQUIRED IMPORTED_TARGET
    glib-2.0 gobject-2.0 gio-2.0 gmodule-2.0 sigc++-3.0>=3.6 glibmm-2.68>=2.78.1 giomm-2.68)
add_executable(smoke_glibmm glibmm.cpp)
target_link_libraries(smoke_glibmm PRIVATE PkgConfig::GLIBMM)

# M3: text and 2D graphics, with the modules and minimum versions Inkscape asks for
pkg_check_modules(TEXT REQUIRED IMPORTED_TARGET
    pixman-1 fontconfig fribidi freetype2 harfbuzz>=8.0.0 harfbuzz-cairo
    cairo>=1.18.6 pangocairo>=1.44 pangoft2)
add_executable(smoke_text text.c)
target_link_libraries(smoke_text PRIVATE PkgConfig::TEXT)

pkg_check_modules(TEXTMM REQUIRED IMPORTED_TARGET cairomm-1.16 pangomm-2.48)
add_executable(smoke_textmm textmm.cpp)
target_link_libraries(smoke_textmm PRIVATE PkgConfig::TEXTMM)

# M4: GTK 4 and gtkmm 4, with the modules and minimum versions Inkscape asks for
pkg_check_modules(GTKMM REQUIRED IMPORTED_TARGET
    gtk4>=4.14.0 gtkmm-4.0>=4.13.3 gdk-pixbuf-2.0 graphene-1.0 epoxy)
add_executable(smoke_gtkmm gtkmm.cpp)
target_link_libraries(smoke_gtkmm PRIVATE PkgConfig::GTKMM)

# M5: the remaining required libraries, found as in Inkscape's
# CMakeScripts/DefineDependsandFlags.cmake and FindPotrace.cmake.
find_package(Boost 1.19.0 REQUIRED COMPONENTS stacktrace_windbg)
find_package(GSL REQUIRED)
find_package(double-conversion CONFIG REQUIRED)
pkg_check_modules(INKDEPS REQUIRED IMPORTED_TARGET lcms2 bdw-gc)
find_path(POTRACE_INCLUDE_DIR NAMES potracelib.h PATH_SUFFIXES potrace REQUIRED)
find_library(POTRACE_LIBRARY NAMES potrace libpotrace REQUIRED)
add_executable(smoke_inkdeps inkdeps.cpp)
target_compile_definitions(smoke_inkdeps PRIVATE BOOST_STACKTRACE_USE_WINDBG)
target_include_directories(smoke_inkdeps PRIVATE ${POTRACE_INCLUDE_DIR})
target_link_libraries(smoke_inkdeps PRIVATE
    Boost::headers Boost::stacktrace_windbg GSL::gsl double-conversion::double-conversion
    PkgConfig::INKDEPS ${POTRACE_LIBRARY} ole32 dbgeng)

find_package(GTest REQUIRED)
add_executable(smoke_gtest gtest.cpp)
target_link_libraries(smoke_gtest PRIVATE GTest::gtest_main)

# GLib's runtime helpers, which it looks for in the folder of the GLib DLL:
# - gspawn-win64-helper*.exe to start child processes. They must match the
#   variant of the GLib DLL (our glib overlay port installs the debug ones to
#   debug/tools/glib), because GLib and the helper exchange C runtime file
#   descriptors.
# - gdbus.exe to start a session bus for GApplication ("win32 session dbus
#   binary not found" otherwise). It talks over sockets, so the release
#   build serves both variants.
# vcpkg installs them to tools/glib, and its applocal step copies the DLLs
# next to the executable, so copy the helpers there too. Inkscape needs the
# same step.
set(_vcpkg_prefix "${VCPKG_INSTALLED_DIR}/${VCPKG_TARGET_TRIPLET}")
file(GLOB GSPAWN_HELPERS_RELEASE "${_vcpkg_prefix}/tools/glib/gspawn-*-helper*.exe")
file(GLOB GSPAWN_HELPERS_DEBUG "${_vcpkg_prefix}/debug/tools/glib/gspawn-*-helper*.exe")
set(GDBUS "${_vcpkg_prefix}/tools/glib/gdbus.exe")
foreach(target IN ITEMS smoke_glibmm smoke_gtkmm)
    add_custom_command(TARGET ${target} POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<IF:$<CONFIG:Debug>,${GSPAWN_HELPERS_DEBUG},${GSPAWN_HELPERS_RELEASE}>" "${GDBUS}"
            "$<TARGET_FILE_DIR:${target}>"
        COMMAND_EXPAND_LISTS VERBATIM)
endforeach()
