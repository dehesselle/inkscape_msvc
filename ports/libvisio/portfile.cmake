vcpkg_download_distfile(ARCHIVE
    URLS "https://dev-www.libreoffice.org/src/libvisio/libvisio-${VERSION}.tar.xz"
         "https://dev-www.libreoffice.org/src/libvisio-${VERSION}.tar.xz"
    FILENAME "libvisio-${VERSION}.tar.xz"
    SHA512 f89e7cd08287f769936cfacdbdd95fe97a535cca63231c14e2637a8ee6a5e86c6de79b3858c08a5ab483e17cf06107af4fac9014f695b25fedad15f841efba53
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
    vcpkg_replace_string("${CURRENT_PACKAGES_DIR}/include/libvisio-0.1/libvisio/VisioDocument.h"
        "#ifdef DLL_EXPORT" "#if 1 // vcpkg: built as a DLL")
endif()

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/debug/include")
vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING.MPL")
