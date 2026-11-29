vcpkg_download_distfile(ARCHIVE
    URLS "https://dev-www.libreoffice.org/src/librevenge-${VERSION}.tar.bz2"
         "https://downloads.sourceforge.net/project/libwpd/librevenge/librevenge-${VERSION}/librevenge-${VERSION}.tar.bz2"
    FILENAME "librevenge-${VERSION}.tar.bz2"
    SHA512 45e084583501cffe4a3358a5b7c32f72d9796ac9aa41fea9b02842e73e432915f894f31298bbd22667d4c14a1aea5458ee9860e5ed83dd7b6d94fd28b579350f
)

vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${ARCHIVE}"
    PATCHES
        msvc-stat-macros.patch  # S_ISREG and S_ISDIR, which MSVC's sys/stat.h lacks
)

# Upstream builds with autotools; build the three libraries with a small
# CMakeLists.txt that follows src/lib/Makefile.am.
file(COPY "${CMAKE_CURRENT_LIST_DIR}/CMakeLists.txt" DESTINATION "${SOURCE_PATH}")

vcpkg_cmake_configure(SOURCE_PATH "${SOURCE_PATH}")
vcpkg_cmake_install()
vcpkg_copy_pdbs()
vcpkg_fixup_pkgconfig()

# The API headers declare dllimport only when the consumer defines DLL_EXPORT,
# as libtool does for its own builds. Make the installed headers import from
# the DLLs unconditionally.
if(VCPKG_LIBRARY_LINKAGE STREQUAL "dynamic")
    foreach(header IN ITEMS librevenge/librevenge-api.h librevenge-generators/librevenge-generators-api.h librevenge-stream/librevenge-stream-api.h)
        vcpkg_replace_string("${CURRENT_PACKAGES_DIR}/include/librevenge-0.0/${header}"
            "#ifdef DLL_EXPORT" "#if 1 // vcpkg: built as DLLs")
    endforeach()
endif()

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/debug/include")
vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING.MPL" "${SOURCE_PATH}/COPYING.LGPL")
