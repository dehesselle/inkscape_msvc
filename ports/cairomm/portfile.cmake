vcpkg_minimum_required(VERSION 2022-10-12) # for ${VERSION}
vcpkg_download_distfile(ARCHIVE
    URLS "https://www.cairographics.org/releases/cairomm-${VERSION}.tar.xz"
    FILENAME "cairomm-${VERSION}.tar.xz"
    SHA512 a5eaca0afd7462351a712e4a6f69cd5be88fcfcdc984978f10c77a1b406062aa8cadb6e243aa2fe179a7552e2b3f042e9511bee52cf35d35a3ba64e69b4f8948
)

vcpkg_extract_source_archive(
    SOURCE_PATH
    ARCHIVE "${ARCHIVE}"
    PATCHES
        fix_include_path.patch
)

# inkscape_msvc: cairomm 1.19 added the platform headers to the umbrella
# header cairomm.h. The win32 ones include <windows.h> (through
# cairo-win32.h), whose unprefixed macros (IGNORE, near, DOUBLE_CLICK, ERROR,
# ...) break gtkmm and pangomm headers included after it, and they need GDI
# types that NOGDI (set by Inkscape) removes. cairomm 1.18 left them out, as
# the comment in win32_surface.h still says; include them directly if needed.
vcpkg_replace_string("${SOURCE_PATH}/cairomm/cairomm.h" "#include <cairomm/win32_font.h>" "")
vcpkg_replace_string("${SOURCE_PATH}/cairomm/cairomm.h" "#include <cairomm/win32_surface.h>" "")

vcpkg_configure_meson(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS
        -Dbuild-examples=false
        -Dmsvc14x-parallel-installable=false    # Use separate DLL and LIB filenames for Visual Studio 2017 and 2019
        -Dbuild-tests=false
)

vcpkg_install_meson()

# inkscape_msvc: fix_include_path.patch installs the headers to include/cairomm
# and cairommconfig.h to include/, but cairomm 1.19 no longer generates its
# .pc files from the patched cairomm.pc.in, so they still point to
# include/cairomm-1.16 and lib/cairomm-1.16/include. CMake's
# pkg_check_modules(IMPORTED_TARGET), which Inkscape uses, rejects include
# directories that don't exist.
file(GLOB_RECURSE cairomm_pc_files "${CURRENT_PACKAGES_DIR}/lib/pkgconfig/cairomm*.pc"
                                   "${CURRENT_PACKAGES_DIR}/debug/lib/pkgconfig/cairomm*.pc")
foreach(pc IN LISTS cairomm_pc_files)
    file(READ "${pc}" contents)
    string(REGEX REPLACE "\nCflags:[^\n]*" "\nCflags: -I\${includedir}" contents "${contents}")
    file(WRITE "${pc}" "${contents}")
endforeach()

vcpkg_fixup_pkgconfig()
vcpkg_copy_pdbs()

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/debug/include")

if(VCPKG_LIBRARY_LINKAGE STREQUAL "static")
    vcpkg_replace_string("${CURRENT_PACKAGES_DIR}/include/cairommconfig.h" "# define CAIROMM_DLL 1" "# undef CAIROMM_DLL\n# define CAIROMM_STATIC_LIB 1")
endif()

vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING")
file(INSTALL "${CMAKE_CURRENT_LIST_DIR}/usage" DESTINATION "${CURRENT_PACKAGES_DIR}/share/${PORT}")
