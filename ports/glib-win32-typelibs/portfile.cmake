# GLib's sources as in the glib port (keep version, SHA512 and patches in
# sync), built with introspection; only the Windows namespaces are installed.
set(VCPKG_BUILD_TYPE release)
set(VCPKG_POLICY_EMPTY_INCLUDE_FOLDER enabled)

string(REGEX MATCH "^([0-9]*[.][0-9]*)" VERSION_MAJOR_MINOR "${VERSION}")
vcpkg_download_distfile(GLIB_ARCHIVE
    URLS
        "https://download.gnome.org/sources/glib/${VERSION_MAJOR_MINOR}/glib-${VERSION}.tar.xz"
        "https://www.mirrorservice.org/sites/ftp.gnome.org/pub/GNOME/sources/glib/${VERSION_MAJOR_MINOR}/glib-${VERSION}.tar.xz"
    FILENAME "glib-${VERSION}.tar.xz"
    SHA512 5ca18b4e89d0efef40d6921c33903cad242ac664e4125e8161fa7d0f0c9c65c9a7ff61d9e3ac3eb7b780b7e113392a87d12b402000f8af76b8050ddae26d0a01
)
vcpkg_extract_source_archive(SOURCE_PATH
    ARCHIVE "${GLIB_ARCHIVE}"
    PATCHES
        use-libiconv-on-windows.patch
        libintl.patch
        # The script that collects the DLL folders for g-ir-scanner runs
        # "pkg-config" from PATH; vcpkg gives meson pkgconf in its native file.
        grab-dll-paths-pkg-config.patch
)

vcpkg_get_gobject_introspection_programs(PYTHON3 GIR_COMPILER GIR_SCANNER)
vcpkg_configure_meson(
    SOURCE_PATH "${SOURCE_PATH}"
    LANGUAGES C CXX
    ADDITIONAL_BINARIES
        "bash = ['${CMAKE_COMMAND}', '-E', 'false']"
        "sh = ['${CMAKE_COMMAND}', '-E', 'false']"
        "g-ir-compiler='${GIR_COMPILER}'"
        "g-ir-scanner='${GIR_SCANNER}'"
    OPTIONS
        -Ddocumentation=false
        -Ddtrace=disabled
        -Dinstalled_tests=false
        -Dintrospection=enabled
        -Dlibelf=disabled
        -Dman-pages=disabled
        -Dsysprof=disabled
        -Dtests=false
        -Dxattr=false
        -Dselinux=disabled
        -Dlibmount=disabled
)
vcpkg_install_meson(ADD_BIN_TO_PATH)

# Keep the Windows namespaces only; everything else comes from the glib and
# gobject-introspection ports.
set(keep "${CURRENT_BUILDTREES_DIR}/keep")
file(REMOVE_RECURSE "${keep}")
foreach(namespace IN ITEMS GLibWin32-2.0 GioWin32-2.0)
    foreach(file IN ITEMS "share/gir-1.0/${namespace}.gir" "lib/girepository-1.0/${namespace}.typelib")
        if(NOT EXISTS "${CURRENT_PACKAGES_DIR}/${file}")
            message(FATAL_ERROR "GLib's build did not generate ${file}")
        endif()
        get_filename_component(dir "${keep}/${file}" DIRECTORY)
        file(COPY "${CURRENT_PACKAGES_DIR}/${file}" DESTINATION "${dir}")
    endforeach()
endforeach()
file(GLOB installed LIST_DIRECTORIES true "${CURRENT_PACKAGES_DIR}/*")
file(REMOVE_RECURSE ${installed})
file(COPY "${keep}/" DESTINATION "${CURRENT_PACKAGES_DIR}")

# As the glib port: COPYING is a symbolic link into LICENSES, which a copy
# would leave dangling (and the binary cache's 7z fails on it).
vcpkg_install_copyright(
    FILE_LIST
        "${SOURCE_PATH}/LICENSES/LGPL-2.1-or-later.txt"
        "${SOURCE_PATH}/LICENSES/LGPL-2.1-only.txt"
        "${SOURCE_PATH}/LICENSES/MPL-1.1.txt"
)
