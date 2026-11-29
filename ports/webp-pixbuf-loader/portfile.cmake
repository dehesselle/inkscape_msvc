vcpkg_check_linkage(ONLY_DYNAMIC_LIBRARY)

vcpkg_download_distfile(ARCHIVE
    URLS "https://github.com/aruiz/webp-pixbuf-loader/archive/${VERSION}.tar.gz"
    FILENAME "webp-pixbuf-loader-${VERSION}.tar.gz"
    SHA512 d7abc791b6cdb93b47929e82fbf8b51e5da2848fa43ae65b68fb0505b4da765f938dd290a82d25598d1e5cf9e8f68d6c91a4da814b1194427b4917d03c935910
)

vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${ARCHIVE}")

# The tests need a loaders.cache and POSIX tools; the thumbnailer is for
# freedesktop desktops.
vcpkg_replace_string("${SOURCE_PATH}/meson.build" "subdir('tests')" "")

vcpkg_configure_meson(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS
        # Relative to the prefix, where gdk-pixbuf looks for loaders.
        -Dgdk_pixbuf_moduledir=lib/gdk-pixbuf-2.0/2.10.0/loaders
        -Dupdate_cache=false
)
vcpkg_install_meson()
vcpkg_copy_pdbs(BUILD_PATHS "${CURRENT_PACKAGES_DIR}/lib/gdk-pixbuf-2.0/*/loaders/*.dll"
    "${CURRENT_PACKAGES_DIR}/debug/lib/gdk-pixbuf-2.0/*/loaders/*.dll")
set(VCPKG_POLICY_ALLOW_DLLS_IN_LIB enabled)
set(VCPKG_POLICY_EMPTY_INCLUDE_FOLDER enabled)

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/share/thumbnailers" "${CURRENT_PACKAGES_DIR}/debug/share")
vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/LICENSE.LGPL-2")
