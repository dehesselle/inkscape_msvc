# Build of enchant for vcpkg with MSVC (upstream builds with autotools and
# gnulib). Follows lib/Makefile.am and providers/Makefile.am: the library
# from the C sources that the tarball has generated from Vala, and the
# winspell provider (Windows Spell Checking API) as a module in
# lib/enchant-2. compat/ replaces config.h and the gnulib modules the library
# uses (relocatable, sys/file.h with flock).
cmake_minimum_required(VERSION 3.21)
project(enchant VERSION 2.8.21 LANGUAGES C CXX)

find_package(PkgConfig REQUIRED)
pkg_check_modules(GLIB REQUIRED IMPORTED_TARGET glib-2.0 gmodule-2.0 gobject-2.0 gio-2.0)

set(MAJOR "${PROJECT_VERSION_MAJOR}")
# Paths below this prefix are relocated to the prefix of the installed DLL
# (compat/relocatable.c), so the library finds its providers and data.
set(INSTALLPREFIX "/enchant-vcpkg-prefix")
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/configmake.h"
    "#define INSTALLPREFIX \"${INSTALLPREFIX}\"\n"
    "#define SYSCONFDIR \"${INSTALLPREFIX}/etc\"\n"
    "#define PKGLIBDIR \"${INSTALLPREFIX}/lib/enchant\"\n"
    "#define PKGDATADIR \"${INSTALLPREFIX}/share/enchant\"\n")

set(COMPAT "${CMAKE_CURRENT_SOURCE_DIR}/compat")
add_library(enchant
    lib/api.c lib/broker.c lib/composite.c lib/dict.c lib/provider.c
    lib/provider-dict.c lib/pwl.c lib/util.c
    compat/relocatable.c compat/flock.c)
set_target_properties(enchant PROPERTIES OUTPUT_NAME "enchant-${MAJOR}")
target_include_directories(enchant
    PRIVATE "${COMPAT}" "${CMAKE_CURRENT_BINARY_DIR}" lib
    INTERFACE "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/lib>")
# Vala's generated code would export what it declares VALA_EXTERN, but
# enchant.h declares the same functions without dllexport, which MSVC
# rejects. Export everything instead, as upstream's libtool exports
# enchant_* (-export-symbols-regex).
set_target_properties(enchant PROPERTIES WINDOWS_EXPORT_ALL_SYMBOLS ON)
target_compile_definitions(enchant PRIVATE _ENCHANT_BUILD=1 G_LOG_DOMAIN="libenchant" VALA_EXTERN=extern
    ENCHANT_VERSION_STRING="${PROJECT_VERSION}" ENCHANT_MAJOR_VERSION="${MAJOR}"
    _CRT_SECURE_NO_WARNINGS _CRT_NONSTDC_NO_WARNINGS)
target_compile_options(enchant PRIVATE "/FI${COMPAT}/config.h")
target_link_libraries(enchant PUBLIC PkgConfig::GLIB)

add_library(enchant_winspell MODULE providers/enchant_winspell.cpp libgnu/bcp47.c libgnu/c-ctype.c)
set_target_properties(enchant_winspell PROPERTIES PREFIX "")
target_include_directories(enchant_winspell PRIVATE "${COMPAT}" libgnu lib)
target_compile_definitions(enchant_winspell PRIVATE _ENCHANT_BUILD=1
    _WIN32_WINNT=_WIN32_WINNT_WIN8 NTDDI_VERSION=NTDDI_WIN8 _CRT_SECURE_NO_WARNINGS)
target_compile_options(enchant_winspell PRIVATE "/FI${COMPAT}/config.h")
# The module's entry point, which libtool exports on its own.
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/enchant_winspell.def" "EXPORTS\n    init_enchant_provider\n")
target_sources(enchant_winspell PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/enchant_winspell.def")
target_link_libraries(enchant_winspell PRIVATE enchant ole32 oleaut32 uuid)

install(TARGETS enchant RUNTIME DESTINATION bin LIBRARY DESTINATION lib ARCHIVE DESTINATION lib)
install(TARGETS enchant_winspell LIBRARY DESTINATION "lib/enchant-${MAJOR}" RUNTIME DESTINATION "lib/enchant-${MAJOR}")
install(FILES lib/enchant.h lib/enchant++.h DESTINATION "include/enchant-${MAJOR}")
install(FILES lib/enchant.ordering DESTINATION "share/enchant-${MAJOR}")

set(prefix "${CMAKE_INSTALL_PREFIX}")
set(exec_prefix "\${prefix}")
set(libdir "\${exec_prefix}/lib")
set(includedir "\${prefix}/include")
set(VERSION "${PROJECT_VERSION}")
set(ENCHANT_MAJOR_VERSION "${MAJOR}")
configure_file(enchant.pc.in "enchant-${MAJOR}.pc" @ONLY)
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/enchant-${MAJOR}.pc" DESTINATION lib/pkgconfig)
