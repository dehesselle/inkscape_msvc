vcpkg_download_distfile(ARCHIVE
    URLS "https://github.com/rrthomas/enchant/releases/download/v${VERSION}/enchant-${VERSION}.tar.gz"
    FILENAME "enchant-${VERSION}.tar.gz"
    SHA512 8e8bd820ff529f97215d9ca477fa6be8d330669b4378c36260e0460983beb6788d62b1f2b6602816b32aa0e12c012e1b1a2a1bacef9b86db7850a8d129c44f77
)

vcpkg_extract_source_archive(SOURCE_PATH ARCHIVE "${ARCHIVE}")

# Upstream builds with autotools and gnulib (and needs Doxygen and groff for
# its documentation); build the library and the winspell provider with a
# small CMakeLists.txt, with replacements for config.h and the gnulib modules
# in compat/.
file(COPY "${CMAKE_CURRENT_LIST_DIR}/CMakeLists.txt" DESTINATION "${SOURCE_PATH}")
file(COPY "${CMAKE_CURRENT_LIST_DIR}/compat" DESTINATION "${SOURCE_PATH}")
# The broker loads every file in lib/enchant-2 as a provider module; load
# only DLLs, so the PDBs that build trees keep next to them don't log errors.
vcpkg_replace_string("${SOURCE_PATH}/lib/broker.c"
    "if (string_get (_tmp7_, (glong) 0) != '.') {"
    "if (string_get (_tmp7_, (glong) 0) != '.' && g_str_has_suffix (_tmp7_, \".\" G_MODULE_SUFFIX)) {")

vcpkg_find_acquire_program(PKGCONFIG)
vcpkg_cmake_configure(
    SOURCE_PATH "${SOURCE_PATH}"
    OPTIONS
        "-DPKG_CONFIG_EXECUTABLE=${PKGCONFIG}"
)
vcpkg_cmake_install()
# enchant.h takes ssize_t from sys/types.h, which only POSIX and MinGW have
# (the build itself gets it from compat/config.h).
vcpkg_replace_string("${CURRENT_PACKAGES_DIR}/include/enchant-2/enchant.h"
    "#include <sys/types.h> /* for size_t, ssize_t */"
    "#include <sys/types.h> /* for size_t, ssize_t */
#if defined(_MSC_VER) && !defined(_SSIZE_T_DEFINED)
#include <basetsd.h>
typedef SSIZE_T ssize_t;
#define _SSIZE_T_DEFINED
#endif")
vcpkg_copy_pdbs(BUILD_PATHS "${CURRENT_PACKAGES_DIR}/bin/*.dll" "${CURRENT_PACKAGES_DIR}/debug/bin/*.dll"
    "${CURRENT_PACKAGES_DIR}/lib/enchant-2/*.dll" "${CURRENT_PACKAGES_DIR}/debug/lib/enchant-2/*.dll")
vcpkg_fixup_pkgconfig()

# Providers are modules that the library loads from lib/enchant-2 next to
# its prefix (the gdk-pixbuf loaders of other builds live in lib/ too).
set(VCPKG_POLICY_ALLOW_DLLS_IN_LIB enabled)

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/debug/include" "${CURRENT_PACKAGES_DIR}/debug/share")
vcpkg_install_copyright(FILE_LIST "${SOURCE_PATH}/COPYING.LIB")
