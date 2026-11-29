vcpkg_download_distfile(ARCHIVE
    URLS "https://dev-www.libreoffice.org/src/libcdr/libcdr-${VERSION}.tar.xz"
         "https://dev-www.libreoffice.org/src/libcdr-${VERSION}.tar.xz"
    FILENAME "libcdr-${VERSION}.tar.xz"
    SHA512 5dc25ca80817c5d166c89264fb727a723c3439abb8ec655047c2c15bff0a48b87e7c6e3d6b203296964060bf5c2a71a11bceffbbc2f5eb3f61a209bef071a57a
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
    vcpkg_replace_string("${CURRENT_PACKAGES_DIR}/include/libcdr-0.1/libcdr/libcdr_api.h"
        "#ifdef DLL_EXPORT" "#if 1 // vcpkg: built as a DLL")
endif()

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/debug/include")
vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING.MPL")
