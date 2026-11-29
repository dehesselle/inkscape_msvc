vcpkg_download_distfile(ARCHIVE
    URLS "https://dev-www.libreoffice.org/src/libwpd-${VERSION}.tar.xz"
         "https://downloads.sourceforge.net/project/libwpd/libwpd/libwpd-${VERSION}/libwpd-${VERSION}.tar.xz"
    FILENAME "libwpd-${VERSION}.tar.xz"
    SHA512 df14f11e885a583218afdb0aafe8a15d01890289af8b316cd1d225e4a83996c82907fbfdde83257dc71d99bfbc5b21b2c96536f5a783748388659155dbdb8949
)

vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${ARCHIVE}")

# Upstream builds with autotools; build the library with a small
# CMakeLists.txt that follows src/lib/Makefile.am.
file(COPY "${CMAKE_CURRENT_LIST_DIR}/CMakeLists.txt" DESTINATION "${SOURCE_PATH}")

vcpkg_cmake_configure(SOURCE_PATH "${SOURCE_PATH}")
vcpkg_cmake_install()
vcpkg_copy_pdbs()
vcpkg_fixup_pkgconfig()

# The API header declares dllimport only when the consumer defines DLL_EXPORT,
# as libtool does for its own builds. Make the installed header import from
# the DLL unconditionally.
if(VCPKG_LIBRARY_LINKAGE STREQUAL "dynamic")
    vcpkg_replace_string("${CURRENT_PACKAGES_DIR}/include/libwpd-0.10/libwpd/WPDocument.h"
        "#ifdef DLL_EXPORT" "#if 1 // vcpkg: built as a DLL")
endif()

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/debug/include")
vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING.MPL" "${SOURCE_PATH}/COPYING.LGPL")
