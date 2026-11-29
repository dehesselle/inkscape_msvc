# Built with the Python of inkscape-python and installed into its
# site-packages (tools/inkscape-python/Lib/site-packages). Release only, like
# that Python.
set(VCPKG_BUILD_TYPE release)

string(REGEX MATCH [[^[0-9]+\.[0-9]+]] VERSION_MAJOR_MINOR "${VERSION}")
vcpkg_download_distfile(ARCHIVE
    URLS
        "https://download.gnome.org/sources/pygobject/${VERSION_MAJOR_MINOR}/pygobject-${VERSION}.tar.gz"
        "https://files.pythonhosted.org/packages/source/p/pygobject/pygobject-${VERSION}.tar.gz"
    FILENAME "pygobject-${VERSION}.tar.gz"
    SHA512 d1e0f6fd446443042aeee655661112ba3ba1812b9343e0510022a9ffbfc47f84d8b55c766d247fe905e5a1e59c0efbe282e6d1283aa4ea6fec0fa36d449a43c1
)
vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${ARCHIVE}")

set(site_packages "tools/inkscape-python/Lib/site-packages")
vcpkg_configure_meson(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS
        "-Dpython=${CURRENT_INSTALLED_DIR}/tools/inkscape-python/python.exe"
        -Dpycairo=enabled
        -Dtests=false
        "-Dpython.platlibdir=${site_packages}"
        "-Dpython.purelibdir=${site_packages}"
)
vcpkg_install_meson()
vcpkg_fixup_pkgconfig()

vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING")
