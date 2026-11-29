vcpkg_check_linkage(ONLY_DYNAMIC_LIBRARY)

string(REGEX MATCH [[^[0-9]+\.[0-9]+]] VERSION_MAJOR_MINOR "${VERSION}")
vcpkg_download_distfile(ARCHIVE
    URLS
        "https://download.gnome.org/sources/gtksourceview/${VERSION_MAJOR_MINOR}/gtksourceview-${VERSION}.tar.xz"
        "https://www.mirrorservice.org/sites/ftp.gnome.org/pub/GNOME/sources/gtksourceview/${VERSION_MAJOR_MINOR}/gtksourceview-${VERSION}.tar.xz"
    FILENAME "GNOME-gtksourceview-${VERSION}.tar.xz"
    SHA512 e5e2401a891f6174eb06b5b2fe9bb2db08afaeb3aea99c2c3f27787ee47f2afdde1ef06350034993a9281bc1f2a38e9a6f18801077c746f652bbd11d8415b24d
)

vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${ARCHIVE}"
    PATCHES
        msvc-no-autoptr.patch  # g_autoptr and g_autofree need GCC or Clang
)

# No icon cache in the package: it would belong to every port that installs
# hicolor icons, and the post-install step needs gtk-update-icon-cache.
vcpkg_replace_string("${SOURCE_PATH}/meson.build" "gnome.post_install(gtk_update_icon_cache: true)" "")

vcpkg_configure_meson(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS
        -Dbuild-testsuite=false
        -Dinstall-tests=false
        -Dintrospection=disabled
        -Dvapi=false
        -Ddocumentation=false
        -Dsysprof=false
    ADDITIONAL_BINARIES
        glib-genmarshal='${CURRENT_HOST_INSTALLED_DIR}/tools/glib/glib-genmarshal'
        glib-mkenums='${CURRENT_HOST_INSTALLED_DIR}/tools/glib/glib-mkenums'
        glib-compile-resources='${CURRENT_HOST_INSTALLED_DIR}/tools/glib/glib-compile-resources${VCPKG_HOST_EXECUTABLE_SUFFIX}'
)
vcpkg_install_meson()
vcpkg_copy_pdbs()
vcpkg_fixup_pkgconfig()

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/debug/include" "${CURRENT_PACKAGES_DIR}/debug/share")
vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING")
