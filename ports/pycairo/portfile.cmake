# Built with the Python of inkscape-python and installed into its
# site-packages (tools/inkscape-python/Lib/site-packages). Release only, like
# that Python.
set(VCPKG_BUILD_TYPE release)

vcpkg_download_distfile(ARCHIVE
    URLS "https://github.com/pygobject/pycairo/releases/download/v${VERSION}/pycairo-${VERSION}.tar.gz"
    FILENAME "pycairo-${VERSION}.tar.gz"
    SHA512 53a796e5ed97aeacc98575380a8f4c0be8a1ee4a2b2ecf688ad3f5026ed0da34fa11e8605d0f88395d7e6ee2c1d8766f6c0d98877ebfee5af1df85b6e7491926
)
vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${ARCHIVE}")

set(site_packages "tools/inkscape-python/Lib/site-packages")
vcpkg_configure_meson(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS
        "-Dpython=${CURRENT_INSTALLED_DIR}/tools/inkscape-python/python.exe"
        -Dtests=false
        "-Dpython.platlibdir=${site_packages}"
        "-Dpython.purelibdir=${site_packages}"
)
vcpkg_install_meson()
vcpkg_fixup_pkgconfig()

vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING" "${SOURCE_PATH}/COPYING-LGPL-2.1" "${SOURCE_PATH}/COPYING-MPL-1.1")
