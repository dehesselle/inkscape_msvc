vcpkg_check_linkage(ONLY_DYNAMIC_LIBRARY)

string(REGEX MATCH [[^[0-9]+\.[0-9]+]] VERSION_MAJOR_MINOR "${VERSION}")
vcpkg_download_distfile(ARCHIVE
    URLS
        "https://download.gnome.org/sources/libspelling/${VERSION_MAJOR_MINOR}/libspelling-${VERSION}.tar.xz"
        "https://www.mirrorservice.org/sites/ftp.gnome.org/pub/GNOME/sources/libspelling/${VERSION_MAJOR_MINOR}/libspelling-${VERSION}.tar.xz"
    FILENAME "GNOME-libspelling-${VERSION}.tar.xz"
    SHA512 c31420c0fcf267d7cf06341551a08cdef65a5b2dbc92e381c0d258620008aface63079427c2f7aca265d189ed1fef57c8ba9026eff97db92cc534fcac3edc220
)

vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${ARCHIVE}")

vcpkg_configure_meson(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS
        -Denchant=enabled
        -Ddocs=false
        -Dintrospection=disabled
        -Dvapi=false
        -Dsysprof=false
        -Dinstall-static=false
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
