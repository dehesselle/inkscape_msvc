vcpkg_download_distfile(ARCHIVE
    URLS "https://dev-www.libreoffice.org/src/libwpg-${VERSION}.tar.xz"
         "https://downloads.sourceforge.net/project/libwpg/libwpg/libwpg-${VERSION}/libwpg-${VERSION}.tar.xz"
    FILENAME "libwpg-${VERSION}.tar.xz"
    SHA512 dcc34abc3cf8793dca579b2233e7c84d0ea53a7372c325678d81fbe52c700e6a8af32c4b17e490a39873a692d44ba7b3af68d605d87cef0be8ea13d2f7b95c0e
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
    vcpkg_replace_string("${CURRENT_PACKAGES_DIR}/include/libwpg-0.3/libwpg/WPGraphics.h"
        "#ifdef DLL_EXPORT" "#if 1 // vcpkg: built as a DLL")
endif()

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/debug/include")
vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING.MPL" "${SOURCE_PATH}/COPYING.LGPL")
